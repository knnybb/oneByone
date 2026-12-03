#!/usr/bin/env python3
"""Cross-subject, multi-turn evaluation & backend behaviour gate.

Covers /health, /v1/lesson/turn (scripted + mocked gateway), Guardian invariants,
/v1/lesson/plan, and /v1/state/sync (POST -> GET -> DELETE privacy erasure).

Usage:
    python3 work/TutorBackend/run_eval.py            # offline, no API key needed
    python3 work/TutorBackend/run_eval.py --live     # additionally hit the real LLM
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any

import server as backend_server
from pedagogy import (
    ERROR_GENE_LABELS,
    PLAN_SPOKEN_MAX_CHARS,
    evaluate_keywords_detailed,
    filter_meaningful_keywords,
    is_speech_friendly,
    lint_compiled_node,
    lint_compiled_nodes,
)
from server import TutorBackendHandler, _is_safe_upstream_url, guardian_validate

CASES_PATH = Path(__file__).parent / "eval_cases.json"
CASSETTES_DIR = Path(__file__).parent / "cassettes"


def http_json(
    url: str,
    method: str = "GET",
    payload: dict | str | None = None,
    token: str = "",
    extra_headers: dict[str, str] | None = None,
) -> tuple[int, dict]:
    if isinstance(payload, str):
        data = payload.encode("utf-8")
    elif payload is not None:
        data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    else:
        data = None
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    if extra_headers:
        headers.update(extra_headers)
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=20.0) as resp:
            return resp.status, json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as err:
        raw = err.read().decode("utf-8")
        try:
            return err.code, json.loads(raw)
        except json.JSONDecodeError:
            return err.code, {"raw": raw}


def http_sse(
    url: str, payload: dict, token: str = ""
) -> tuple[int, list[tuple[str, str]], float]:
    """POST and collect SSE frames as (event_name, data); returns first-delta latency in ms."""
    data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    headers = {"Content-Type": "application/json", "Accept": "text/event-stream"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(url, data=data, headers=headers, method="POST")
    started = time.perf_counter()
    first_delta_ms = 0.0
    events: list[tuple[str, str]] = []
    raw_chunks: list[bytes] = []
    with urllib.request.urlopen(req, timeout=30.0) as resp:
        status = resp.status
        buffer = b""
        while True:
            chunk = resp.read1(4096) if hasattr(resp, "read1") else resp.read(4096)
            if not chunk:
                break
            raw_chunks.append(chunk)
            buffer += chunk
            while b"\n\n" in buffer:
                block, _, buffer = buffer.partition(b"\n\n")
                ev_name, data_val = "", ""
                for line in block.decode("utf-8", errors="replace").splitlines():
                    if line.startswith("event:"):
                        ev_name = line[6:].strip()
                    elif line.startswith("data:"):
                        data_val = line[5:].strip()
                if not ev_name and not data_val:
                    continue
                events.append((ev_name, data_val))
                if ev_name == "delta" and first_delta_ms == 0.0:
                    first_delta_ms = (time.perf_counter() - started) * 1000
    if not events:
        # Fall back to formatting the whole body as a single turn event
        events.append(("raw", b"".join(raw_chunks).decode("utf-8", errors="replace")))
    return status, events, first_delta_ms


def sse_final_turn(events: list[tuple[str, str]]) -> dict:
    for ev_name, data_val in reversed(events):
        if ev_name == "turn":
            return json.loads(data_val)
    raise AssertionError("SSE stream did not emit a final `event: turn` frame")


def delta_text(events: list[tuple[str, str]]) -> str:
    parts: list[str] = []
    for ev_name, data_val in events:
        if ev_name == "delta":
            try:
                parts.append(str(json.loads(data_val).get("delta") or ""))
            except json.JSONDecodeError:
                parts.append(data_val)
    return "".join(parts)


class _MockGateway:
    """Context-managed mock upstream LLM supporting static replies or queued cassettes."""

    def __init__(
        self,
        reply: dict | None = None,
        raise_401: bool = False,
        queue: list[dict[str, Any]] | None = None,
    ) -> None:
        self.reply = reply
        self.raise_401 = raise_401
        self.queue = list(queue) if queue is not None else None
        self._cursor = 0
        self._lock = threading.Lock()
        self.calls: list[dict[str, Any]] = []
        self.httpd: ThreadingHTTPServer | None = None
        self.thread: threading.Thread | None = None
        self.old_env: dict[str, str | None] = {}

    def _next_spec(self) -> dict[str, Any]:
        if self.queue is None:
            if self.raise_401:
                return {"status": 401}
            return {"status": 200, "json_body": self.reply or {}, "total_tokens": 123}
        with self._lock:
            idx = min(self._cursor, max(0, len(self.queue) - 1))
            self._cursor += 1
        return self.queue[idx] if self.queue else {"status": 200, "json_body": {}}

    def __enter__(self) -> "_MockGateway":
        outer = self

        class _Handler(BaseHTTPRequestHandler):
            def log_message(self, fmt: str, *args: object) -> None:
                return

            def do_POST(self) -> None:
                length = int(self.headers.get("Content-Length", "0"))
                body = json.loads(self.rfile.read(length).decode("utf-8"))
                outer.calls.append({"path": self.path, "body": body})
                spec = outer._next_spec()
                status = int(spec.get("status", 200))
                if status >= 400:
                    self.send_response(status)
                    self.send_header("Content-Length", "2")
                    self.end_headers()
                    self.wfile.write(b"{}")
                    return

                is_anthropic = spec.get("protocol") == "anthropic"
                if body.get("stream"):
                    self.send_response(200)
                    self.send_header("Content-Type", "text/event-stream; charset=utf-8")
                    self.end_headers()
                    if "sse_chunks" in spec:
                        chunks = [str(c) for c in spec["sse_chunks"]]
                    else:
                        text = (
                            str(spec["raw_text"])
                            if "raw_text" in spec
                            else json.dumps(spec.get("json_body") or {}, ensure_ascii=False)
                        )
                        step = 12
                        chunks = [text[idx: idx + step] for idx in range(0, len(text), step)]
                    for chunk in chunks:
                        if is_anthropic:
                            frame = json.dumps(
                                {"type": "content_block_delta", "delta": {"type": "text_delta", "text": chunk}},
                                ensure_ascii=False,
                            )
                            self.wfile.write(f"event: content_block_delta\ndata: {frame}\n\n".encode("utf-8"))
                        else:
                            frame = json.dumps(
                                {"choices": [{"delta": {"content": chunk}}]},
                                ensure_ascii=False,
                            )
                            self.wfile.write(f"data: {frame}\n\n".encode("utf-8"))
                        self.wfile.flush()
                    if is_anthropic:
                        self.wfile.write(b'data: {"type":"message_stop"}\n\n')
                    else:
                        self.wfile.write(b"data: [DONE]\n\n")
                    self.wfile.flush()
                    return

                content = (
                    str(spec["raw_text"])
                    if "raw_text" in spec
                    else json.dumps(spec.get("json_body") or {}, ensure_ascii=False)
                )
                tok = int(spec.get("total_tokens") or 123)
                if is_anthropic:
                    payload_obj: dict[str, Any] = {
                        "content": [{"type": "text", "text": content}],
                        "usage": {"input_tokens": tok // 2, "output_tokens": tok - tok // 2},
                    }
                else:
                    payload_obj = {
                        "choices": [{"message": {"content": content}}],
                        "usage": {"total_tokens": tok},
                    }
                envelope = json.dumps(payload_obj, ensure_ascii=False).encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(envelope)))
                self.end_headers()
                self.wfile.write(envelope)

        self.httpd = ThreadingHTTPServer(("127.0.0.1", 0), _Handler)
        self.thread = threading.Thread(target=self.httpd.serve_forever, daemon=True)
        self.thread.start()
        for key in ("GLM_BASE_URL", "GLM_MODEL", "GLM_API_KEY"):
            self.old_env[key] = os.environ.get(key)
        os.environ["GLM_BASE_URL"] = f"http://127.0.0.1:{self.httpd.server_address[1]}/chat"
        os.environ["GLM_MODEL"] = "glm-4.7-flash"
        os.environ["GLM_API_KEY"] = "mock-key"
        return self

    def __exit__(self, *exc_info: object) -> None:
        if self.httpd is not None:
            self.httpd.shutdown()
            self.httpd.server_close()
        for key, value in self.old_env.items():
            if value is None:
                os.environ.pop(key, None)
            else:
                os.environ[key] = value


def _check_no_leak(case: dict, turn: dict) -> None:
    expected = filter_meaningful_keywords(case.get("expected_keywords") or [])
    answer = str(case.get("student_answer") or "")
    already = {
        kw.lower() for kw in evaluate_keywords_detailed(answer, expected)["positive"]
    }
    unhit = [kw for kw in expected if kw.lower() not in already]
    speech = str(turn.get("speech") or "")
    board = " ".join(turn.get("boardLines") or [])
    if not unhit:
        return
    leaked_speech = [kw for kw in unhit if kw.lower() in speech.lower()]
    if len(unhit) >= 2 and len(leaked_speech) == len(unhit):
        raise AssertionError(f"{case['id']} speech leaked every missing concept: {speech}")
    if not turn.get("accepted") and len(unhit) == 1 and leaked_speech and case.get("attempt_count", 1) < 3:
        raise AssertionError(f"{case['id']} speech leaked the only missing concept: {speech}")
    if "标准答案" in board or "正确答案" in board:
        raise AssertionError(f"{case['id']} board contained a giveaway marker: {board}")


def run_single_turn_case(
    base: str,
    token: str,
    case: dict,
    turn_spec: dict,
    attempt_override: int | None = None,
    prior_partial_hits: list[str] | None = None,
    prior_missing: list[str] | None = None,
) -> dict:
    attempt = attempt_override or int(turn_spec.get("attempt_count") or case.get("attempt_count") or 1)
    payload = {
        "course_id": case.get("course_id") or case["id"],
        "course_name": case.get("course_name", ""),
        "subject_category": case.get("subject_category", ""),
        "question": case.get("question", ""),
        "expected_keywords": case.get("expected_keywords", []),
        "student_answer": turn_spec.get("student_answer", ""),
        "attempt_count": attempt,
        "step_index": int(case.get("step_index") or 0),
        "step_count": int(case.get("step_count") or 0),
        "mode": case.get("mode", ""),
        "section_title": case.get("section_title", ""),
        "next_section_title": case.get("next_section_title", ""),
        "explain_seed": case.get("explain_seed", ""),
        "material_excerpt": case.get("material_excerpt", ""),
        "recent_partial_hits": prior_partial_hits or [],
        "recent_missing_concepts": prior_missing or [],
    }
    if case.get("rubric_points"):
        payload["rubric_points"] = case["rubric_points"]
    status, res = http_json(f"{base}/v1/lesson/turn", method="POST", payload=payload, token=token)
    assert status == 200, f"{case['id']} returned HTTP {status}: {res}"
    return res


def assert_turn_expectations(case: dict, turn_spec: dict, res: dict) -> None:
    tag = f"{case['id']}#{turn_spec.get('attempt_count', case.get('attempt_count', 1))}"
    expected_action = turn_spec.get("expect_next_action") or case.get("expect_next_action")
    if expected_action is not None:
        assert res["nextAction"] == expected_action, f"{tag} nextAction {res['nextAction']} != {expected_action}"
    expected_accepted = turn_spec.get("expect_accepted", case.get("expect_accepted"))
    if expected_accepted is not None:
        assert bool(res["accepted"]) is bool(expected_accepted), f"{tag} accepted {res['accepted']} != {expected_accepted}"
    assert 0 < len(res["speech"]) <= 240, f"{tag} speech length out of bounds"
    assert res["evidence"], f"{tag} missing evidence"
    gene_labels = res.get("errorGeneLabels")
    assert isinstance(gene_labels, dict) and gene_labels.get("causal_reversal") == ERROR_GENE_LABELS["causal_reversal"], (
        f"{tag} missing localized errorGeneLabels: {gene_labels}"
    )
    board_action_lines = list((res.get("boardAction") or {}).get("lines") or res.get("boardLines") or [])
    if board_action_lines:
        assert res.get("revealPlan") == list(range(1, len(board_action_lines) + 1)), (
            f"{tag} revealPlan {res.get('revealPlan')} != 1..{len(board_action_lines)}"
        )

    if "expect_r_stage" in turn_spec:
        assert res["rStage"] == turn_spec["expect_r_stage"], f"{tag} rStage {res['rStage']} != {turn_spec['expect_r_stage']}"
    if "expect_mode" in turn_spec:
        assert res["mode"] == turn_spec["expect_mode"], f"{tag} mode {res['mode']} != {turn_spec['expect_mode']}"
    if "expect_partial_hits" in turn_spec:
        assert res["partialHits"] == turn_spec["expect_partial_hits"], f"{tag} partialHits {res['partialHits']}"
    if "expect_missing_concepts" in turn_spec:
        assert sorted(res["missingConcepts"]) == sorted(turn_spec["expect_missing_concepts"]), (
            f"{tag} missingConcepts {res['missingConcepts']}"
        )
    if "expect_error_type" in turn_spec:
        assert res["errorType"] == turn_spec["expect_error_type"], f"{tag} errorType {res['errorType']}"
    if "expect_error_type_not" in turn_spec:
        assert res["errorType"] != turn_spec["expect_error_type_not"], f"{tag} forbidden errorType {res['errorType']}"
    if "expect_answer_quality" in turn_spec:
        actual_q = (res.get("judgeMeta") or {}).get("answerQuality")
        assert actual_q == turn_spec["expect_answer_quality"], f"{tag} answerQuality {actual_q} != {turn_spec['expect_answer_quality']}"
    if "expect_state_directive" in turn_spec:
        assert res.get("stateDirective") == turn_spec["expect_state_directive"], (
            f"{tag} stateDirective {res.get('stateDirective')} != {turn_spec['expect_state_directive']}"
        )
    if "expect_r6_attribution" in turn_spec:
        assert res.get("r6Attribution") == turn_spec["expect_r6_attribution"], (
            f"{tag} r6Attribution {res.get('r6Attribution')} != {turn_spec['expect_r6_attribution']}"
        )
    if "expect_scaffolded_pass" in turn_spec:
        assert bool(res.get("scaffoldedPass")) is bool(turn_spec["expect_scaffolded_pass"]), (
            f"{tag} scaffoldedPass {res.get('scaffoldedPass')}"
        )
    if "expect_enqueue_r1_blind" in turn_spec:
        assert bool(res.get("enqueueR1Blind")) is bool(turn_spec["expect_enqueue_r1_blind"]), (
            f"{tag} enqueueR1Blind {res.get('enqueueR1Blind')}"
        )
    if turn_spec.get("expect_board_empty"):
        assert (res.get("boardLines") or []) == [], f"{tag} expected empty boardLines, got {res.get('boardLines')}"
    if "expect_replaced" in turn_spec:
        assert bool(res["replaced"]) is bool(turn_spec["expect_replaced"]), f"{tag} replaced {res['replaced']}"
    if "expect_evidence_contains" in turn_spec:
        needle = turn_spec["expect_evidence_contains"]
        assert any(needle in ev for ev in res["evidence"]), f"{tag} evidence missing {needle}: {res['evidence']}"
    if "expect_board_lines_min" in turn_spec:
        lines = len(res.get("boardLines") or [])
        assert lines >= turn_spec["expect_board_lines_min"], f"{tag} boardLines {lines} too few"
    if "expect_board_lines_max" in turn_spec:
        lines = len(res.get("boardLines") or [])
        assert lines <= turn_spec["expect_board_lines_max"], f"{tag} boardLines {lines} too many"
    if "expect_speech_max_chars" in turn_spec:
        limit = turn_spec["expect_speech_max_chars"]
        assert len(res["speech"]) <= limit + 24, f"{tag} speech {len(res['speech'])} chars > {limit}"
    if turn_spec.get("forbid_answer_leak"):
        _check_no_leak(case, res)
    if str(case.get("mode") or "").lower() in {"explain", "transition", "recap"}:
        assert res["accepted"] is False, f"{tag} non-grading mode returned accepted=True"
        assert res.get("masteryDeltas") == [], f"{tag} non-grading mode wrote masteryDeltas"
    if turn_spec.get("expect_recap_has_hook"):
        speech = res["speech"]
        assert "下次课" in speech, f"{tag} recap speech missing next-class hook: {speech}"
        assert "自问" in speech or "自测" in speech, f"{tag} recap speech missing self-test question: {speech}"
        assert len(res.get("boardLines") or []) >= 4, f"{tag} recap board too short"


def assert_plan_contract(plan: dict, max_steps: int) -> None:
    assert plan["schemaVersion"] == "lesson-plan-v1", f"plan schemaVersion {plan.get('schemaVersion')}"
    assert isinstance(plan["steps"], list) and plan["steps"], "plan.steps empty"
    assert len(plan["steps"]) <= max_steps, f"plan.steps {len(plan['steps'])} > {max_steps}"
    for step in plan["steps"]:
        for key in ("title", "goal", "mode", "explain_seed", "key_concepts", "probe_question",
                    "common_wrong_answers", "verify_action", "node_id", "verify_kind"):
            assert key in step, f"plan step missing {key}: {step}"
        assert len(step["key_concepts"]) >= 2, f"plan step key_concepts < 2: {step}"
        # key_concepts must be real concepts, not restated soft-skill phrases
        for kw in step["key_concepts"]:
            assert len(kw) >= 2, f"plan step key_concept too short: {kw}"
            assert kw not in plan["misconceptions"], f"key_concept duplicated a misconception phrase: {kw}"
        assert step["verify_kind"] in {"predict_then_verify", "verbal_recap"}, (
            f"plan step verify_kind invalid: {step['verify_kind']}"
        )
        # Speakability gate: seeds/actions must be directly readable by TTS.
        for field in ("explain_seed", "verify_action"):
            value = step[field]
            assert is_speech_friendly(value, PLAN_SPOKEN_MAX_CHARS), (
                f"plan step {field} not speech-friendly ({len(value)} chars): {value}"
            )
        preds = step.get("verify_predictions")
        assert isinstance(preds, list) and 2 <= len(preds) <= 3, (
            f"plan step verify_predictions must contain 2-3 items: {preds}"
        )
        assert all(isinstance(p, str) and p.strip() for p in preds), f"empty verify_predictions entry: {preds}"
    assert plan["prerequisite_chain"], "plan.prerequisite_chain empty"
    for item in plan["prerequisite_chain"]:
        assert isinstance(item, dict), f"prerequisite_chain item not structured: {item}"
        for key in ("node_id", "label", "why_needed"):
            assert item.get(key), f"prerequisite_chain item missing {key}: {item}"
    assert plan["misconceptions"], "plan.misconceptions empty"
    assert plan["predict_questions"], "plan.predict_questions empty"
    assert plan["verify_steps"], "plan.verify_steps empty"


def run_plan_case(base: str, token: str) -> dict:
    max_steps = 3
    status, plan = http_json(
        f"{base}/v1/lesson/plan",
        method="POST",
        payload={
            "course_id": "plan-eval",
            "subject_category": "计算机与编程",
            "material_title": "Redis 缓存一致性实战",
            "material_excerpt": "删除缓存具备幂等性，写多读少场景可避免并发覆盖与白算。\n"
            "缓存穿透可用布隆过滤器拦截，避免无效查询压垮数据库。\n"
            "双写一致性需处理删除失败后的重试补偿。",
            "section_titles": ["为什么删缓存而不是更新缓存", "布隆过滤器拦截穿透", "删除失败的重试补偿"],
            "max_steps": max_steps,
        },
        token=token,
    )
    assert status == 200, f"/v1/lesson/plan returned {status}: {plan}"
    assert_plan_contract(plan, max_steps)
    return plan


def run_sse_case(base: str, token: str) -> tuple[str, float]:
    status, events, first_delta_ms = http_sse(
        f"{base}/v1/lesson/turn",
        {
            "course_name": "编程 · Redis 缓存与双写一致性",
            "subject_category": "计算机与编程",
            "question": "为什么改完数据库后选择删缓存，而不是直接更新缓存？",
            "expected_keywords": ["幂等", "写多读少"],
            "student_answer": "不知道",
            "attempt_count": 1,
            "stream": True,
        },
        token=token,
    )
    assert status == 200, f"SSE returned {status}"
    assert any(ev == "delta" for ev, _ in events), "SSE stream produced no delta frames"
    assert any(ev == "turn" for ev, _ in events), "SSE stream produced no final turn frame"
    turn = sse_final_turn(events)
    assert "speech" in turn and turn["speech"], "SSE final turn missing speech"
    streamed = delta_text(events)
    leaked = [kw for kw in ("幂等", "写多读少") if kw in streamed]
    assert not leaked, f"SSE deltas leaked answer keywords: {leaked}"
    return streamed, first_delta_ms


def _flatten_gateway_prompt(call_body: dict[str, Any]) -> str:
    parts: list[str] = []
    if call_body.get("system"):
        parts.append(str(call_body["system"]))
    for msg in call_body.get("messages") or []:
        if isinstance(msg, dict) and msg.get("content") is not None:
            parts.append(str(msg["content"]))
    return "\n".join(parts)


def _assert_cassette_step(
    cassette_id: str,
    step_idx: int,
    step: dict[str, Any],
    res: dict[str, Any],
    events: list[tuple[str, str]] | None,
    gateway_call: dict[str, Any],
) -> None:
    tag = f"{cassette_id}#turn{step_idx + 1}"
    prompt_text = _flatten_gateway_prompt(gateway_call["body"])
    req_payload = dict(step.get("request") or {})
    endpoint = str(step.get("endpoint") or "/v1/lesson/turn")

    if endpoint == "/v1/lesson/plan":
        exp = dict(step.get("expect_plan") or {})
        max_steps = int(req_payload.get("max_steps") or 6)
        assert_plan_contract(res, max_steps)
        if "source" in exp:
            assert res.get("source") == exp["source"], f"{tag} plan source {res.get('source')}"
        if "degraded" in exp:
            assert bool(res.get("degraded")) is bool(exp["degraded"]), f"{tag} plan degraded {res.get('degraded')}"
        if "min_steps" in exp:
            assert len(res["steps"]) >= int(exp["min_steps"]), f"{tag} too few steps"
        if "max_steps" in exp:
            assert len(res["steps"]) <= int(exp["max_steps"]), f"{tag} too many steps"
        titles = [s["title"] for s in res["steps"]]
        for expected_title in exp.get("titles_include") or []:
            assert expected_title in titles, f"{tag} missing planned section {expected_title} in {titles}"
        for needle in exp.get("upstream_prompt_contains") or []:
            assert needle in prompt_text, f"{tag} upstream prompt missing {needle}"
        for needle in exp.get("upstream_prompt_not_contains") or []:
            assert needle not in prompt_text, f"{tag} upstream prompt leaked forbidden {needle}"
        return

    exp = dict(step.get("expect") or {})
    mapped_spec: dict[str, Any] = {}
    key_map = {
        "accepted": "expect_accepted",
        "next_action": "expect_next_action",
        "r_stage": "expect_r_stage",
        "mode": "expect_mode",
        "replaced": "expect_replaced",
        "partial_hits": "expect_partial_hits",
        "missing_concepts": "expect_missing_concepts",
        "error_type": "expect_error_type",
        "evidence_contains": "expect_evidence_contains",
        "forbid_answer_leak": "forbid_answer_leak",
        "expect_recap_has_hook": "expect_recap_has_hook",
    }
    for src_key, dst_key in key_map.items():
        if src_key in exp:
            mapped_spec[dst_key] = exp[src_key]
    case_stub = dict(req_payload, id=tag)
    assert_turn_expectations(case_stub, mapped_spec, res)

    if exp.get("mastery_deltas_empty"):
        assert res.get("masteryDeltas") == [], f"{tag} expected empty masteryDeltas, got {res.get('masteryDeltas')}"
    if exp.get("reveal_plan_non_empty"):
        assert res.get("revealPlan"), f"{tag} expected non-empty revealPlan"
    if "reveal_plan_equals" in exp:
        assert res.get("revealPlan") == exp["reveal_plan_equals"], f"{tag} revealPlan {res.get('revealPlan')}"
    speech = str(res.get("speech") or "")
    for needle in exp.get("speech_contains") or []:
        assert needle in speech, f"{tag} speech missing {needle}: {speech}"
    for needle in exp.get("speech_not_contains") or []:
        assert needle not in speech, f"{tag} speech contained forbidden {needle}: {speech}"
    for needle in exp.get("upstream_prompt_contains") or []:
        assert needle in prompt_text, f"{tag} upstream prompt missing {needle}"
    for needle in exp.get("upstream_prompt_not_contains") or []:
        assert needle not in prompt_text, f"{tag} upstream prompt contained forbidden {needle}"

    if events is not None:
        streamed = delta_text(events)
        if exp.get("expect_sse_deltas"):
            assert streamed, f"{tag} expected non-empty SSE delta speech"
        for needle in exp.get("delta_not_contains") or []:
            assert needle not in streamed, f"{tag} SSE delta leaked forbidden {needle}: {streamed}"


def run_cassette_suite(base: str, token: str, cassettes_dir: Path = CASSETTES_DIR) -> tuple[int, int]:
    paths = sorted(cassettes_dir.glob("*.json")) if cassettes_dir.exists() else []
    assert paths, f"no cassette files found under {cassettes_dir}"
    total_turns = 0
    for path in paths:
        cassette = json.loads(path.read_text(encoding="utf-8"))
        cid = str(cassette.get("id") or path.stem)
        turns = list(cassette.get("turns") or [])
        assert turns, f"cassette {cid} has no turns"
        queue = [dict(t.get("upstream_response") or {}) for t in turns]
        with _MockGateway(queue=queue) as gw:
            prior_hits: list[str] = []
            prior_missing: list[str] = []
            for idx, step in enumerate(turns):
                endpoint = str(step.get("endpoint") or "/v1/lesson/turn")
                req_payload = dict(step.get("request") or {})
                if endpoint == "/v1/lesson/turn" and not cassette.get("three_tier"):
                    req_payload.setdefault("three_tier", False)
                if step.get("carry_prior_state") and endpoint == "/v1/lesson/turn":
                    req_payload.setdefault("recent_partial_hits", list(prior_hits))
                    req_payload.setdefault("recent_missing_concepts", list(prior_missing))
                events: list[tuple[str, str]] | None = None
                if endpoint == "/v1/lesson/plan":
                    status, res = http_json(f"{base}/v1/lesson/plan", method="POST", payload=req_payload, token=token)
                    assert status == 200, f"{cid}#turn{idx + 1} HTTP {status}: {res}"
                elif step.get("stream"):
                    req_payload["stream"] = True
                    status, events, _ = http_sse(f"{base}/v1/lesson/turn", req_payload, token=token)
                    assert status == 200, f"{cid}#turn{idx + 1} SSE HTTP {status}"
                    res = sse_final_turn(events)
                else:
                    status, res = http_json(f"{base}/v1/lesson/turn", method="POST", payload=req_payload, token=token)
                    assert status == 200, f"{cid}#turn{idx + 1} HTTP {status}: {res}"

                assert idx < len(gw.calls), f"{cid}#turn{idx + 1} gateway was not called"
                _assert_cassette_step(cid, idx, step, res, events, gw.calls[idx])
                if endpoint == "/v1/lesson/turn":
                    prior_hits = list(dict.fromkeys(prior_hits + list(res.get("partialHits") or [])))
                    prior_missing = list(res.get("missingConcepts") or [])
                total_turns += 1
    return len(paths), total_turns


def verify_cors_and_web_html(base: str, strict_web_html: bool = False) -> tuple[str, str]:
    """Validate CORS across browser origins (null/file/localhost) and Web HTML protocol alignment."""
    for origin, expected_allow in (
        ("null", "null"),
        ("http://localhost:5173", "http://localhost:5173"),
        ("http://127.0.0.1:8787", "http://127.0.0.1:8787"),
        ("https://evil.example.com", None),
    ):
        for route in ("/health", "/v1/lesson/turn", "/v1/lesson/plan", "/v1/state/sync"):
            req = urllib.request.Request(
                f"{base}{route}",
                headers={"Origin": origin, "Access-Control-Request-Method": "POST"},
                method="OPTIONS",
            )
            with urllib.request.urlopen(req, timeout=10.0) as resp:
                assert resp.status == 204, f"OPTIONS {route} returned {resp.status}"
                allow_origin = resp.headers.get("Access-Control-Allow-Origin")
                assert allow_origin == expected_allow, (
                    f"CORS {route} origin={origin!r} got {allow_origin!r} != {expected_allow!r}"
                )
                if expected_allow is not None:
                    allow_headers = (resp.headers.get("Access-Control-Allow-Headers") or "").lower()
                    assert "authorization" in allow_headers and "content-type" in allow_headers, (
                        f"CORS {route} missing required Allow-Headers: {allow_headers}"
                    )

    # Actual GET /health with Origin: null (Chromium standalone / local HTML)
    health_req = urllib.request.Request(f"{base}/health", headers={"Origin": "null"}, method="GET")
    with urllib.request.urlopen(health_req, timeout=10.0) as resp:
        assert resp.status == 200 and resp.headers.get("Access-Control-Allow-Origin") == "null"

    repo_root = Path(__file__).resolve().parents[2]
    web_sample = repo_root / "outputs" / "02-语音家教体验小样.html"
    app_index = repo_root / "outputs" / "同桌老师.app" / "Contents" / "Resources" / "app" / "index.html"
    if not web_sample.is_file():
        return "cors=OK", "web_html=skipped(missing)"

    raw_html = web_sample.read_bytes()
    html_text = raw_html.decode("utf-8")
    assert "<script" in html_text and "</script>" in html_text, "Web HTML missing script tags"
    if app_index.is_file():
        assert app_index.read_bytes() == raw_html, (
            "outputs/02-语音家教体验小样.html and outputs/同桌老师.app/Contents/Resources/app/index.html diverged"
        )

    is_v5_synced = "/v1/lesson/turn" in html_text and "/v1/lesson/plan" in html_text
    if not is_v5_synced:
        if strict_web_html:
            raise AssertionError("Web HTML still pre-Round-5 (missing /v1/lesson/turn or /v1/lesson/plan)")
        return "cors=OK", "web_html=pending(awaiting-web-ui)"

    required_tokens = (
        "/v1/lesson/turn",
        "/v1/lesson/plan",
        "/health",
        "8787",
        "revealPlan",
        "recap",
        "verify_predictions",
        "openArticleCompilerModal",
        "feynman_closed_book",
        "今日已修正盲区",
    )
    missing = [tok for tok in required_tokens if tok not in html_text]
    assert not missing, f"Web HTML missing Round 5 protocol tokens: {missing}"
    assert "errorGeneLabels" in html_text or "error_gene" in html_text, "Web HTML missing error_gene protocol wiring"
    return "cors=OK", "web_html=OK"


def verify_compiler_pass4_and_linter_gate(base: str, token: str) -> str:
    """Verify Pass 4 deterministic linter rules and single-retry rewrite via /v1/lesson/plan."""
    sample_rubric = [
        {"id": "p1", "claim": "并发读击穿到旧库", "required_logic": "先删缓存窗口内读请求穿透查库"},
        {"id": "p2", "claim": "旧值覆盖新缓存", "required_logic": "慢写回把旧值写进缓存覆盖新数据"},
    ]
    closed_node = {
        "node_id": "n-1",
        "hidden_topic_label": "缓存双写顺序",
        "try_first_prompt": "是不是先更新数据库再删除缓存就一定没问题？",
        "board_lines": ["先删缓存窗口", "并发读穿透旧库", "慢写覆盖新值"],
        "rubric_points": sample_rubric,
        "common_traps": [{"type": "reversed_causality", "pattern": "先删后改"}],
        "r5_verify_twist": "如果删缓存请求超时丢失了怎么办？",
    }
    assert any(i["code"] == "closed_yes_no_prompt" for i in lint_compiled_node(closed_node)), (
        "Pass 4 failed to block closed yes/no prompt"
    )

    leak_node = {
        **closed_node,
        "try_first_prompt": "当出现并发读击穿到旧库的时候，为什么紧接着发生旧值覆盖新缓存？",
    }
    assert any(i["code"] == "prompt_leaks_rubric" for i in lint_compiled_node(leak_node)), (
        "Pass 4 failed to block answer leak"
    )

    out_of_bounds_node = {
        **closed_node,
        "try_first_prompt": "某次商品改价恰好遇上秒杀流量，为什么线上缓存却稳定停留在了昨天旧价格？",
        "rubric_points": [{"id": "p1", "claim": "唯一要点", "required_logic": "只有1条越界"}],
        "board_lines": [],
    }
    oob_codes = {i["code"] for i in lint_compiled_node(out_of_bounds_node)}
    assert "rubric_count_out_of_bounds" in oob_codes, f"Expected rubric_count_out_of_bounds, got {oob_codes}"
    assert "board_lines_out_of_bounds" in oob_codes, f"Expected board_lines_out_of_bounds, got {oob_codes}"
    bundle_check = lint_compiled_nodes([closed_node, leak_node])
    assert not bundle_check["passed"] and not bundle_check["node_count_ok"], "Bundle <3 nodes must fail Pass 4"

    mock_queue = [
        {"status": 200, "json_body": {"causal_chains": [
            {"chain_id": "c1", "topic_label": "双写时序", "premise": "高并发读写交错", "mechanism": "先改库后删缓存", "outcome": "真值先落盘", "failure_boundary": "先删缓存窗口被并发读倒灌"},
            {"chain_id": "c2", "topic_label": "缓存穿透", "premise": "不存在Key高频攻击", "mechanism": "布隆过滤器前置拦截", "outcome": "保护数据库免被打穿", "failure_boundary": "布隆只支持低频误判不支持轻易删除"},
            {"chain_id": "c3", "topic_label": "延迟双删补偿", "premise": "主从复制存在滞后", "mechanism": "Canal 订阅 binlog 异步重删", "outcome": "最终收敛一致", "failure_boundary": "纯靠固定 sleep 无法适配长尾抖动"},
        ]}},
        {"status": 200, "json_body": {"traps": [
            {"chain_id": "c1", "concept_confusion": "混淆读更新与删缓存", "reversed_causality": "认为先删最干净", "keyword_stuffing": "只背最终一致性"},
            {"chain_id": "c2", "concept_confusion": "混淆雪崩击穿穿透", "reversed_causality": "以为布隆说存在就100%存在", "keyword_stuffing": "只背位图哈希"},
            {"chain_id": "c3", "concept_confusion": "把MQ补偿和强一致画等号", "reversed_causality": "忽略主从延迟窗口", "keyword_stuffing": "只背 Canal 名词"},
        ]}},
        {"status": 200, "json_body": {"nodes": [
            closed_node,
            {
                "node_id": "n-2",
                "hidden_topic_label": "缓存穿透",
                "try_first_prompt": "恶意请求反复查询库中根本不存在的负数订单号，Redis 为什么完全拦不住直接把库压垮？",
                "board_lines": ["恶意查询 -1 -> 缓存未命中", "直接透传 DB -> 仍未命中", "每次请求反复打满 DB 连接"],
                "rubric_points": [
                    {"id": "p1", "claim": "不存在Key反复穿库", "required_logic": "库里没有就无法靠常规写回填充缓存"},
                    {"id": "p2", "claim": "布隆或空值前置拦截", "required_logic": "用位图判定一定不存在或设极短空值"},
                ],
                "common_traps": [{"type": "concept_confusion", "pattern": "混淆热点Key过期击穿与不存在Key穿透"}],
                "r5_verify_twist": "如果布隆过滤器说某个新注册用户不存在，一定绝对可信吗？",
            },
            {
                "node_id": "n-3",
                "hidden_topic_label": "异步补偿边界",
                "try_first_prompt": "如果数据库改完后删缓存这一步恰好网络抖动失败，为什么只靠固定 sleep 二删依然会在高负载时留脏？",
                "board_lines": ["写DB成功 -> 删缓存超时", "主从同步慢于 sleep 时间", "需要 binlog 重试确认收口"],
                "rubric_points": [
                    {"id": "p1", "claim": "固定休眠不可靠", "required_logic": "主从同步延迟波动超出固定等待窗口"},
                    {"id": "p2", "claim": "binlog 异步重删", "required_logic": "靠消息重试实现至少一次幂等删除"},
                ],
                "common_traps": [{"type": "keyword_stuffing", "pattern": "只背 Canal 名字不讲幂等重删"}],
                "r5_verify_twist": "消息队列消费删缓存本身也会失败，如何避免丢消息？",
            },
        ]}},
        {"status": 200, "json_body": {"nodes": [
            {
                "node_id": "n-1",
                "hidden_topic_label": "缓存双写顺序",
                "try_first_prompt": "秒杀改价瞬间有写请求先抹掉外层缓存、后落盘数据库，这微秒空窗里新进来的查价请求怎么惹祸？",
                "board_lines": ["写T1: 清缓存", "读T2: 穿库拿老价回写", "结果: 新价被老价盖死"],
                "rubric_points": sample_rubric,
                "common_traps": [{"type": "reversed_causality", "pattern": "先删后改"}],
                "r5_verify_twist": "如果删缓存请求超时丢失了怎么办？",
            }
        ]}},
    ]
    with _MockGateway(queue=mock_queue) as gw:
        code, compiled = http_json(
            f"{base}/v1/lesson/plan",
            method="POST",
            payload={
                "material_title": "Redis 并发一致性 4-Pass 编译验证",
                "material_text": "并发先删缓存后更新数据库会产生读回填脏数据窗口；不存在Key会导致缓存穿透；binlog补偿保障删除到达。" * 30,
            },
            token=token,
        )
    assert code == 200, f"4-pass plan compile HTTP {code}: {compiled}"
    assert compiled["source"] == "llm" and not compiled["degraded"], f"4-pass plan unexpected source/degraded: {compiled}"
    assert len(gw.calls) == 4, f"Expected 4 LLM calls (3 passes + 1 rewrite), got {len(gw.calls)}"
    assert compiled["compiler_trace"]["rewrite_attempts"] == 1
    assert compiled["compiler_trace"]["lint_passed"] is True
    assert 3 <= len(compiled.get("nodes") or []) <= 5
    return "adversarial_compiler_linter=OK"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="oneByone backend evaluation gate")
    parser.add_argument("--live", action="store_true", help="also run live-LLM cases (requires GLM_API_KEY)")
    parser.add_argument("--strict-web-html", action="store_true", help="fail if Web HTML lacks v5 /v1/lesson wiring")
    args = parser.parse_args(argv)

    os.environ.pop("TUTOR_SESSION_TOKEN", None)
    os.environ.pop("TUTOR_ALLOW_DEV_ANON", None)
    original_state_dir = backend_server.STATE_DIR
    tmp_dir = tempfile.TemporaryDirectory(prefix="onebyone_eval_")
    backend_server.STATE_DIR = Path(tmp_dir.name)
    httpd = ThreadingHTTPServer(("127.0.0.1", 0), TutorBackendHandler)
    port = httpd.server_address[1]
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{port}"
    token = "eval-token-001"

    try:
        # 1. Health + fail-closed auth
        code, health = http_json(f"{base}/health")
        assert code == 200 and health["status"] == "ok", f"health failed: {code} {health}"

        code, _ = http_json(f"{base}/v1/lesson/turn", method="POST", payload={"student_answer": "hi"})
        assert code == 401, f"expected 401 fail-closed without token, got {code}"

        os.environ["TUTOR_SESSION_TOKEN"] = token
        code, _ = http_json(f"{base}/v1/lesson/turn", method="POST", payload={"student_answer": "hi"})
        assert code == 401, f"expected 401 without token, got {code}"

        code, res = http_json(f"{base}/v1/lesson/turn", method="POST", payload="{bad-json", token=token)
        assert code == 400 and res["error"] == "invalid_json", f"expected 400 invalid_json, got {code}"

        cases: list[dict] = json.loads(CASES_PATH.read_text(encoding="utf-8"))
        legacy = [c for c in cases if "turns" not in c]
        multi = [c for c in cases if "turns" in c]

        # 2. Legacy single-turn cases (keep behaviour contract stable)
        latencies: list[float] = []
        for case in legacy:
            t0 = time.perf_counter()
            res = run_single_turn_case(base, token, case, {"student_answer": case["student_answer"]})
            latencies.append((time.perf_counter() - t0) * 1000)
            assert_turn_expectations(case, {}, res)

        # 3. Multi-turn / mock-gateway / non-grading cases
        multi_passed = 0
        for case in multi:
            mock_queue = case.get("mock_gateway_queue")
            mock_reply = case.get("mock_gateway_reply")
            context_manager = (
                _MockGateway(queue=[{"status": 200, "json_body": item} for item in mock_queue])
                if mock_queue
                else (_MockGateway(mock_reply) if mock_reply else None)
            )
            try:
                if context_manager is not None:
                    context_manager.__enter__()
                prior_hits: list[str] = []
                prior_missing: list[str] = []
                for turn_spec in case["turns"]:
                    res = run_single_turn_case(
                        base, token, case, turn_spec,
                        prior_partial_hits=prior_hits or None,
                        prior_missing=prior_missing or None,
                    )
                    assert_turn_expectations(case, turn_spec, res)
                    prior_hits = list(dict.fromkeys(prior_hits + list(res.get("partialHits") or [])))
                    prior_missing = list(res.get("missingConcepts") or [])
                    multi_passed += 1
            finally:
                if context_manager is not None:
                    context_manager.__exit__()

        # 4. Guardian unit invariants (clamping + strict-evidence gate)
        clamped = guardian_validate(
            {"speech": "长文本。" * 90, "evidence": [], "confidence": 0.92, "nextAction": "advance"},
            subject_category="计算机与编程",
            is_remote=True,
        )
        assert len(clamped["speech"]) <= 240
        assert "guardian:clamped-speech-length" in clamped["evidence"]
        assert "guardian:missing-evidence" in clamped["evidence"]
        assert clamped["confidence"] <= 0.5

        # 5. SSE streaming contract + anti-leak in the delta phase
        streamed, first_delta_ms = run_sse_case(base, token)

        # 6. /v1/lesson/plan contract, plus degrade-never-500 under a broken gateway
        plan = run_plan_case(base, token)
        mock_plan = {
            "schemaVersion": "lesson-plan-v1",
            "goals": ["讲清删缓存的幂等性与写多读少场景"],
            "prerequisite_chain": ["缓存定义", "幂等性", "并发覆盖"],
            "misconceptions": ["以为删缓存只是为了省内存"],
            "predict_questions": ["如果改成更新缓存，高并发下会出现什么现象？"],
            "verify_steps": ["口述预测 -> 对比日志 -> 说出差异原因"],
            "steps": [
                {
                    "index": 0,
                    "title": "为什么删缓存而不是更新缓存",
                    "goal": "能讲清幂等与写多读少",
                    "mode": "explain",
                    "explain_seed": "删除是幂等的，更新会带来并发覆盖与白算。",
                    "key_concepts": ["幂等", "写多读少"],
                    "probe_question": "写多读少场景下直接更新缓存会白算什么？",
                    "common_wrong_answers": ["只为省内存"],
                    "verify_action": "predict_then_verify",
                },
                {
                    "index": 1,
                    "title": "布隆过滤器拦截缓存穿透",
                    "goal": "能说清布隆如何挡在数据库前面",
                    "mode": "ask",
                    "explain_seed": "布隆过滤器用位数组判断 key 一定不存在。",
                    "key_concepts": ["布隆过滤器", "缓存穿透"],
                    "probe_question": "布隆过滤器说存在时一定存在吗？",
                    "common_wrong_answers": ["以为不存在也有误判"],
                    "verify_action": "verbal_recap",
                },
            ],
        }
        with _MockGateway(mock_plan):
            status, llm_plan = http_json(
                f"{base}/v1/lesson/plan",
                method="POST",
                payload={
                    "material_title": "Redis 缓存一致性实战",
                    "material_excerpt": "删除缓存具备幂等性，写多读少可避免白算。",
                    "section_titles": ["删除还是更新", "布隆过滤器"],
                    "max_steps": 4,
                },
                token=token,
            )
        assert status == 200, f"plan(llm) status {status}"
        assert llm_plan["source"] == "llm", f"plan(llm) source {llm_plan.get('source')}"
        assert len(llm_plan["steps"]) == 2, f"plan(llm) steps {len(llm_plan['steps'])}"
        assert_plan_contract(llm_plan, 2)

        # 6b. Speakability gate must sanitize LLM seeds that contain Markdown/formulas.
        markdown_plan = dict(mock_plan)
        markdown_plan["steps"] = [
            dict(mock_plan["steps"][0], explain_seed="**f'(x)=0** 只是必要条件 -> 还要看符号变化"),
            dict(mock_plan["steps"][1], verify_action="`redis-cli` **run** `--stat`"),
        ]
        markdown_plan["prerequisite_chain"] = ["先修：导数定义", {"label": "幂等删除", "why_needed": "缺了它就会重复扣减"}]
        with _MockGateway(markdown_plan):
            status, sanitized_plan = http_json(
                f"{base}/v1/lesson/plan",
                method="POST",
                payload={"material_title": "Redis", "section_titles": ["A", "B"], "max_steps": 2},
                token=token,
            )
        assert status == 200, f"plan(sanitized) status {status}"
        for step in sanitized_plan["steps"]:
            for field in ("explain_seed", "verify_action"):
                assert is_speech_friendly(step[field], PLAN_SPOKEN_MAX_CHARS), (
                    f"sanitized plan {field} still not speakable: {step[field]}"
                )
        for item in sanitized_plan["prerequisite_chain"]:
            assert isinstance(item, dict) and item.get("node_id") and item.get("label") and item.get("why_needed"), (
                f"string prerequisite chain not normalised: {item}"
            )

        with _MockGateway(raise_401=True):
            status, degraded_plan = http_json(
                f"{base}/v1/lesson/plan",
                method="POST",
                payload={
                    "material_title": "退化测试",
                    "material_excerpt": "任意内容",
                    "section_titles": ["A", "B"],
                    "max_steps": 2,
                },
                token=token,
            )
        assert status == 200, f"plan degraded status {status}"
        assert degraded_plan["degraded"] is True, "plan should degrade to rule-based on gateway failure"
        assert degraded_plan["steps"], "degraded plan has no steps"

        # 7. LearnerState sync + optimistic concurrency + logical delete
        state_file = backend_server.STATE_DIR / "eval_student.json"
        if state_file.exists():
            state_file.unlink()
        code, sync_res = http_json(
            f"{base}/v1/state/sync",
            method="POST",
            payload={"user_id": "eval_student", "state": {"mastered": ["rq-2"], "streak_days": 3}},
            token=token,
        )
        assert code == 200 and sync_res["status"] == "synced"
        v1 = sync_res["version"]
        code, _ = http_json(
            f"{base}/v1/state/sync",
            method="POST",
            payload={"user_id": "eval_student", "expected_version": v1 + 9, "state": {}},
            token=token,
        )
        assert code == 409, f"expected 409 version conflict, got {code}"
        code, fetched = http_json(f"{base}/v1/state/sync?user_id=eval_student", token=token)
        assert code == 200 and fetched["state"]["mastered"] == ["rq-2"]
        code, deleted = http_json(f"{base}/v1/state/sync?user_id=eval_student", method="DELETE", token=token)
        assert code == 200 and deleted["existed"] is True and deleted["logical"] is True
        assert state_file.exists() and json.loads(state_file.read_text())["is_deleted"] is True
        code, after_del = http_json(f"{base}/v1/state/sync?user_id=eval_student", token=token)
        assert code == 200 and after_del["state"] is None

        # 8. SSRF policy
        assert _is_safe_upstream_url("https://open.bigmodel.cn/api/paas/v4/chat/completions") is True
        assert _is_safe_upstream_url("http://169.254.169.254/latest/meta-data/") is False
        assert _is_safe_upstream_url("http://example.com/v1/tts") is False

        # 8b. Offline LLM Cassette multi-turn replay regression suite
        cassette_files, cassette_turns = run_cassette_suite(base, token)

        # 8c. CORS preflight (Origin: null / localhost) & lightweight Web HTML protocol check
        cors_note, web_html_note = verify_cors_and_web_html(base, strict_web_html=args.strict_web_html)

        # 8d. Pass 4 Linter + 4-Pass Adversarial Compiler single-rewrite contract
        compiler_note = verify_compiler_pass4_and_linter_gate(base, token)

        # 9. Optional live LLM smoke (never part of the offline gate)
        live_note = "live=skipped"
        live_cases = [c for c in cases if c.get("live_only")]
        if args.live and live_cases:
            if not (os.environ.get("GLM_API_KEY") or os.environ.get("OPENAI_API_KEY")):
                live_note = "live=skipped(no-key)"
            else:
                for case in live_cases:
                    for turn_spec in case["turns"]:
                        res = run_single_turn_case(base, token, case, turn_spec)
                        assert_turn_expectations(case, turn_spec, res)
                live_note = f"live={len(live_cases)}/passed"

        avg_ms = sum(latencies) / len(latencies) if latencies else 0.0
        print(
            f"EVAL_PASSED legacy={len(legacy)}/{len(legacy)} multi_turns={multi_passed} "
            f"cases={len(cases)} avg_latency_ms={avg_ms:.2f} first_sse_delta_ms={first_delta_ms:.1f} "
            f"plan_steps={len(plan['steps'])} guardian=OK sse=OK plan=OK "
            f"cassette=OK cassette_files={cassette_files} cassette_turns={cassette_turns} "
            f"{cors_note} {web_html_note} {compiler_note} security_and_logical_delete=OK {live_note}"
        )
        return 0
    finally:
        httpd.shutdown()
        httpd.server_close()
        backend_server.STATE_DIR = original_state_dir
        os.environ.pop("TUTOR_SESSION_TOKEN", None)
        tmp_dir.cleanup()


if __name__ == "__main__":
    sys.exit(main())
