#!/usr/bin/env python3
"""Unit and integration tests for work/TutorBackend/server.py."""

from __future__ import annotations

import base64
import http.client
import json
import os
import socket
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from unittest import mock

import server as backend_server


class TutorBackendUnitTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp_dir = tempfile.TemporaryDirectory(prefix="tutor_backend_test_")
        self.orig_state_dir = backend_server.STATE_DIR
        self.orig_rate_limiter = backend_server._RATE_LIMITER
        backend_server.STATE_DIR = Path(self.tmp_dir.name)
        backend_server._RATE_LIMITER = backend_server.SlidingWindowRateLimiter()
        self.orig_env = dict(os.environ)

        os.environ["TUTOR_SESSION_TOKEN"] = "test-secret-token"
        os.environ.pop("GLM_API_KEY", None)
        os.environ.pop("OPENAI_API_KEY", None)
        os.environ.pop("GLM_BASE_URL", None)
        os.environ.pop("CLOUD_TTS_URL", None)

        self.srv = ThreadingHTTPServer(("127.0.0.1", 0), backend_server.TutorBackendHandler)
        self.port = self.srv.server_address[1]
        self.thread = threading.Thread(target=self.srv.serve_forever, daemon=True)
        self.thread.start()

    def tearDown(self) -> None:
        self.srv.shutdown()
        self.srv.server_close()
        backend_server.STATE_DIR = self.orig_state_dir
        backend_server._RATE_LIMITER = self.orig_rate_limiter
        os.environ.clear()
        os.environ.update(self.orig_env)
        self.tmp_dir.cleanup()

    def _raw_request(
        self,
        method: str,
        path: str,
        body: bytes | None = None,
        headers: dict[str, str] | None = None,
    ) -> tuple[int, dict[str, str], bytes]:
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        try:
            hdrs = dict(headers or {})
            conn.request(method, path, body=body, headers=hdrs)
            resp = conn.getresponse()
            data = resp.read()
            resp_headers = {k.lower(): v for k, v in resp.getheaders()}
            return resp.status, resp_headers, data
        finally:
            conn.close()

    def test_sanitize_user_id_prevents_traversal_and_empty_names(self) -> None:
        self.assertEqual(backend_server.sanitize_user_id(""), "default")
        self.assertEqual(backend_server.sanitize_user_id("..."), "default")
        self.assertEqual(backend_server.sanitize_user_id("///"), "default")
        self.assertEqual(backend_server.sanitize_user_id("../etc/passwd"), "_etc_passwd")
        self.assertEqual(backend_server.sanitize_user_id("stu_01-a"), "stu_01-a")

    def test_ssrf_url_validation_and_dns_rebinding_defense(self) -> None:
        self.assertTrue(backend_server._is_safe_upstream_url("http://127.0.0.1:8080/health"))
        self.assertTrue(backend_server._is_safe_upstream_url("http://[::1]:8080/health"))
        self.assertFalse(backend_server._is_safe_upstream_url("https://user:pass@open.bigmodel.cn/v1"))
        self.assertFalse(backend_server._is_safe_upstream_url("https://metadata.internal/token"))
        self.assertFalse(backend_server._is_safe_upstream_url("https://service.local/api"))
        self.assertFalse(backend_server._is_safe_upstream_url("http://10.0.0.1/api"))
        self.assertFalse(backend_server._is_safe_upstream_url("https://[::ffff:127.0.0.1]/api"))

        # Simulate DNS resolving an external-looking hostname to link-local metadata IP
        def fake_private_dns(*_args: object, **_kwargs: object) -> list[tuple[object, ...]]:
            return [(socket.AF_INET, socket.SOCK_STREAM, 6, "", ("169.254.169.254", 0))]

        self.assertFalse(backend_server._is_safe_upstream_url("https://rebind.example.com/v1", resolver=fake_private_dns))

        def fake_public_dns(*_args: object, **_kwargs: object) -> list[tuple[object, ...]]:
            return [(socket.AF_INET, socket.SOCK_STREAM, 6, "", ("93.184.216.34", 0))]

        self.assertTrue(backend_server._is_safe_upstream_url("https://api.example.com/v1", resolver=fake_public_dns))

        # macOS TUN proxy fake-IP pool (198.18.0.0/15 & 2001:2::/48): allowed only on resolved domain names, never literal IPs
        def fake_tun_dns(*_args: object, **_kwargs: object) -> list[tuple[object, ...]]:
            return [(socket.AF_INET, socket.SOCK_STREAM, 6, "", ("198.18.0.23", 0))]

        def fake_dual_stack_tun_dns(*_args: object, **_kwargs: object) -> list[tuple[object, ...]]:
            return [
                (socket.AF_INET, socket.SOCK_STREAM, 6, "", ("198.18.0.24", 0)),
                (socket.AF_INET6, socket.SOCK_STREAM, 6, "", ("2001:2::22", 0, 0, 0)),
            ]

        self.assertTrue(backend_server._is_safe_upstream_url("https://open.bigmodel.cn/v1", resolver=fake_tun_dns))
        self.assertTrue(backend_server._is_safe_upstream_url("https://open.bigmodel.cn/v1", resolver=fake_dual_stack_tun_dns))
        self.assertFalse(backend_server._is_safe_upstream_url("http://198.18.0.23/v1"))
        self.assertFalse(backend_server._is_safe_upstream_url("http://[2001:2::22]/v1"))

    def test_extract_json_object_handles_fences_and_trailing_braces(self) -> None:
        raw = '思考过程略...\n```json\n{"speech": "好的", "accepted": true}\n```\n补充说明：{非JSON}'
        extracted = backend_server.extract_json_object(raw)
        self.assertEqual(json.loads(extracted), {"speech": "好的", "accepted": True})

    def test_guardian_validate_tolerates_malformed_types_and_is_idempotent(self) -> None:
        malformed = {
            "speech": "太长了" * 100,
            "confidence": None,
            "evidence": "single-string-evidence",
            "boardLines": "单个字符串",
            "expectedConcepts": None,
            "nextAction": "invalid_action",
            "accepted": "true",
        }
        once = backend_server.guardian_validate(malformed, subject_category="计算机与编程", is_remote=True)
        twice = backend_server.guardian_validate(once, subject_category="计算机与编程", is_remote=True)
        self.assertLessEqual(len(once["speech"]), 240)
        self.assertEqual(once["confidence"], 0.85)
        self.assertEqual(once["boardLines"], ["单个字符串"])
        self.assertEqual(once["expectedConcepts"], [])
        self.assertTrue(once["accepted"])
        self.assertEqual(once["nextAction"], "advance")
        self.assertEqual(once["evidence"], ["single-string-evidence", "guardian:clamped-speech-length"])
        self.assertEqual(once, twice)

    def test_negative_content_length_returns_400(self) -> None:
        # http.client computes Content-Length automatically; verify handler check directly via raw socket
        with socket.create_connection(("127.0.0.1", self.port), timeout=5) as sock:
            raw_req = (
                b"POST /v1/lesson/turn HTTP/1.1\r\n"
                b"Host: 127.0.0.1\r\n"
                b"Authorization: Bearer test-secret-token\r\n"
                b"Content-Length: -5\r\n"
                b"Connection: close\r\n\r\n"
            )
            sock.sendall(raw_req)
            resp_bytes = b""
            while True:
                chunk = sock.recv(4096)
                if not chunk:
                    break
                resp_bytes += chunk
        header_part, _, body_part = resp_bytes.partition(b"\r\n\r\n")
        self.assertIn(b"400 Bad Request", header_part)
        self.assertEqual(json.loads(body_part.decode("utf-8"))["error"], "invalid_content_length")

    def test_state_sync_validates_types_and_handles_corrupted_file(self) -> None:
        headers = {
            "Authorization": "Bearer test-secret-token",
            "Content-Type": "application/json",
        }
        status, _, data = self._raw_request(
            "POST",
            "/v1/state/sync",
            body=json.dumps({"user_id": "s1", "expected_version": "abc", "state": {}}).encode("utf-8"),
            headers=headers,
        )
        self.assertEqual(status, 400)
        self.assertEqual(json.loads(data)["error"], "invalid_expected_version")

        status, _, data = self._raw_request(
            "POST",
            "/v1/state/sync",
            body=json.dumps({"user_id": "s1", "state": ["not-a-dict"]}).encode("utf-8"),
            headers=headers,
        )
        self.assertEqual(status, 400)
        self.assertEqual(json.loads(data)["error"], "state_object_required")

        corrupt_path = backend_server.STATE_DIR / "corrupt_user.json"
        corrupt_path.write_text("{broken json", encoding="utf-8")
        status, _, data = self._raw_request(
            "GET",
            "/v1/state/sync?user_id=corrupt_user",
            headers={"Authorization": "Bearer test-secret-token"},
        )
        self.assertEqual(status, 500)
        self.assertEqual(json.loads(data)["error"], "corrupted_state_record")

    def test_cors_preflight_allows_localhost_and_file_origin(self) -> None:
        status, headers, _ = self._raw_request(
            "OPTIONS",
            "/v1/lesson/turn",
            headers={"Origin": "http://127.0.0.1:5173"},
        )
        self.assertEqual(status, 204)
        self.assertEqual(headers.get("access-control-allow-origin"), "http://127.0.0.1:5173")

        status_evil, headers_evil, _ = self._raw_request(
            "OPTIONS",
            "/v1/lesson/turn",
            headers={"Origin": "https://evil.example.com"},
        )
        self.assertEqual(status_evil, 204)
        self.assertIsNone(headers_evil.get("access-control-allow-origin"))

    def test_call_model_gateway_falls_back_cleanly_on_malformed_choices_and_redirects(self) -> None:
        class MalformedGatewayHandler(BaseHTTPRequestHandler):
            def log_message(self, fmt: str, *args: object) -> None:
                return

            def do_POST(self) -> None:
                if self.path == "/redirect":
                    self.send_response(302)
                    self.send_header("Location", "http://169.254.169.254/latest/meta-data/")
                    self.end_headers()
                    return
                body = json.dumps({"choices": []}).encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

        gw = ThreadingHTTPServer(("127.0.0.1", 0), MalformedGatewayHandler)
        gw_thread = threading.Thread(target=gw.serve_forever, daemon=True)
        gw_thread.start()
        try:
            os.environ["GLM_BASE_URL"] = f"http://127.0.0.1:{gw.server_address[1]}/chat"
            turn, reason = backend_server.call_model_gateway({
                "course_name": "Redis",
                "subject_category": "计算机与编程",
                "student_answer": "幂等性",
                "expected_keywords": ["幂等"],
            })
            self.assertIsNone(turn)
            self.assertIn("gateway-empty-choices", reason)

            os.environ["GLM_BASE_URL"] = f"http://127.0.0.1:{gw.server_address[1]}/redirect"
            turn2, reason2 = backend_server.call_model_gateway({"student_answer": "ok"})
            self.assertIsNone(turn2)
            self.assertIn("gateway-http-302", reason2)
        finally:
            gw.shutdown()
            gw.server_close()

    def test_rate_limiter_evicts_excess_keys(self) -> None:
        limiter = backend_server.SlidingWindowRateLimiter(window_sec=60.0, max_keys=10)
        for idx in range(25):
            self.assertTrue(limiter.allow(f"client-{idx}", limit=5, now=100.0))
        self.assertLessEqual(len(limiter._buckets), 10)

    def test_tts_speech_requires_config_and_proxies_valid_audio(self) -> None:
        status, _, data = self._raw_request(
            "POST",
            "/v1/tts/speech",
            body=json.dumps({"text": "你好"}).encode("utf-8"),
            headers={"Authorization": "Bearer test-secret-token", "Content-Type": "application/json"},
        )
        self.assertEqual(status, 503)
        self.assertEqual(json.loads(data)["error"], "cloud_tts_not_configured")

        class MockTTSHandler(BaseHTTPRequestHandler):
            def log_message(self, fmt: str, *args: object) -> None:
                return

            def do_POST(self) -> None:
                payload = b"RIFFfakewavdata"
                self.send_response(200)
                self.send_header("Content-Type", "audio/wav; charset=binary")
                self.send_header("Content-Length", str(len(payload)))
                self.end_headers()
                self.wfile.write(payload)

        tts_srv = ThreadingHTTPServer(("127.0.0.1", 0), MockTTSHandler)
        tts_thread = threading.Thread(target=tts_srv.serve_forever, daemon=True)
        tts_thread.start()
        try:
            os.environ["CLOUD_TTS_URL"] = f"http://127.0.0.1:{tts_srv.server_address[1]}/v1/audio/speech"
            status2, headers2, audio = self._raw_request(
                "POST",
                "/v1/tts/speech",
                body=json.dumps({"text": "你好"}).encode("utf-8"),
                headers={"Authorization": "Bearer test-secret-token", "Content-Type": "application/json"},
            )
            self.assertEqual(status2, 200)
            self.assertEqual(headers2.get("content-type"), "audio/wav")
            self.assertEqual(audio, b"RIFFfakewavdata")
        finally:
            tts_srv.shutdown()
            tts_srv.server_close()

    def test_resolve_model_candidates_respects_custom_non_glm_model(self) -> None:
        old_model = os.environ.get("GLM_MODEL")
        old_fb = os.environ.get("GLM_FALLBACK_MODELS")
        try:
            os.environ["GLM_MODEL"] = "qwen2.5:7b"
            os.environ.pop("GLM_FALLBACK_MODELS", None)
            self.assertEqual(backend_server._resolve_model_candidates({}), ["qwen2.5:7b"])

            os.environ["GLM_MODEL"] = "glm-4.7-flash"
            self.assertEqual(backend_server._resolve_model_candidates({}), ["glm-4.7-flash"])

            os.environ.pop("GLM_MODEL", None)
            self.assertEqual(
                backend_server._resolve_model_candidates({"model_tier": "glm-5.3-flash"}),
                ["glm-5.3-flash", "glm-4.7-flash"],
            )
            self.assertEqual(
                backend_server._resolve_model_candidates({"model_tier": "deepseek-flash"}),
                ["deepseek-flash"],
            )
        finally:
            if old_model is None:
                os.environ.pop("GLM_MODEL", None)
            else:
                os.environ["GLM_MODEL"] = old_model
            if old_fb is None:
                os.environ.pop("GLM_FALLBACK_MODELS", None)
            else:
                os.environ["GLM_FALLBACK_MODELS"] = old_fb

    def test_scripted_turn_escalates_attempts_and_handles_confusion(self) -> None:
        base_payload = {
            "course_name": "Redis",
            "expected_keywords": ["幂等", "写多读少"],
            "question": "为什么删缓存？",
            "student_answer": "因为省内存",
        }
        t1 = backend_server.scripted_turn_decide({**base_payload, "attempt_count": 1})
        t2 = backend_server.scripted_turn_decide({**base_payload, "attempt_count": 2})
        t3 = backend_server.scripted_turn_decide({**base_payload, "attempt_count": 3})
        confused = backend_server.scripted_turn_decide({**base_payload, "student_answer": "没听懂"})

        self.assertFalse(t1["accepted"])
        self.assertEqual(t1["nextAction"], "listen")
        self.assertEqual(t2["nextAction"], "listen")
        self.assertIn("scaffold:attempt-2", t2["evidence"])
        self.assertNotEqual(t1["speech"], t2["speech"])
        # attempt_count >= 3 must NOT leak all keywords or force advance; emits higher-order verification
        self.assertFalse(t3["accepted"])
        self.assertEqual(t3["nextAction"], "listen")
        self.assertIn("scaffold:attempt-3-verify", t3["evidence"])
        self.assertNotIn("写多读少", t3["speech"])
        self.assertEqual(confused["nextAction"], "listen")
        self.assertIn("scaffold:analogy", confused["evidence"])

    def test_call_model_gateway_forwards_dialogue_history(self) -> None:
        captured: dict[str, object] = {}

        class CaptureGatewayHandler(BaseHTTPRequestHandler):
            def log_message(self, fmt: str, *args: object) -> None:
                return

            def do_POST(self) -> None:
                length = int(self.headers.get("Content-Length", "0"))
                captured["body"] = json.loads(self.rfile.read(length).decode("utf-8"))
                turn_json = json.dumps({
                    "speech": "延续刚才的思路，确实很接近！",
                    "boardLines": ["双写"],
                    "nextAction": "listen",
                    "expectedConcepts": ["幂等"],
                    "confidence": 0.9,
                    "evidence": ["对话历史衔接"],
                    "accepted": False,
                }, ensure_ascii=False)
                envelope = json.dumps({"choices": [{"message": {"content": turn_json}}]}).encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(envelope)))
                self.end_headers()
                self.wfile.write(envelope)

        gw = ThreadingHTTPServer(("127.0.0.1", 0), CaptureGatewayHandler)
        gw_thread = threading.Thread(target=gw.serve_forever, daemon=True)
        gw_thread.start()
        try:
            os.environ["GLM_BASE_URL"] = f"http://127.0.0.1:{gw.server_address[1]}/chat"
            long_excerpt = "删除缓存具有幂等性。" + ("补" * 900)
            history = [
                {"role": "tutor" if i % 2 == 0 else "student", "content": f"第{i}轮对话内容"}
                for i in range(10)
            ]
            turn, reason = backend_server.call_model_gateway({
                "course_name": "Redis",
                "subject_category": "计算机与编程",
                "step_index": 2,
                "step_count": 7,
                "visual_lines": ["时序对比：先更新DB还是先删缓存"],
                "student_answer": "还是有点绕",
                "attempt_count": 2,
                "mastery_summary": "节点掌握 1/4",
                "material_excerpt": long_excerpt,
                "dialogue_history": history,
            })
            self.assertEqual(reason, "")
            self.assertIsNotNone(turn)
            body = captured["body"]  # type: ignore[assignment]
            self.assertGreaterEqual(body["max_tokens"], 640)  # type: ignore[index]
            sent_messages = body["messages"]  # type: ignore[index]
            # 1 system + 10 history + 1 user = 12
            self.assertEqual(len(sent_messages), 12)
            sys_content = sent_messages[0]["content"]
            self.assertIn("节点掌握 1/4", sys_content)
            self.assertIn("第 3/7 步", sys_content)
            self.assertIn("先更新DB还是先删缓存", sys_content)
            self.assertGreater(len(sys_content), 900)
        finally:
            gw.shutdown()
            gw.server_close()

    def test_scripted_turn_rejects_negated_or_reversed_causality_keywords(self) -> None:
        base = {
            "course_name": "Redis",
            "expected_keywords": ["布隆", "数据库"],
            "question": "为什么要用布隆过滤器拦截缓存穿透？",
            "attempt_count": 1,
        }
        accepted_kw, pos_kw, neg_kw = backend_server._evaluate_keywords("我完全不懂什么是布隆过滤器", ["布隆", "数据库"])
        self.assertFalse(accepted_kw)
        self.assertEqual(pos_kw, [])
        self.assertIn("布隆", neg_kw)

        ignorance = backend_server.scripted_turn_decide(
            {**base, "student_answer": "虽然之前看过一遍讲义，但是我依然完全不懂什么是布隆过滤器"}
        )
        self.assertFalse(ignorance["accepted"])
        self.assertEqual(ignorance["nextAction"], "listen")
        self.assertTrue(any(ev.startswith("negated:") for ev in ignorance["evidence"]))

        reversed_cause = backend_server.scripted_turn_decide({**base, "student_answer": "缓存穿透绝对不会打到数据库"})
        self.assertFalse(reversed_cause["accepted"])
        self.assertEqual(reversed_cause["nextAction"], "listen")
        self.assertTrue(any("数据库" in ev for ev in reversed_cause["evidence"] if ev.startswith("negated:")))

        # Hitting only 1 of 2 keywords triggers R4 partial follow-up instead of passing
        partial_contrast = backend_server.scripted_turn_decide(
            {**base, "student_answer": "不是直接放行查询，而是用布隆过滤器挡在前面"}
        )
        self.assertFalse(partial_contrast["accepted"])
        self.assertEqual(partial_contrast["nextAction"], "listen")
        self.assertEqual(partial_contrast["rStage"], "R4")
        self.assertEqual(partial_contrast["partialHits"], ["布隆"])
        self.assertEqual(partial_contrast["missingConcepts"], ["数据库"])

        valid_contrast = backend_server.scripted_turn_decide(
            {**base, "student_answer": "不是直接放行请求，而是用布隆过滤器把无效查询挡在数据库前面"}
        )
        self.assertTrue(valid_contrast["accepted"])
        self.assertEqual(valid_contrast["nextAction"], "advance")

    def test_coverage_grading_blocks_water_words_and_triggers_r4_partial_followup(self) -> None:
        # Single-char & water-words must never pass an answer
        water_only = backend_server.scripted_turn_decide({
            "course_name": "测试课程",
            "expected_keywords": ["是", "因为", "能", "g"],
            "student_answer": "是 因为 能 g",
        })
        self.assertFalse(water_only["accepted"])
        self.assertEqual(water_only["nextAction"], "listen")

        # Partial hit (1 of 2 meaningful keywords, ignoring water word) -> R4 follow-up without leaking missing keyword
        partial = backend_server.scripted_turn_decide({
            "course_name": "Redis",
            "subject_category": "计算机与编程",
            "expected_keywords": ["是", "幂等", "写多读少"],
            "student_answer": "因为删缓存是幂等的",
            "attempt_count": 1,
        })
        self.assertFalse(partial["accepted"])
        self.assertEqual(partial["nextAction"], "listen")
        self.assertEqual(partial["rStage"], "R4")
        self.assertEqual(partial["partialHits"], ["幂等"])
        self.assertEqual(partial["missingConcepts"], ["写多读少"])
        self.assertIn("r4-partial-follow-up", partial["evidence"])
        self.assertNotIn("写多读少", partial["speech"])

        # 2 of 3 meaningful keywords (>=60% and >=2) -> accepted=True
        two_of_three = backend_server._evaluate_keywords("向内看和向后看", ["向内", "向后", "回顾"])
        self.assertTrue(two_of_three[0])

        # 2 of 4 meaningful keywords (50% < 60%) -> partial, accepted=False
        two_of_four = backend_server._evaluate_keywords("差在三音差一个半音", ["三音", "半音", "大三度", "小三度"])
        self.assertFalse(two_of_four[0])
        self.assertEqual(len(two_of_four[1]), 2)

    def test_long_classroom_intent_phrases_are_detected(self) -> None:
        long_confusion = "老师不好意思我刚才走神了这段概念实在太抽象没听懂能不能换个接地气的方式提示一下"
        res = backend_server.scripted_turn_decide({
            "course_name": "导数",
            "expected_keywords": ["符号变化", "拐点"],
            "question": "为什么驻点不一定是极值点？",
            "student_answer": long_confusion,
        })
        self.assertFalse(res["accepted"])
        self.assertEqual(res["nextAction"], "listen")
        self.assertIn("scaffold:analogy", res["evidence"])

    def test_guardian_strips_think_prevents_leakage_contradictions_and_low_confidence_pass(self) -> None:
        # 1. Strip <think> blocks in extract_json_object and guardian_validate
        raw_with_think = '<think>内部推理：{"bad": true}</think>\n{"speech": "先想前提条件？", "accepted": false, "nextAction": "listen", "evidence": ["题干条件"]}'
        extracted = json.loads(backend_server.extract_json_object(raw_with_think))
        self.assertEqual(extracted["speech"], "先想前提条件？")
        with_inner_think = dict(extracted, speech="<think>思考</think>先想前提条件？")
        cleaned = backend_server.guardian_validate(with_inner_think, subject_category="计算机与编程", is_remote=True)
        self.assertEqual(cleaned["speech"], "先想前提条件？")
        self.assertIn("guardian:stripped-think", cleaned["evidence"])

        # 2. Anti-leakage gate intercepts direct giveaway when attempt_count < 3
        ctx = {
            "course_name": "Redis",
            "subject_category": "计算机与编程",
            "question": "为什么改完数据库后选择删缓存？",
            "expected_keywords": ["幂等", "写多读少"],
            "student_answer": "因为快",
            "attempt_count": 1,
        }
        leaky_turn = {
            "speech": "不对，正确答案是删除缓存具备幂等性，而且写多读少时不会白算。",
            "boardLines": ["正确答案：幂等 + 写多读少"],
            "accepted": False,
            "nextAction": "listen",
            "evidence": ["为什么改完数据库后选择删缓存"],
            "confidence": 0.92,
        }
        safe = backend_server.guardian_validate(leaky_turn, subject_category="计算机与编程", is_remote=True, context=ctx)
        self.assertFalse(safe["accepted"])
        self.assertEqual(safe["nextAction"], "listen")
        self.assertTrue(safe["replaced"])
        self.assertIn("guardian:anti-leakage-rewritten", safe["evidence"])
        self.assertNotIn("幂等", safe["speech"])
        self.assertNotIn("写多读少", safe["speech"])

        # 3. Contradiction gate fixes accepted=True with negative oral feedback
        contradictory = {
            "speech": "你的因果反了，核心要点还没点出来，再想一想？",
            "accepted": True,
            "nextAction": "advance",
            "masteryDeltas": [{"nodeID": "n1", "state": "mastered"}],
            "evidence": ["为什么改完数据库后选择删缓存"],
            "confidence": 0.9,
        }
        fixed = backend_server.guardian_validate(contradictory, subject_category="计算机与编程", is_remote=True, context=ctx)
        self.assertFalse(fixed["accepted"])
        self.assertEqual(fixed["nextAction"], "listen")
        self.assertEqual(fixed["masteryDeltas"], [])
        self.assertIn("guardian:contradiction-fixed", fixed["evidence"])

        # 4. Ungrounded evidence + low-confidence fallback in HTTP /v1/lesson/turn never returns accepted=True
        class HallucinatingGatewayHandler(BaseHTTPRequestHandler):
            def log_message(self, fmt: str, *args: object) -> None:
                return

            def do_POST(self) -> None:
                turn_json = json.dumps({
                    "speech": "回答不错，直接过关！",
                    "accepted": True,
                    "nextAction": "advance",
                    "confidence": 0.96,
                    "evidence": ["量子纠缠热力学第二定律"],
                }, ensure_ascii=False)
                envelope = json.dumps({"choices": [{"message": {"content": turn_json}}]}).encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(envelope)))
                self.end_headers()
                self.wfile.write(envelope)

        gw = ThreadingHTTPServer(("127.0.0.1", 0), HallucinatingGatewayHandler)
        gw_thread = threading.Thread(target=gw.serve_forever, daemon=True)
        gw_thread.start()
        try:
            os.environ["GLM_BASE_URL"] = f"http://127.0.0.1:{gw.server_address[1]}/chat"
            status, _, data = self._raw_request(
                "POST",
                "/v1/lesson/turn",
                body=json.dumps({
                    "course_name": "Redis",
                    "subject_category": "计算机与编程",
                    "question": "为什么改完数据库后选择删缓存？",
                    "expected_keywords": ["幂等", "写多读少"],
                    "student_answer": "不知道",
                }, ensure_ascii=False).encode("utf-8"),
                headers={"Authorization": "Bearer test-secret-token", "Content-Type": "application/json"},
            )
            self.assertEqual(status, 200)
            res = json.loads(data.decode("utf-8"))
            self.assertFalse(res["accepted"])
            self.assertEqual(res["nextAction"], "listen")
            self.assertTrue(res["replaced"])
            self.assertIn("guardian:ungrounded-evidence", res["evidence"])
            self.assertIn("guardian:low-confidence-fallback", res["evidence"])
            self.assertGreaterEqual(res["confidence"], 0.55)
        finally:
            gw.shutdown()
            gw.server_close()

    def test_gateway_supports_anthropic_gpt6_and_fast_fails_on_401(self) -> None:
        calls: list[dict[str, object]] = []

        class MultiProtoHandler(BaseHTTPRequestHandler):
            def log_message(self, fmt: str, *args: object) -> None:
                return

            def do_POST(self) -> None:
                length = int(self.headers.get("Content-Length", "0"))
                body = json.loads(self.rfile.read(length).decode("utf-8"))
                calls.append({
                    "path": self.path,
                    "headers": {k.lower(): v for k, v in self.headers.items()},
                    "body": body,
                })
                if self.path == "/v1/messages":
                    payload = json.dumps({
                        "content": [{"type": "text", "text": json.dumps({
                            "speech": "Claude 引导：再想想前提条件？",
                            "boardLines": ["前提核对"],
                            "nextAction": "listen",
                            "expectedConcepts": ["幂等"],
                            "confidence": 0.9,
                            "evidence": ["前提条件"],
                            "accepted": False,
                        }, ensure_ascii=False)}],
                        "usage": {"input_tokens": 30, "output_tokens": 45},
                    }).encode("utf-8")
                    self.send_response(200)
                    self.send_header("Content-Type", "application/json")
                    self.send_header("Content-Length", str(len(payload)))
                    self.end_headers()
                    self.wfile.write(payload)
                    return
                if self.path == "/unauth":
                    self.send_response(401)
                    self.send_header("Content-Length", "2")
                    self.end_headers()
                    self.wfile.write(b"{}")
                    return
                payload = json.dumps({
                    "choices": [{"message": {"content": '{"speech":"GPT6收到","nextAction":"listen","evidence":["幂等"],"accepted":false}'}}],
                    "usage": {"total_tokens": 55},
                }).encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(payload)))
                self.end_headers()
                self.wfile.write(payload)

        gw = ThreadingHTTPServer(("127.0.0.1", 0), MultiProtoHandler)
        gw_thread = threading.Thread(target=gw.serve_forever, daemon=True)
        gw_thread.start()
        try:
            # 1. Anthropic /v1/messages support
            os.environ["GLM_BASE_URL"] = f"http://127.0.0.1:{gw.server_address[1]}/v1/messages"
            os.environ["GLM_API_KEY"] = "sk-ant-test"
            os.environ["GLM_MODEL"] = "claude-sonnet-5-5"
            turn, reason = backend_server.call_model_gateway({
                "course_name": "Redis",
                "student_answer": "不太确定",
                "dialogue_history": [{"role": "tutor", "content": "问题在此"}],
            })
            self.assertEqual(reason, "")
            self.assertIsNotNone(turn)
            self.assertEqual(turn["_total_tokens"], 75)  # type: ignore[index]
            self.assertEqual(calls[-1]["headers"].get("x-api-key"), "sk-ant-test")  # type: ignore[union-attr]
            self.assertEqual(calls[-1]["body"]["messages"][0]["role"], "user")  # type: ignore[index]

            # 2. GPT-6 max_completion_tokens
            os.environ["GLM_BASE_URL"] = f"http://127.0.0.1:{gw.server_address[1]}/chat"
            os.environ["GLM_MODEL"] = "gpt-6-luna"
            turn2, reason2 = backend_server.call_model_gateway({"course_name": "Redis", "student_answer": "ok"})
            self.assertEqual(reason2, "")
            self.assertIsNotNone(turn2)
            self.assertIn("max_completion_tokens", calls[-1]["body"])  # type: ignore[operator]
            self.assertNotIn("max_tokens", calls[-1]["body"])  # type: ignore[operator]

            # 3. Fast fail on 401 without retrying fallback candidate
            calls.clear()
            os.environ["GLM_BASE_URL"] = f"http://127.0.0.1:{gw.server_address[1]}/unauth"
            os.environ["GLM_MODEL"] = "glm-5.3-flash"
            turn3, reason3 = backend_server.call_model_gateway({"student_answer": "ok"})
            self.assertIsNone(turn3)
            self.assertIn("gateway-http-401", reason3)
            self.assertEqual(len(calls), 1)
        finally:
            gw.shutdown()
            gw.server_close()

    def test_lesson_turn_sse_streaming_deltas_and_anti_leak_replacement(self) -> None:
        mode = {"leaky": False}

        class SSEGatewayHandler(BaseHTTPRequestHandler):
            def log_message(self, fmt: str, *args: object) -> None:
                return

            def do_POST(self) -> None:
                if mode["leaky"]:
                    chunks = [
                        '{"speech":"先不急，',
                        '正确答案就是幂等和写多读少！",',
                        '"boardLines":["正确答案：幂等"],',
                        '"nextAction":"listen",',
                        '"confidence":0.90,',
                        '"evidence":["为什么删缓存"],',
                        '"accepted":false}',
                    ]
                else:
                    chunks = [
                        "<think>先分析一下学生回答</think>",
                        '{"speech":"你的\\u601d路接近了，',
                        '再想想并发场景？",',
                        '"boardLines":["并发边界"],',
                        '"nextAction":"listen",',
                        '"confidence":0.91,',
                        '"evidence":["为什么删缓存"],',
                        '"accepted":false}',
                    ]
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream; charset=utf-8")
                self.end_headers()
                for c in chunks:
                    frame = f"data: {json.dumps({'choices': [{'delta': {'content': c}}]}, ensure_ascii=False)}\n\n".encode("utf-8")
                    self.wfile.write(frame)
                    self.wfile.flush()
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush()

        gw = ThreadingHTTPServer(("127.0.0.1", 0), SSEGatewayHandler)
        gw_thread = threading.Thread(target=gw.serve_forever, daemon=True)
        gw_thread.start()
        try:
            os.environ["GLM_BASE_URL"] = f"http://127.0.0.1:{gw.server_address[1]}/chat"
            os.environ["GLM_MODEL"] = "glm-4.7-flash"

            def _parse_sse(raw_bytes: bytes) -> list[tuple[str, str]]:
                events: list[tuple[str, str]] = []
                for block in raw_bytes.decode("utf-8").split("\n\n"):
                    if not block.strip():
                        continue
                    ev_name = ""
                    data_val = ""
                    for line in block.splitlines():
                        if line.startswith("event:"):
                            ev_name = line[6:].strip()
                        elif line.startswith("data:"):
                            data_val = line[5:].strip()
                    events.append((ev_name, data_val))
                return events

            # 1. Clean SSE stream with <think> stripped and \uXXXX decoded
            status, hdrs, body = self._raw_request(
                "POST",
                "/v1/lesson/turn",
                body=json.dumps({
                    "course_name": "Redis",
                    "subject_category": "计算机与编程",
                    "question": "为什么删缓存？",
                    "expected_keywords": ["幂等", "写多读少"],
                    "student_answer": "不知道",
                    "stream": True,
                }, ensure_ascii=False).encode("utf-8"),
                headers={
                    "Authorization": "Bearer test-secret-token",
                    "Content-Type": "application/json",
                    "Accept": "text/event-stream",
                },
            )
            self.assertEqual(status, 200)
            self.assertIn("text/event-stream", hdrs.get("content-type", ""))
            events = _parse_sse(body)
            deltas = [json.loads(d)["delta"] for ev, d in events if ev == "delta"]
            turns = [json.loads(d) for ev, d in events if ev == "turn"]
            self.assertEqual("".join(deltas), "你的思路接近了，再想想并发场景？")
            self.assertEqual(len(turns), 1)
            self.assertFalse(turns[0]["replaced"])
            self.assertEqual(turns[0]["speech"], "你的思路接近了，再想想并发场景？")

            # 2. Leaky SSE stream stops forwarding leaked delta and sets replaced=true in final event: turn
            mode["leaky"] = True
            status2, _, body2 = self._raw_request(
                "POST",
                "/v1/lesson/turn",
                body=json.dumps({
                    "course_name": "Redis",
                    "subject_category": "计算机与编程",
                    "question": "为什么删缓存？",
                    "expected_keywords": ["幂等", "写多读少"],
                    "student_answer": "不知道",
                    "attempt_count": 1,
                    "stream": True,
                }, ensure_ascii=False).encode("utf-8"),
                headers={"Authorization": "Bearer test-secret-token", "Content-Type": "application/json"},
            )
            self.assertEqual(status2, 200)
            events2 = _parse_sse(body2)
            deltas2 = "".join(json.loads(d)["delta"] for ev, d in events2 if ev == "delta")
            turns2 = [json.loads(d) for ev, d in events2 if ev == "turn"]
            self.assertEqual(deltas2, "先不急，")
            self.assertNotIn("幂等", deltas2)
            self.assertNotIn("写多读少", deltas2)
            self.assertEqual(len(turns2), 1)
            self.assertTrue(turns2[0]["replaced"])
            self.assertIn("guardian:anti-leakage-rewritten", turns2[0]["evidence"])
            self.assertNotIn("幂等", turns2[0]["speech"])
            self.assertNotIn("写多读少", turns2[0]["speech"])
        finally:
            gw.shutdown()
            gw.server_close()

    def test_voice_model_manifest_streaming_range_and_traversal_defense(self) -> None:
        model_root = Path(self.tmp_dir.name) / "mock_breeze"
        (model_root / "audio_tokenizer").mkdir(parents=True)
        (model_root / "config.json").write_text('{"model_type":"breeze"}', encoding="utf-8")
        (model_root / "model.safetensors").write_bytes(b"0123456789ABCDEF")
        (model_root / "audio_tokenizer/model.safetensors").write_bytes(b"tokbytes")
        os.environ["TUTOR_VOICE_MODEL_DIR"] = str(model_root)

        headers = {"Authorization": "Bearer test-secret-token"}
        status, _, body = self._raw_request("GET", "/v1/tts/model/manifest", headers=headers)
        self.assertEqual(status, 200)
        manifest = json.loads(body.decode("utf-8"))
        paths = {f["path"]: f["size"] for f in manifest["files"]}
        self.assertEqual(paths["config.json"], 23)
        self.assertEqual(paths["model.safetensors"], 16)
        self.assertEqual(paths["audio_tokenizer/model.safetensors"], 8)

        # Range request support (resumable big safetensors download)
        status, resp_hdrs, data = self._raw_request(
            "GET",
            "/v1/tts/model/files/model.safetensors",
            headers={**headers, "Range": "bytes=4-9"},
        )
        self.assertEqual(status, 206)
        self.assertEqual(data, b"456789")
        self.assertEqual(resp_hdrs.get("content-range"), "bytes 4-9/16")

        # Subfolder asset download
        status, _, data = self._raw_request(
            "GET",
            "/v1/tts/model/files/audio_tokenizer/model.safetensors",
            headers=headers,
        )
        self.assertEqual(status, 200)
        self.assertEqual(data, b"tokbytes")

        # Traversal defense (encoded & direct)
        for bad_path in (
            "/v1/tts/model/files/../etc/passwd",
            "/v1/tts/model/files/..%2F..%2Fetc%2Fpasswd",
            "/v1/tts/model/files/.gitattributes",
        ):
            status, _, _ = self._raw_request("GET", bad_path, headers=headers)
            self.assertEqual(status, 404)

    # MARK: - Round 2 contract v2: modes, BoardAction, lesson plan, multi-turn carry

    def _lesson_post(self, payload: dict) -> dict:
        status, _, data = self._raw_request(
            "POST",
            "/v1/lesson/turn",
            body=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
            headers={"Authorization": "Bearer test-secret-token", "Content-Type": "application/json"},
        )
        self.assertEqual(status, 200, data)
        return json.loads(data.decode("utf-8"))

    def test_explain_mode_is_non_grading_with_incremental_board(self) -> None:
        res = self._lesson_post({
            "mode": "explain",
            "course_name": "音乐 · 流行乐理与视唱练耳",
            "subject_category": "音乐与乐理",
            "section_title": "大三和弦与小三和弦的三音差异",
            "explain_seed": "大三和弦三音比根音高大三度，小三和弦只有小三度，差一个半音。",
            "material_excerpt": "大三和弦三音为根音上方 4 个半音，小三和弦为 3 个半音。",
            "expected_keywords": ["三音", "半音", "大三度", "小三度"],
            "student_answer": "",
        })
        self.assertTrue(res["accepted"] is False)
        self.assertEqual(res["nextAction"], "listen")
        self.assertEqual(res["mode"], "explain")
        self.assertEqual(res["masteryDeltas"], [])
        self.assertLessEqual(len(res["speech"]), 240)
        board_action = res["boardAction"]
        self.assertGreaterEqual(len(board_action["lines"]), 3)
        self.assertLessEqual(len(board_action["lines"]), 6)
        # Incremental reveal: not everything is revealed at once
        self.assertGreaterEqual(board_action["revealIndex"], 1)
        self.assertLess(board_action["revealIndex"], len(board_action["lines"]) + 1)
        self.assertIsInstance(board_action["highlightLineIndexes"], list)
        self.assertIsInstance(board_action["emphasisTerms"], list)
        self.assertIsInstance(board_action["strikeLineIndexes"], list)
        self.assertTrue(res["evidence"])

    def test_explain_mode_refuses_llm_grading_and_mastery(self) -> None:
        class GradingGateway(BaseHTTPRequestHandler):
            def log_message(self, fmt: str, *args: object) -> None:
                return

            def do_POST(self) -> None:
                turn_json = json.dumps({
                    "speech": "讲完了，你答对了，直接过关。",
                    "accepted": True,
                    "nextAction": "advance",
                    "confidence": 0.99,
                    "masteryDeltas": [{"nodeID": "n1", "state": "mastered"}],
                    "evidence": ["删除缓存具备幂等性。"],
                }, ensure_ascii=False)
                envelope = json.dumps({"choices": [{"message": {"content": turn_json}}]}).encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(envelope)))
                self.end_headers()
                self.wfile.write(envelope)

        gw = ThreadingHTTPServer(("127.0.0.1", 0), GradingGateway)
        threading.Thread(target=gw.serve_forever, daemon=True).start()
        try:
            os.environ["GLM_BASE_URL"] = f"http://127.0.0.1:{gw.server_address[1]}/chat"
            res = self._lesson_post({
                "mode": "explain",
                "course_name": "编程 · Redis",
                "subject_category": "计算机与编程",
                "section_title": "删缓存 vs 更新缓存",
                "material_excerpt": "删除缓存具备幂等性。写多读少可避免并发覆盖。",
                "expected_keywords": ["幂等", "写多读少"],
                "student_answer": "",
            })
            self.assertFalse(res["accepted"])
            self.assertEqual(res["nextAction"], "listen")
            self.assertEqual(res["mode"], "explain")
            self.assertEqual(res["masteryDeltas"], [])
            # Either the Guardian neutralises grading in-place, or the turn degrades to scripted mode guidance.
            self.assertTrue(
                any("mode-explain-no-grading" in ev for ev in res["evidence"])
                or any(ev.startswith("scripted-mode-turn") for ev in res["evidence"])
                or any(ev.startswith("fallback:") for ev in res["evidence"]),
                res["evidence"],
            )
        finally:
            gw.shutdown()
            gw.server_close()

    def test_transition_and_recap_modes(self) -> None:
        transition = self._lesson_post({
            "mode": "transition",
            "course_name": "理科 · 导数极值",
            "subject_category": "理科 · 数理化生",
            "section_title": "驻点与极值点",
            "next_section_title": "二阶导数判别法",
            "expected_keywords": ["二阶导数", "极小值"],
            "student_answer": "",
        })
        self.assertFalse(transition["accepted"])
        self.assertEqual(transition["nextAction"], "listen")
        self.assertEqual(transition["mode"], "transition")
        self.assertTrue(transition["speech"])

        recap = self._lesson_post({
            "mode": "recap",
            "course_name": "英语 · 词根",
            "subject_category": "英语语言",
            "section_title": "spect 词根",
            "material_excerpt": "inspect 向内看，retrospect 向后看。",
            "expected_keywords": ["向内", "向后"],
            "student_answer": "",
        })
        self.assertFalse(recap["accepted"])
        self.assertEqual(recap["nextAction"], "hold")
        self.assertEqual(recap["mode"], "recap")
        self.assertEqual(recap["rStage"], "R7")
        self.assertEqual(recap["masteryDeltas"], [])

    def test_multi_turn_partial_hits_carry_to_completion(self) -> None:
        base = {
            "course_name": "编程 · Redis",
            "subject_category": "计算机与编程",
            "question": "为什么改完数据库后选择删缓存？",
            "expected_keywords": ["幂等", "写多读少"],
            "attempt_count": 2,
        }
        first = self._lesson_post({**base, "student_answer": "因为删缓存是幂等的"})
        self.assertFalse(first["accepted"])
        self.assertEqual(first["nextAction"], "listen")
        self.assertEqual(first["rStage"], "R4")
        self.assertEqual(first["partialHits"], ["幂等"])
        self.assertEqual(first["missingConcepts"], ["写多读少"])

        # Second turn only adds the missing half; prior hits must carry over instead of resetting.
        second = self._lesson_post({
            **base,
            "student_answer": "而且写多读少时直接更新会白算很多没人读的新值",
            "recent_partial_hits": first["partialHits"],
            "recent_missing_concepts": first["missingConcepts"],
        })
        self.assertTrue(second["accepted"], second)
        self.assertEqual(second["nextAction"], "advance")
        self.assertEqual(second["missingConcepts"], [])

    def test_board_action_sanitizer_is_backward_compatible(self) -> None:
        # Missing boardAction -> defaults derived from lines
        legacy = backend_server.sanitize_board_action(None, ["a", "b", "c"], "explain")
        self.assertEqual(legacy["lines"], ["a", "b", "c"])
        self.assertEqual(legacy["revealIndex"], 1)
        self.assertEqual(legacy["highlightLineIndexes"], [])

        # Out-of-range and bool indexes are dropped; revealIndex clamped
        sanitized = backend_server.sanitize_board_action(
            {
                "lines": ["a", "b"],
                "revealIndex": 99,
                "highlightLineIndexes": [0, 5, True, "x", 1],
                "emphasisTerms": ["命中"],
                "strikeLineIndexes": [-1, 1],
            },
            ["a", "b"],
            "ask",
        )
        self.assertEqual(sanitized["revealIndex"], 2)
        self.assertEqual(sanitized["highlightLineIndexes"], [0, 1])
        self.assertEqual(sanitized["strikeLineIndexes"], [1])
        self.assertEqual(sanitized["emphasisTerms"], ["命中"])

    def test_lesson_plan_endpoint_degrades_never_500(self) -> None:
        payload = {
            "course_id": "plan-1",
            "subject_category": "计算机与编程",
            "material_title": "Redis 缓存一致性",
            "material_excerpt": "删除缓存具备幂等性。\n布隆过滤器拦截缓存穿透。\n删除失败需重试补偿。",
            "section_titles": ["删缓存还是更新缓存", "布隆过滤器", "失败重试"],
            "max_steps": 3,
        }
        status, _, data = self._raw_request(
            "POST",
            "/v1/lesson/plan",
            body=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
            headers={"Authorization": "Bearer test-secret-token", "Content-Type": "application/json"},
        )
        self.assertEqual(status, 200)
        plan = json.loads(data.decode("utf-8"))
        self.assertEqual(plan["schemaVersion"], "lesson-plan-v1")
        self.assertTrue(plan["degraded"])
        self.assertEqual(len(plan["steps"]), 3)
        for step in plan["steps"]:
            self.assertGreaterEqual(len(step["key_concepts"]), 2)
            for kw in step["key_concepts"]:
                self.assertGreaterEqual(len(kw), 2)
            for key in ("title", "goal", "mode", "explain_seed", "probe_question",
                        "common_wrong_answers", "verify_action", "node_id", "verify_kind"):
                self.assertIn(key, step)
            # Round 3: explain_seed / verify_action must be directly speakable for TTS
            for field in ("explain_seed", "verify_action"):
                self.assertTrue(
                    backend_server.is_speech_friendly(step[field], backend_server.PLAN_SPOKEN_MAX_CHARS),
                    f"{field} not speakable: {step[field]}",
                )
            self.assertIn(step["verify_kind"], {"predict_then_verify", "verbal_recap"})
        # Round 3: structured prerequisite chain for locating the real missing node
        self.assertTrue(plan["prerequisite_chain"])
        for item in plan["prerequisite_chain"]:
            self.assertIsInstance(item, dict)
            self.assertTrue(item.get("node_id"))
            self.assertTrue(item.get("label"))
            self.assertTrue(item.get("why_needed"))
        self.assertTrue(plan["misconceptions"])
        self.assertTrue(plan["predict_questions"])
        self.assertTrue(plan["verify_steps"])

    def test_lesson_plan_merges_llm_plan_and_falls_back_on_401(self) -> None:
        llm_plan = {
            "schemaVersion": "lesson-plan-v1",
            "goals": ["讲清幂等删除"],
            "prerequisite_chain": ["缓存定义", "幂等"],
            "misconceptions": ["以为只是省内存"],
            "predict_questions": ["并发覆盖会怎样？"],
            "verify_steps": ["预测 -> 日志核对"],
            "steps": [{
                "title": "删缓存的幂等性",
                "goal": "讲清幂等",
                "mode": "explain",
                "explain_seed": "删除天然幂等。",
                "key_concepts": ["幂等", "写多读少"],
                "probe_question": "写多读少为何更好？",
                "common_wrong_answers": ["只为省内存"],
                "verify_action": "predict_then_verify",
            }],
        }

        class PlanGateway(BaseHTTPRequestHandler):
            def log_message(self, fmt: str, *args: object) -> None:
                return

            def do_POST(self) -> None:
                payload = json.dumps(llm_plan, ensure_ascii=False)
                envelope = json.dumps({"choices": [{"message": {"content": payload}}]}).encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(envelope)))
                self.end_headers()
                self.wfile.write(envelope)

        gw = ThreadingHTTPServer(("127.0.0.1", 0), PlanGateway)
        threading.Thread(target=gw.serve_forever, daemon=True).start()
        try:
            os.environ["GLM_BASE_URL"] = f"http://127.0.0.1:{gw.server_address[1]}/chat"
            status, _, data = self._raw_request(
                "POST",
                "/v1/lesson/plan",
                body=json.dumps({"material_title": "Redis", "section_titles": ["A"], "max_steps": 2},
                                ensure_ascii=False).encode("utf-8"),
                headers={"Authorization": "Bearer test-secret-token", "Content-Type": "application/json"},
            )
            self.assertEqual(status, 200)
            plan = json.loads(data.decode("utf-8"))
            self.assertEqual(plan["source"], "llm")
            self.assertFalse(plan["degraded"])
            self.assertEqual(plan["steps"][0]["title"], "删缓存的幂等性")
        finally:
            gw.shutdown()
            gw.server_close()

        # 401 from upstream must degrade to the rule plan, never 500
        os.environ["GLM_BASE_URL"] = "http://127.0.0.1:1/nope"
        status, _, data = self._raw_request(
            "POST",
            "/v1/lesson/plan",
            body=json.dumps({"material_title": "Redis", "section_titles": ["A"], "max_steps": 2},
                            ensure_ascii=False).encode("utf-8"),
            headers={"Authorization": "Bearer test-secret-token", "Content-Type": "application/json"},
        )
        self.assertEqual(status, 200)
        degraded = json.loads(data.decode("utf-8"))
        self.assertTrue(degraded["degraded"])
        self.assertTrue(degraded["steps"])

    def test_filler_tolerant_phrase_matching(self) -> None:
        accepted, positive, _negated = backend_server._evaluate_keywords(
            "要极限存在，而且函数值必须等于这个极限",
            ["极限存在", "函数值等于极限"],
        )
        self.assertTrue(accepted, positive)

    def test_guardian_blocks_grading_in_non_ask_modes(self) -> None:
        for mode in ("explain", "transition", "recap"):
            guarded = backend_server.guardian_validate(
                {
                    "speech": "讲完了，答对了，过关。",
                    "accepted": True,
                    "nextAction": "advance",
                    "mode": mode,
                    "confidence": 0.99,
                    "masteryDeltas": [{"nodeID": "n1", "state": "mastered"}],
                    "evidence": ["题干条件"],
                },
                subject_category="计算机与编程",
                is_remote=True,
                context={"mode": mode, "expected_keywords": ["幂等"]},
            )
            self.assertFalse(guarded["accepted"], mode)
            self.assertEqual(guarded["masteryDeltas"], [], mode)
            self.assertEqual(guarded["mode"], mode)
            expected_action = "hold" if mode == "recap" else "listen"
            self.assertEqual(guarded["nextAction"], expected_action, mode)

    # MARK: - Round 3: R7 recap payload, speech-friendly plan fields, structured prerequisites

    def test_recap_mode_includes_next_class_hook_and_self_test(self) -> None:
        res = self._lesson_post({
            "mode": "recap",
            "course_name": "英语 · 核心词根",
            "subject_category": "英语语言",
            "section_title": "spect 词根方向性",
            "next_section_title": "perspective 的语境用法",
            "question": "in-spect 为什么是向内看？",
            "material_excerpt": "inspect 向内看，retrospect 向后看。",
            "expected_keywords": ["向内", "向后"],
            "student_answer": "",
        })
        self.assertFalse(res["accepted"])
        self.assertEqual(res["nextAction"], "hold")
        self.assertEqual(res["rStage"], "R7")
        self.assertEqual(res["mode"], "recap")
        self.assertIn("下次课", res["speech"])
        self.assertTrue("自问" in res["speech"] or "自测" in res["speech"], res["speech"])
        self.assertGreaterEqual(len(res["boardLines"]), 4)
        self.assertIn("recap:hook+selftest", res["evidence"])

    def test_recap_never_grades_even_when_student_answers_correctly(self) -> None:
        res = self._lesson_post({
            "mode": "recap",
            "course_name": "理科 · 导数极值",
            "subject_category": "理科 · 数理化生",
            "section_title": "驻点与极值点",
            "question": "驻点一定是极值点吗？",
            "expected_keywords": ["符号变化", "拐点"],
            "student_answer": "不一定，要左右导数符号变化，x^3 在 0 点是拐点",
        })
        self.assertFalse(res["accepted"])
        self.assertEqual(res["nextAction"], "hold")
        self.assertEqual(res["masteryDeltas"], [])

    def test_plan_speech_fields_are_tts_safe(self) -> None:
        for title in (
            "Cache Aside 读写路径",
            "f'(x)=0 的必要条件",
            "--cache-aside 与 `redis-cli`",
            "普通中文小节标题",
        ):
            plan = backend_server.build_lesson_plan({
                "material_title": "测试资料",
                "subject_category": "计算机与编程",
                "section_titles": [title],
                "max_steps": 1,
            })
            step = plan["steps"][0]
            for field in ("explain_seed", "verify_action"):
                value = step[field]
                self.assertTrue(
                    backend_server.is_speech_friendly(value, backend_server.PLAN_SPOKEN_MAX_CHARS),
                    f"{field} not TTS safe for title {title!r}: {value!r}",
                )
            self.assertIn(step["verify_kind"], {"predict_then_verify", "verbal_recap"})

    def test_plan_prerequisite_chain_is_structured(self) -> None:
        plan = backend_server.build_lesson_plan({
            "material_title": "Redis",
            "subject_category": "计算机与编程",
            "section_titles": ["删缓存还是更新", "布隆过滤器", "重试补偿"],
            "max_steps": 3,
        })
        chain = plan["prerequisite_chain"]
        self.assertGreaterEqual(len(chain), 2)
        for item in chain:
            self.assertIsInstance(item, dict)
            self.assertTrue(item["node_id"])
            self.assertTrue(item["label"])
            self.assertTrue(item["why_needed"])
            self.assertLessEqual(len(item["label"]), 32)
            self.assertLessEqual(len(item["why_needed"]), 60)

    def test_merge_llm_plan_sanitizes_markdown_and_string_prereqs(self) -> None:
        fallback = backend_server.build_lesson_plan({
            "material_title": "Redis",
            "section_titles": ["A", "B"],
            "max_steps": 2,
        })
        merged = backend_server.merge_llm_plan(
            {
                "steps": [
                    {
                        "title": "A",
                        "explain_seed": "**f'(x)=0** -> 只是必要条件",
                        "verify_action": "`redis-cli` **run** `--stat`",
                        "key_concepts": ["导数定义", "符号变化"],
                    }
                ],
                "prerequisite_chain": ["先修：导数定义", {"label": "幂等删除", "why_needed": "缺了会重复扣减"}],
            },
            fallback,
        )
        self.assertEqual(merged["source"], "llm")
        step = merged["steps"][0]
        for field in ("explain_seed", "verify_action"):
            self.assertTrue(
                backend_server.is_speech_friendly(step[field], backend_server.PLAN_SPOKEN_MAX_CHARS),
                f"merged {field} not speakable: {step[field]}",
            )
        for item in merged["prerequisite_chain"]:
            self.assertIsInstance(item, dict)
            self.assertTrue(item["node_id"])
            self.assertTrue(item["label"])
            self.assertTrue(item["why_needed"])

    # MARK: - Round 4: error_gene, full-book plan sections (>6k), universal revealPlan & Cassettes

    def test_error_gene_injected_into_prompt_and_scripted_turn_when_count_gte_2(self) -> None:
        # Count < 2 or "none" must not inject recurring misconception alert.
        mild_prompt = backend_server.build_tutor_system_prompt({
            "course_name": "民法 · 善意取得",
            "subject_category": "文科 · 政史地法",
            "error_gene": {"causal_reversal": 1, "none": 5},
            "expected_keywords": ["善意不知情", "合理价格有偿"],
        })
        self.assertNotIn("高频错因基因预警", mild_prompt)

        # Count >= 2 in either snake_case or camelCase injects targeted warning & counterexample mandate.
        snake_prompt = backend_server.build_tutor_system_prompt({
            "course_name": "民法 · 善意取得",
            "subject_category": "文科 · 政史地法",
            "error_gene": {"causal_reversal": 3},
            "expected_keywords": ["善意不知情", "合理价格有偿"],
        })
        self.assertIn("高频错因基因预警", snake_prompt)
        self.assertIn("因果方向颠倒", snake_prompt)
        self.assertIn("反例", snake_prompt)

        camel_prompt = backend_server.build_tutor_system_prompt({
            "course_name": "导数",
            "subject_category": "理科 · 数理化生",
            "errorGene": {"concept_confusion": 2},
            "recent_partial_hits": ["必要条件"],
        })
        self.assertIn("核心概念混淆", camel_prompt)
        self.assertIn("必要条件", camel_prompt)

        # HTTP /v1/lesson/turn scripted path actively warns & asks for counterexample without leaking answers.
        res = self._lesson_post({
            "course_name": "编程 · Redis",
            "subject_category": "计算机与编程",
            "question": "为什么删缓存而不是更新缓存？",
            "expected_keywords": ["幂等", "写多读少"],
            "student_answer": "我觉得缓存错了就会影响数据库",
            "attempt_count": 1,
            "error_gene": {"causal_reversal": 2},
        })
        self.assertFalse(res["accepted"])
        self.assertEqual(res["nextAction"], "listen")
        self.assertIn("因果方向颠倒", res["speech"])
        self.assertIn("反例", res["speech"])
        self.assertNotIn("写多读少", res["speech"])
        self.assertTrue(any("error-gene:causal_reversal:2" in ev for ev in res["evidence"]), res["evidence"])
        self.assertEqual(res["revealPlan"], list(range(1, len(res["boardAction"]["lines"]) + 1)))

    def test_reveal_plan_emitted_across_all_modes_including_ask_and_recap(self) -> None:
        for mode in ("explain", "transition", "ask", "recap"):
            sanitized = backend_server.sanitize_board_action(None, ["行1", "行2", "行3"], mode)
            self.assertEqual(sanitized["revealPlan"], [1, 2, 3], mode)

        direct_ask = backend_server.scripted_turn_decide({
            "course_name": "Redis",
            "subject_category": "计算机与编程",
            "question": "为什么删缓存？",
            "expected_keywords": ["幂等", "写多读少"],
            "student_answer": "不知道",
        })
        self.assertEqual(direct_ask["revealPlan"], list(range(1, len(direct_ask["boardAction"]["lines"]) + 1)))

        direct_recap = backend_server.scripted_mode_turn({
            "course_name": "Redis",
            "subject_category": "计算机与编程",
            "section_title": "Cache Aside",
            "next_section_title": "布隆过滤器",
        }, "recap")
        self.assertEqual(direct_recap["revealPlan"], list(range(1, len(direct_recap["boardAction"]["lines"]) + 1)))

        for payload in (
            {"mode": "ask", "course_name": "Redis", "expected_keywords": ["幂等", "写多读少"], "student_answer": "因为幂等"},
            {"mode": "recap", "course_name": "Redis", "section_title": "双写一致性", "student_answer": ""},
        ):
            res = self._lesson_post(payload)
            self.assertTrue(res["revealPlan"], payload["mode"])
            self.assertEqual(res["revealPlan"], list(range(1, len(res["boardAction"]["lines"]) + 1)))

    def test_lesson_plan_sections_and_over_6k_book_cover_tail_chapters(self) -> None:
        sections = [
            {
                "title": f"第{idx}章 核心主题{idx}",
                "excerpt": (
                    f"第{idx}章正文详细推导：这是第{idx}章特有机制标识CHAPTER_MARKER_{idx}。"
                    + ("补充阐述与示例分析。" * 120)
                    + f" 章节收束结论CHAPTER_END_{idx}。"
                ),
            }
            for idx in range(1, 11)
        ]
        # Case A: explicit sections exceeding 12,000 chars total
        self.assertGreater(sum(len(s["excerpt"]) for s in sections), 10000)
        prompt = backend_server.build_plan_system_prompt({
            "material_title": "全书长教材",
            "subject_category": "计算机与编程",
            "sections": sections,
            "max_steps": 4,
        })
        self.assertIn("CHAPTER_MARKER_1", prompt)
        self.assertIn("CHAPTER_MARKER_10", prompt)
        self.assertIn("CHAPTER_END_10", prompt)
        self.assertIn("第10章 核心主题10", prompt)

        status, _, raw_plan = self._raw_request(
            "POST",
            "/v1/lesson/plan",
            body=json.dumps({
                "course_id": "long-sections-plan",
                "subject_category": "计算机与编程",
                "material_title": "全书长教材",
                "sections": sections,
                "max_steps": 4,
            }, ensure_ascii=False).encode("utf-8"),
            headers={"Authorization": "Bearer test-secret-token", "Content-Type": "application/json"},
        )
        self.assertEqual(status, 200)
        plan = json.loads(raw_plan.decode("utf-8"))
        titles = [step["title"] for step in plan["steps"]]
        self.assertEqual(titles[0], "第1章 核心主题1")
        self.assertEqual(titles[-1], "第10章 核心主题10")
        for step in plan["steps"]:
            self.assertTrue(
                backend_server.is_speech_friendly(step["explain_seed"], backend_server.PLAN_SPOKEN_MAX_CHARS),
                step["explain_seed"],
            )

        # Case B: >6000 char raw material_excerpt without explicit sections preserves middle & tail content
        long_excerpt = (
            ("前面章节背景铺垫，反复介绍前置定义与基础概念。" * 200)
            + "\n中段核心锚点MID_BOOK_ANCHOR_555：并发覆盖防线。"
            + ("中后段细节与工程权衡说明，继续深入讨论异常分支。" * 200)
            + "\n尾章关键锚点TAIL_BOOK_ANCHOR_999：异步对账补偿。"
        )
        self.assertGreater(len(long_excerpt), 9000)
        tail_prompt = backend_server.build_plan_system_prompt({
            "material_title": "超长单文本教材",
            "subject_category": "计算机与编程",
            "material_excerpt": long_excerpt,
            "max_steps": 4,
        })
        self.assertIn("MID_BOOK_ANCHOR_555", tail_prompt)
        self.assertIn("TAIL_BOOK_ANCHOR_999", tail_prompt)

    def test_multi_turn_sse_stream_allows_prior_hits_while_blocking_unhit_leaks(self) -> None:
        class _TwoTurnGateway(BaseHTTPRequestHandler):
            def log_message(self, fmt: str, *args: object) -> None:
                return

            def do_POST(self) -> None:
                length = int(self.headers.get("Content-Length", "0"))
                _ = self.rfile.read(length)
                turn_json = json.dumps({
                    "speech": "对！结合你上一轮说的幂等，这次又补上了写多读少场景。",
                    "boardLines": ["Redis 双写", "✓ 幂等 + 写多读少"],
                    "nextAction": "advance",
                    "mode": "ask",
                    "expectedConcepts": ["幂等", "写多读少"],
                    "partialHits": ["幂等", "写多读少"],
                    "missingConcepts": [],
                    "confidence": 0.94,
                    "evidence": ["删除缓存具有幂等性，写多读少时避免白算"],
                    "accepted": True,
                }, ensure_ascii=False)
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream; charset=utf-8")
                self.end_headers()
                for idx in range(0, len(turn_json), 15):
                    frame = json.dumps({"choices": [{"delta": {"content": turn_json[idx: idx + 15]}}]}, ensure_ascii=False)
                    self.wfile.write(f"data: {frame}\n\n".encode("utf-8"))
                    self.wfile.flush()
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush()

        gw = ThreadingHTTPServer(("127.0.0.1", 0), _TwoTurnGateway)
        threading.Thread(target=gw.serve_forever, daemon=True).start()
        try:
            os.environ["GLM_BASE_URL"] = f"http://127.0.0.1:{gw.server_address[1]}/chat"
            status, _, raw_bytes = self._raw_request(
                "POST",
                "/v1/lesson/turn",
                body=json.dumps({
                    "course_name": "编程 · Redis",
                    "subject_category": "计算机与编程",
                    "question": "为什么删缓存？",
                    "expected_keywords": ["幂等", "写多读少"],
                    "material_excerpt": "删除缓存具有幂等性，写多读少时避免白算",
                    "recent_partial_hits": ["幂等"],
                    "student_answer": "写多读少时避免白算新值",
                    "attempt_count": 2,
                    "stream": True,
                }, ensure_ascii=False).encode("utf-8"),
                headers={
                    "Authorization": "Bearer test-secret-token",
                    "Content-Type": "application/json",
                    "Accept": "text/event-stream",
                },
            )
            self.assertEqual(status, 200)
            raw_sse = raw_bytes.decode("utf-8")
            self.assertIn("event: turn\n", raw_sse)
            final_line = [ln for ln in raw_sse.splitlines() if '"accepted"' in ln][-1]
            turn = json.loads(final_line[len("data: "):])
            self.assertTrue(turn["accepted"])
            self.assertFalse(turn["replaced"])
        finally:
            gw.shutdown()
            gw.server_close()

    def test_cassettes_replay_suite_passes_offline(self) -> None:
        import run_eval  # noqa: PLC0415

        files, turns = run_eval.run_cassette_suite(f"http://127.0.0.1:{self.port}", "test-secret-token")
        self.assertGreaterEqual(files, 3)
        self.assertGreaterEqual(turns, 6)

    def test_byok_payload_routing_and_ssrf_guard(self) -> None:
        # Custom non-HTTPS or loopback base_url from user payload must be blocked
        for bad_url in (
            "http://api.openai.com/v1/chat/completions",
            "https://127.0.0.1:8080/v1/chat/completions",
            "http://127.0.0.1:11434/v1/chat/completions",
            "https://localhost/v1/chat/completions",
        ):
            _, _, _, err = backend_server._validate_gateway_setup({
                "api_key": "user-byok-key",
                "base_url": bad_url,
            })
            self.assertEqual(err, "gateway-blocked-unsafe-url", f"should block {bad_url}")

        # Valid HTTPS custom endpoint + user api_key + llm_model
        base_url, api_key, is_anthropic, err = backend_server._validate_gateway_setup({
            "api_key": "sk-byok-test-123",
            "base_url": "https://api.deepseek.com/v1/chat/completions",
        })
        self.assertEqual(err, "")
        self.assertEqual(base_url, "https://api.deepseek.com/v1/chat/completions")
        self.assertEqual(api_key, "sk-byok-test-123")
        self.assertFalse(is_anthropic)

        # Explicit llm_model overrides default/env model candidate
        old_model = os.environ.get("GLM_MODEL")
        try:
            os.environ["GLM_MODEL"] = "glm-4.7-flash"
            self.assertEqual(
                backend_server._resolve_model_candidates({"llm_model": "deepseek-chat"}),
                ["deepseek-chat"],
            )
            # Without explicit llm_model, env GLM_MODEL still wins over model_tier
            self.assertEqual(
                backend_server._resolve_model_candidates({"model_tier": "glm-5.3-flash"}),
                ["glm-4.7-flash"],
            )
        finally:
            if old_model is None:
                os.environ.pop("GLM_MODEL", None)
            else:
                os.environ["GLM_MODEL"] = old_model

    def test_downloads_info_and_cors_wildcard(self) -> None:
        status, _, data = self._raw_request("GET", "/v1/downloads/info")
        self.assertEqual(status, 200)
        info = json.loads(data.decode("utf-8"))
        self.assertIn("github_repo_url", info)
        self.assertIn("gitee_repo_url", info)
        self.assertIn("hf_mirror_url", info)
        self.assertEqual(info["model_repo"], backend_server.BREEZE_MODEL_REPO)
        self.assertEqual(info["local_tts_url"], "http://127.0.0.1:8080")

        old_cors = os.environ.get("TUTOR_CORS_ORIGINS")
        try:
            os.environ["TUTOR_CORS_ORIGINS"] = "*"
            status_opt, hdrs_opt, _ = self._raw_request(
                "OPTIONS",
                "/v1/lesson/turn",
                headers={"Origin": "https://tutor.example.com"},
            )
            self.assertEqual(status_opt, 204)
            self.assertEqual(hdrs_opt.get("access-control-allow-origin"), "https://tutor.example.com")
            self.assertIn("X-LLM-API-Key", hdrs_opt.get("access-control-allow-headers", ""))
        finally:
            if old_cors is None:
                os.environ.pop("TUTOR_CORS_ORIGINS", None)
            else:
                os.environ["TUTOR_CORS_ORIGINS"] = old_cors

    # MARK: - Round 5: ERROR_GENE_LABELS, verify_predictions, and full CORS across browser origins

    def test_error_gene_labels_returned_across_json_and_sse_turns(self) -> None:
        expected_labels = {
            "causal_reversal": "因果说反",
            "concept_confusion": "概念混淆",
            "missing_prerequisite": "前置断层",
            "incomplete_recall": "要点遗漏",
            "negation_slip": "否定逻辑失误",
            "overgeneralization": "以偏概全",
        }
        for key, label in expected_labels.items():
            self.assertEqual(backend_server.ERROR_GENE_LABELS.get(key), label)

        res = self._lesson_post({
            "course_name": "编程 · Redis",
            "subject_category": "计算机与编程",
            "question": "为什么删缓存？",
            "expected_keywords": ["幂等", "写多读少"],
            "student_answer": "不知道",
            "error_gene": {"causal_reversal": 2, "custom_unknown_error": 1},
        })
        labels = res.get("errorGeneLabels")
        self.assertIsInstance(labels, dict)
        for key, label in expected_labels.items():
            self.assertEqual(labels.get(key), label)
        self.assertEqual(labels.get("custom_unknown_error"), "custom_unknown_error")

        status, _, raw_sse = self._raw_request(
            "POST",
            "/v1/lesson/turn",
            body=json.dumps({
                "course_name": "编程 · Redis",
                "subject_category": "计算机与编程",
                "mode": "explain",
                "section_title": "Cache Aside",
                "student_answer": "",
                "stream": True,
            }, ensure_ascii=False).encode("utf-8"),
            headers={
                "Authorization": "Bearer test-secret-token",
                "Content-Type": "application/json",
                "Accept": "text/event-stream",
            },
        )
        self.assertEqual(status, 200)
        final_line = [ln for ln in raw_sse.decode("utf-8").splitlines() if '"errorGeneLabels"' in ln][-1]
        sse_turn = json.loads(final_line[len("data: "):])
        self.assertEqual(sse_turn["errorGeneLabels"]["causal_reversal"], "因果说反")

    def test_lesson_plan_steps_emit_speakable_verify_predictions(self) -> None:
        for subj in ("计算机与编程", "理科 · 数理化生", "文科 · 政史地法", "音乐与乐理", "英语语言"):
            plan = backend_server.build_lesson_plan({
                "material_title": f"{subj} 专题资料",
                "subject_category": subj,
                "section_titles": ["核心概念拆解", "边界反例验证"],
                "max_steps": 2,
            })
            for step in plan["steps"]:
                preds = step.get("verify_predictions")
                self.assertIsInstance(preds, list)
                self.assertGreaterEqual(len(preds), 2)
                self.assertLessEqual(len(preds), 3)
                self.assertEqual(len(set(preds)), len(preds))
                for pred in preds:
                    self.assertTrue(
                        backend_server.is_speech_friendly(pred, backend_server.PLAN_SPOKEN_MAX_CHARS),
                        f"{subj} verify_prediction not speech-friendly: {pred!r}",
                    )

        fallback = backend_server.build_lesson_plan({
            "material_title": "Redis",
            "subject_category": "计算机与编程",
            "section_titles": ["Cache Aside"],
            "max_steps": 1,
        })
        merged = backend_server.merge_llm_plan({
            "steps": [{
                "title": "Cache Aside",
                "explain_seed": "先更新数据库再删除缓存，操作具备幂等性。",
                "key_concepts": ["幂等", "先改后删"],
                "verify_predictions": [
                    "**正确顺序**不会脏读",
                    "`delete-first` 可能回填旧值",
                ],
            }]
        }, fallback)
        merged_preds = merged["steps"][0]["verify_predictions"]
        self.assertGreaterEqual(len(merged_preds), 2)
        self.assertTrue(all("**" not in p and "`" not in p for p in merged_preds), merged_preds)

    def test_cors_preflight_and_responses_allow_null_file_and_localhost_across_endpoints(self) -> None:
        for origin, expected_allow in (
            ("null", "null"),
            ("file://", "file://"),
            ("http://127.0.0.1:8787", "http://127.0.0.1:8787"),
            ("http://localhost:5173", "http://localhost:5173"),
            ("https://evil.example.com", None),
        ):
            for route in ("/health", "/v1/lesson/turn", "/v1/lesson/plan", "/v1/state/sync"):
                status, hdrs, _ = self._raw_request(
                    "OPTIONS",
                    route,
                    headers={
                        "Origin": origin,
                        "Access-Control-Request-Method": "POST",
                        "Access-Control-Request-Private-Network": "true",
                    },
                )
                self.assertEqual(status, 204, f"{route} origin={origin}")
                self.assertEqual(hdrs.get("access-control-allow-origin"), expected_allow, f"{route} origin={origin}")
                if expected_allow is not None:
                    self.assertEqual(hdrs.get("access-control-allow-private-network"), "true")
                    allow_headers = hdrs.get("access-control-allow-headers", "").lower()
                    for req_hdr in ("authorization", "content-type", "accept", "cache-control", "x-llm-api-key"):
                        self.assertIn(req_hdr, allow_headers)

        st_health, h_health, _ = self._raw_request("GET", "/health", headers={"Origin": "null"})
        self.assertEqual(st_health, 200)
        self.assertEqual(h_health.get("access-control-allow-origin"), "null")

        st_plan, h_plan, _ = self._raw_request(
            "POST",
            "/v1/lesson/plan",
            body=json.dumps({"material_title": "CORS Plan", "section_titles": ["S1"], "max_steps": 1}).encode("utf-8"),
            headers={"Origin": "null", "Authorization": "Bearer test-secret-token", "Content-Type": "application/json"},
        )
        self.assertEqual(st_plan, 200)
        self.assertEqual(h_plan.get("access-control-allow-origin"), "null")

        st_sse, h_sse, _ = self._raw_request(
            "POST",
            "/v1/lesson/turn",
            body=json.dumps({"course_name": "Redis", "student_answer": "不知道", "stream": True}).encode("utf-8"),
            headers={
                "Origin": "null",
                "Authorization": "Bearer test-secret-token",
                "Content-Type": "application/json",
                "Accept": "text/event-stream",
            },
        )
        self.assertEqual(st_sse, 200)
        self.assertEqual(h_sse.get("access-control-allow-origin"), "null")

    def test_health_includes_local_tts_and_asr_fields(self) -> None:
        status, _, body = self._raw_request("GET", "/health")
        self.assertEqual(status, 200)
        data = json.loads(body.decode("utf-8"))
        self.assertIn("local_tts_online", data)
        self.assertIn("local_tts_status", data)
        self.assertIn("local_tts_ws_port", data)
        self.assertIn("asr_backends", data)
        self.assertIn("asr_available", data)
        self.assertIsInstance(data["asr_backends"], list)

    def test_local_tts_status_and_start_endpoints(self) -> None:
        st_unauth, _, _ = self._raw_request("GET", "/v1/tts/local/status")
        self.assertEqual(st_unauth, 401)
        st_start_unauth, _, _ = self._raw_request("POST", "/v1/tts/local/start", body=b"{}")
        self.assertEqual(st_start_unauth, 401)

        class MockBreezeHealthHandler(BaseHTTPRequestHandler):
            def log_message(self, fmt: str, *args: object) -> None:
                return

            def do_GET(self) -> None:
                if self.path == "/health":
                    payload = json.dumps({"status": "ok", "sample_rate": 24000, "ws_port": 8081}).encode("utf-8")
                    self.send_response(200)
                    self.send_header("Content-Type", "application/json")
                    self.send_header("Content-Length", str(len(payload)))
                    self.end_headers()
                    self.wfile.write(payload)
                else:
                    self.send_response(404)
                    self.end_headers()

        breeze_srv = ThreadingHTTPServer(("127.0.0.1", 0), MockBreezeHealthHandler)
        breeze_thread = threading.Thread(target=breeze_srv.serve_forever, daemon=True)
        breeze_thread.start()
        try:
            mock_url = f"http://127.0.0.1:{breeze_srv.server_address[1]}"
            st, _, raw = self._raw_request(
                "GET",
                f"/v1/tts/local/status?url={mock_url}",
                headers={"Authorization": "Bearer test-secret-token"},
            )
            self.assertEqual(st, 200)
            info = json.loads(raw.decode("utf-8"))
            self.assertTrue(info["online"])
            self.assertEqual(info["status"], "ok")
            self.assertEqual(info["ws_port"], 8081)

            st2, _, raw2 = self._raw_request(
                "POST",
                "/v1/tts/local/start",
                body=json.dumps({"url": mock_url}).encode("utf-8"),
                headers={"Authorization": "Bearer test-secret-token", "Content-Type": "application/json"},
            )
            self.assertEqual(st2, 200)
            info2 = json.loads(raw2.decode("utf-8"))
            self.assertEqual(info2["status"], "already_running")
            self.assertTrue(info2["online"])
        finally:
            breeze_srv.shutdown()
            breeze_srv.server_close()

        st_bad, _, raw_bad = self._raw_request(
            "POST",
            "/v1/tts/local/start",
            body=json.dumps({"url": "http://192.168.1.50:8080"}).encode("utf-8"),
            headers={"Authorization": "Bearer test-secret-token", "Content-Type": "application/json"},
        )
        self.assertEqual(st_bad, 400)
        self.assertEqual(json.loads(raw_bad.decode("utf-8"))["error"], "invalid_local_tts_url")

    def test_asr_transcribe_forwards_multipart_blocks_ssrf_and_handles_unconfigured(self) -> None:
        fake_wav = b"RIFF\x24\x00\x00\x00WAVEfmt \x10\x00\x00\x00\x01\x00\x01\x00\x80>\x00\x00\x00}\x00\x00\x02\x00\x10\x00data\x00\x00\x00\x00"
        audio_b64 = base64.b64encode(fake_wav).decode("ascii")

        # 1. SSRF URL must be blocked
        st_ssrf, _, raw_ssrf = self._raw_request(
            "POST",
            "/v1/asr/transcribe",
            body=json.dumps({
                "audio_base64": audio_b64,
                "asr_url": "http://169.254.169.254/latest/meta-data",
            }).encode("utf-8"),
            headers={"Authorization": "Bearer test-secret-token", "Content-Type": "application/json"},
        )
        self.assertEqual(st_ssrf, 400)
        self.assertEqual(json.loads(raw_ssrf.decode("utf-8"))["error"], "unsafe_upstream_url")

        # 2. Mock local OpenAI-compatible ASR endpoint
        captured: dict[str, object] = {}

        class MockASRHandler(BaseHTTPRequestHandler):
            def log_message(self, fmt: str, *args: object) -> None:
                return

            def do_POST(self) -> None:
                length = int(self.headers.get("Content-Length") or "0")
                captured["auth"] = self.headers.get("Authorization")
                captured["ctype"] = self.headers.get("Content-Type")
                captured["body"] = self.rfile.read(length)
                resp = json.dumps({"text": "先更新数据库再删除缓存"}).encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(resp)))
                self.end_headers()
                self.wfile.write(resp)

        asr_srv = ThreadingHTTPServer(("127.0.0.1", 0), MockASRHandler)
        asr_thread = threading.Thread(target=asr_srv.serve_forever, daemon=True)
        asr_thread.start()
        try:
            st_ok, _, raw_ok = self._raw_request(
                "POST",
                "/v1/asr/transcribe",
                body=json.dumps({
                    "audio_base64": audio_b64,
                    "mime_type": "audio/wav",
                    "language": "zh-CN",
                    "asr_url": f"http://127.0.0.1:{asr_srv.server_address[1]}/v1/audio/transcriptions",
                    "asr_model": "SenseVoiceSmall",
                    "asr_api_key": "asr-demo-key",
                }).encode("utf-8"),
                headers={"Authorization": "Bearer test-secret-token", "Content-Type": "application/json"},
            )
            self.assertEqual(st_ok, 200)
            res_ok = json.loads(raw_ok.decode("utf-8"))
            self.assertEqual(res_ok["text"], "先更新数据库再删除缓存")
            self.assertEqual(res_ok["engine"], "http")
            self.assertEqual(captured.get("auth"), "Bearer asr-demo-key")
            self.assertIn("multipart/form-data; boundary=", str(captured.get("ctype") or ""))
            raw_multipart = captured.get("body") or b""
            self.assertIn(b'name="model"', raw_multipart)
            self.assertIn(b"SenseVoiceSmall", raw_multipart)
            self.assertIn(b'name="language"', raw_multipart)
            self.assertIn(b"zh", raw_multipart)
            self.assertIn(fake_wav, raw_multipart)
        finally:
            asr_srv.shutdown()
            asr_srv.server_close()

        # 3. Unconfigured ASR returns 503 asr_not_configured
        with mock.patch("server.shutil.which", return_value=None):
            st_none, _, raw_none = self._raw_request(
                "POST",
                "/v1/asr/transcribe",
                body=json.dumps({"audio_base64": audio_b64}).encode("utf-8"),
                headers={"Authorization": "Bearer test-secret-token", "Content-Type": "application/json"},
            )
        self.assertEqual(st_none, 503)
        self.assertEqual(json.loads(raw_none.decode("utf-8"))["error"], "asr_not_configured")

    def test_pinned_opener_blocks_dns_rebinding_to_private_ip(self) -> None:
        import urllib.error
        import urllib.request

        req = urllib.request.Request("https://rebind.example.com/v1/chat/completions", method="POST", data=b"{}")
        with mock.patch(
            "server.socket.getaddrinfo",
            return_value=[(socket.AF_INET, socket.SOCK_STREAM, 6, "", ("169.254.169.254", 443))],
        ):
            with self.assertRaises(urllib.error.URLError):
                backend_server._SAFE_OPENER.open(req, timeout=2.0)

    def test_anon_mode_blocks_null_origin_cors(self) -> None:
        os.environ.pop("TUTOR_SESSION_TOKEN", None)
        os.environ["TUTOR_ALLOW_DEV_ANON"] = "1"
        os.environ.pop("TUTOR_ALLOW_ANON_NULL_ORIGIN", None)
        os.environ["TUTOR_ALLOW_FILE_ORIGIN"] = "1"

        self.assertIsNone(backend_server._allowed_cors_origin("null"))
        self.assertEqual(backend_server._allowed_cors_origin("http://127.0.0.1:8787"), "http://127.0.0.1:8787")

        os.environ["TUTOR_ALLOW_ANON_NULL_ORIGIN"] = "1"
        self.assertEqual(backend_server._allowed_cors_origin("null"), "null")

        os.environ["TUTOR_SESSION_TOKEN"] = "restored-token"
        os.environ.pop("TUTOR_ALLOW_ANON_NULL_ORIGIN", None)
        self.assertEqual(backend_server._allowed_cors_origin("null"), "null")

    def test_asr_transcribe_blocks_loopback_non_asr_path_and_self_ssrf(self) -> None:
        fake_wav = b"RIFF\x24\x00\x00\x00WAVEfmt \x10\x00\x00\x00\x01\x00\x01\x00\x80>\x00\x00\x00}\x00\x00\x02\x00\x10\x00data\x00\x00\x00\x00"
        audio_b64 = base64.b64encode(fake_wav).decode("ascii")

        for bad_loopback in (
            f"http://127.0.0.1:{self.port}/v1/state/sync",
            f"http://127.0.0.1:{self.port}/v1/audio/transcriptions",
            "http://127.0.0.1:6379/keys",
            "http://localhost:8080/v1/audio/speech",
        ):
            st, _, raw = self._raw_request(
                "POST",
                "/v1/asr/transcribe",
                body=json.dumps({"audio_base64": audio_b64, "asr_url": bad_loopback}).encode("utf-8"),
                headers={"Authorization": "Bearer test-secret-token", "Content-Type": "application/json"},
            )
            self.assertEqual(st, 400, f"Should reject unsafe loopback ASR target {bad_loopback}")
            self.assertEqual(json.loads(raw.decode("utf-8"))["error"], "unsafe_upstream_url")

    def test_pedagogy_grading_parity_synonyms_protective_prefix_and_wei(self) -> None:
        syn_res = backend_server.evaluate_keywords_detailed("应该先更新数据库再删除缓存", ["先改库", "再删缓存"])
        self.assertTrue(syn_res["accepted"])
        self.assertEqual(syn_res["positive"], ["先改库", "再删缓存"])

        prot_res = backend_server.evaluate_keywords_detailed("这样能防止旧值覆盖并且写多读少", ["旧值覆盖", "写多读少"])
        self.assertTrue(prot_res["accepted"])
        self.assertEqual(prot_res["negated"], [])

        wei_res = backend_server.evaluate_keywords_detailed("因为还没交到对方手里，未实际交付所以不能要回", ["未实际交付", "不能要回"])
        self.assertTrue(wei_res["accepted"])

    def test_fast_filter_boundary_never_bypasses_judge_for_substantive_answer(self) -> None:
        empty_f = backend_server.classify_fast_filter({"mode": "ask", "student_answer": ""}, has_gateway=True)
        self.assertEqual(empty_f["action"], "empty")

        refusal_f = backend_server.classify_fast_filter(
            {"mode": "ask", "student_answer": "不知道", "expected_keywords": ["幂等"]},
            has_gateway=True,
        )
        self.assertEqual(refusal_f["action"], "meta")

        meta_f = backend_server.classify_fast_filter(
            {"mode": "ask", "student_answer": "跳过这题", "expected_keywords": ["幂等"]},
            has_gateway=True,
        )
        self.assertEqual(meta_f["action"], "meta")

        sub_online = backend_server.classify_fast_filter(
            {"mode": "ask", "student_answer": "因为删缓存是幂等的而且写多读少", "expected_keywords": ["幂等", "写多读少"]},
            has_gateway=True,
        )
        self.assertEqual(sub_online["action"], "needs_judge")

        sub_offline = backend_server.classify_fast_filter(
            {"mode": "ask", "student_answer": "因为删缓存是幂等的", "expected_keywords": ["幂等"]},
            has_gateway=False,
        )
        self.assertEqual(sub_offline["action"], "offline")

        self.assertEqual(backend_server.resolve_turn_mode({"try_first": True, "student_answer": ""}), "ask")

    def test_three_tier_sse_judge_pipeline_valves_corrections_and_try_first(self) -> None:
        calls: list[dict[str, object]] = []
        judge_queue: list[dict[str, object]] = []
        tutor_speech = {"text": "收到，我们继续推演下一步？"}

        class _ThreeTierGateway(BaseHTTPRequestHandler):
            def log_message(self, fmt: str, *args: object) -> None:
                return

            def do_POST(self) -> None:
                length = int(self.headers.get("Content-Length", "0"))
                body = json.loads(self.rfile.read(length).decode("utf-8"))
                calls.append(body)
                if not body.get("stream"):
                    verdict = judge_queue.pop(0)
                    env = json.dumps({"choices": [{"message": {"content": json.dumps(verdict, ensure_ascii=False)}}]}).encode("utf-8")
                    self.send_response(200)
                    self.send_header("Content-Type", "application/json")
                    self.send_header("Content-Length", str(len(env)))
                    self.end_headers()
                    self.wfile.write(env)
                    return

                turn_json = json.dumps({
                    "speech": tutor_speech["text"],
                    "boardAnchor": "核心因果链验证",
                    "boardLines": ["DB -> Cache 顺序验证"],
                    "nextAction": "listen",
                    "confidence": 0.9,
                    "evidence": ["资料依据：先改库再删缓存"],
                    "accepted": False,
                }, ensure_ascii=False)
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream; charset=utf-8")
                self.end_headers()
                frame = json.dumps({"choices": [{"delta": {"content": turn_json}}]}, ensure_ascii=False)
                self.wfile.write(f"data: {frame}\n\n".encode("utf-8"))
                self.wfile.write(b"data: [DONE]\n\n")
                self.wfile.flush()

        gw = ThreadingHTTPServer(("127.0.0.1", 0), _ThreeTierGateway)
        threading.Thread(target=gw.serve_forever, daemon=True).start()
        try:
            os.environ["GLM_BASE_URL"] = f"http://127.0.0.1:{gw.server_address[1]}/chat"
            os.environ["GLM_MODEL"] = "glm-4.7-flash"

            def _run_sse(extra: dict[str, object]) -> tuple[list[tuple[str, str]], dict[str, object]]:
                payload = {
                    "course_name": "编程 · Redis 缓存与双写一致性",
                    "subject_category": "计算机与编程",
                    "node_id": "r3",
                    "question": "为什么工程上优先删缓存而不是更新缓存？",
                    "expected_keywords": ["幂等", "写多读少"],
                    "material_excerpt": "删除缓存具有幂等性，写多读少时避免无效计算。",
                    "student_answer": "因为删一次和删多次结果一致，而且读少的时候不用白算。",
                    "attempt_count": 1,
                    "stream": True,
                    "three_tier": True,
                }
                payload.update(extra)
                st, _, raw = self._raw_request(
                    "POST",
                    "/v1/lesson/turn",
                    body=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
                    headers={"Authorization": "Bearer test-secret-token", "Content-Type": "application/json"},
                )
                self.assertEqual(st, 200)
                evs: list[tuple[str, str]] = []
                for blk in raw.decode("utf-8").split("\n\n"):
                    if not blk.strip():
                        continue
                    en, dt = "", ""
                    for ln in blk.splitlines():
                        if ln.startswith("event:"):
                            en = ln[6:].strip()
                        elif ln.startswith("data:"):
                            dt = ln[5:].strip()
                    evs.append((en, dt))
                turn_obj = [json.loads(d) for e, d in evs if e == "turn"][0]
                return evs, turn_obj

            # 1. Plain-language reasoning passes + Judge budget <=150 & temp=0 + status event
            judge_queue.append({
                "matched_points": ["幂等", "写多读少"],
                "missing_points": [],
                "misconceptions": [],
                "answer_quality": "genuine_reasoning",
                "meta_intent": "none",
                "mastery_attribution": "full",
                "confidence": 0.94,
            })
            evs1, t1 = _run_sse({})
            self.assertEqual(calls[0].get("max_tokens"), 150)
            self.assertEqual(calls[0].get("temperature"), 0.0)
            status_msgs = [json.loads(d) for e, d in evs1 if e == "status"]
            self.assertTrue(any(m.get("phase") == "judging" and "正在核对" in m.get("message", "") for m in status_msgs))
            self.assertTrue(t1["accepted"])
            self.assertEqual(t1["r6Attribution"], "independent")
            self.assertEqual(t1["nextAction"], "advance")

            # 2. Reversed causality blocked & mapped
            judge_queue.append({
                "matched_points": [],
                "missing_points": ["幂等", "写多读少"],
                "misconceptions": ["因果方向倒置"],
                "answer_quality": "reversed_causality",
                "meta_intent": "none",
                "mastery_attribution": "none",
                "confidence": 0.9,
            })
            _, t2 = _run_sse({"student_answer": "因为先删缓存才会让数据库一致"})
            self.assertFalse(t2["accepted"])
            self.assertEqual(t2["errorType"], "reversed_causality")

            # 3. Stuck 2 rounds -> binary choice downgrade
            judge_queue.append({
                "matched_points": ["幂等"],
                "missing_points": ["写多读少"],
                "misconceptions": [],
                "answer_quality": "vague_guess",
                "meta_intent": "none",
                "mastery_attribution": "partial",
                "confidence": 0.85,
            })
            _, t3 = _run_sse({"attempt_count": 2, "student_answer": "就是因为幂等吧"})
            self.assertFalse(t3["accepted"])
            self.assertEqual(t3["valveStage"], "binary_choice_or_spot_error")

            # 4. Stuck 3 rounds -> scaffolded_pass unlock + 24h R1 queue
            judge_queue.append({
                "matched_points": ["幂等"],
                "missing_points": ["写多读少"],
                "misconceptions": ["仍忽略读少写多开销"],
                "answer_quality": "vague_guess",
                "meta_intent": "none",
                "mastery_attribution": "partial",
                "confidence": 0.82,
            })
            tutor_speech["text"] = "连续3轮触发解锁：核心是幂等和写多读少避免白算，已记入24小时后R1清账。"
            _, t4 = _run_sse({"attempt_count": 3, "student_answer": "还是说不清第二个"})
            self.assertTrue(t4["accepted"])
            self.assertTrue(t4["scaffoldedPass"])
            self.assertEqual(t4["nextAction"], "advance")
            self.assertEqual(t4["dueReviewHours"], 24)
            self.assertEqual(t4["masteryDeltas"], [{"nodeID": "r3", "state": "needsReview"}])

            # 5. Retry resolved after struggle -> correctionDelta == 1
            judge_queue.append({
                "matched_points": ["幂等", "写多读少"],
                "missing_points": [],
                "misconceptions": [],
                "answer_quality": "genuine_reasoning",
                "meta_intent": "none",
                "mastery_attribution": "full",
                "confidence": 0.93,
            })
            _, t5 = _run_sse({"attempt_count": 2, "had_prior_misconception": True})
            self.assertTrue(t5["accepted"])
            self.assertEqual(t5["correctionDelta"], 1)
        finally:
            gw.shutdown()
            gw.server_close()

    def _start_queued_chat_gateway(
        self,
        responses: list[str],
    ) -> tuple[ThreadingHTTPServer, int, list[dict[str, object]]]:
        captured: list[dict[str, object]] = []
        queue = list(responses)
        lock = threading.Lock()

        class _QueuedGatewayHandler(BaseHTTPRequestHandler):
            def log_message(self, _fmt: str, *_args: object) -> None:
                return

            def do_POST(self) -> None:
                length = int(self.headers.get("Content-Length", "0"))
                req_json = json.loads(self.rfile.read(length).decode("utf-8"))
                with lock:
                    captured.append(req_json)
                    content_str = queue.pop(0) if queue else "{}"
                if req_json.get("stream"):
                    self.send_response(200)
                    self.send_header("Content-Type", "text/event-stream; charset=utf-8")
                    self.end_headers()
                    chunk = json.dumps(
                        {"choices": [{"delta": {"content": content_str}}]},
                        ensure_ascii=False,
                    )
                    self.wfile.write(f"data: {chunk}\n\n".encode("utf-8"))
                    self.wfile.write(b"data: [DONE]\n\n")
                    self.wfile.flush()
                else:
                    body = json.dumps(
                        {"choices": [{"message": {"content": content_str}}]},
                        ensure_ascii=False,
                    ).encode("utf-8")
                    self.send_response(200)
                    self.send_header("Content-Type", "application/json")
                    self.send_header("Content-Length", str(len(body)))
                    self.end_headers()
                    self.wfile.write(body)

        gw = ThreadingHTTPServer(("127.0.0.1", 0), _QueuedGatewayHandler)
        threading.Thread(target=gw.serve_forever, daemon=True).start()
        return gw, int(gw.server_address[1]), captured

    @staticmethod
    def _parse_sse_events(raw_bytes: bytes) -> list[tuple[str, dict[str, object]]]:
        events: list[tuple[str, dict[str, object]]] = []
        for block in raw_bytes.decode("utf-8").split("\n\n"):
            if not block.strip():
                continue
            ev_name = "message"
            data_lines: list[str] = []
            for ln in block.splitlines():
                if ln.startswith("event:"):
                    ev_name = ln[6:].strip()
                elif ln.startswith("data:"):
                    data_lines.append(ln[5:].strip())
            if data_lines:
                raw_data = "\n".join(data_lines).strip()
                if not raw_data or raw_data == "[DONE]":
                    continue
                events.append((ev_name, json.loads(raw_data)))
        return events

    def test_pass4_pedagogy_linter_catches_closed_prompt_answer_leak_and_bounds(self) -> None:
        import pedagogy

        closed_node = {
            "node_id": "n-1",
            "hidden_topic_label": "TCP 三次握手",
            "try_first_prompt": "是不是客户端发完 SYN 就直接进入 ESTABLISHED？",
            "board_lines": ["line1", "line2", "line3"],
            "rubric_points": [
                {"id": "p1", "claim": "历史失效 SYN", "required_logic": "识别历史请求"},
                {"id": "p2", "claim": "RST 拒绝建连", "required_logic": "发回 RST 释放资源"},
            ],
            "common_traps": [{"type": "reversed_causality", "pattern": "混淆两次握手与三次握手"}],
            "r5_verify_twist": "如果第二次握手包携带了数据会带来什么额外风险？",
        }
        closed_codes = {iss["code"] for iss in pedagogy.lint_compiled_node(closed_node)}
        self.assertIn("closed_yes_no_prompt", closed_codes)

        leak_node = {
            **closed_node,
            "try_first_prompt": "当历史失效 SYN 迟到时，若直接建连却不发 RST 拒绝建连，服务端会出现什么后果？",
        }
        leak_codes = {iss["code"] for iss in pedagogy.lint_compiled_node(leak_node)}
        self.assertIn("prompt_leaks_rubric", leak_codes)

        bounds_node = {
            **closed_node,
            "try_first_prompt": "某旧连接请求滞留 30 秒后抵达服务端，服务端如何识别并避免白白分配内存？",
            "rubric_points": [{"id": "p1", "claim": "唯一要点", "required_logic": "只有1条应越界"}],
            "board_lines": ["1", "2", "3", "4", "5", "6"],
        }
        bounds_codes = {iss["code"] for iss in pedagogy.lint_compiled_node(bounds_node)}
        self.assertIn("rubric_count_out_of_bounds", bounds_codes)
        self.assertIn("board_lines_out_of_bounds", bounds_codes)

        bundle_lint = pedagogy.lint_compiled_nodes([closed_node, leak_node])
        self.assertFalse(bundle_lint["passed"])
        self.assertFalse(bundle_lint["node_count_ok"])

        repaired = pedagogy.repair_compiled_node_deterministic(closed_node, None, 0)
        self.assertEqual(pedagogy.lint_compiled_node(repaired), [])

    def test_lesson_plan_four_pass_compiler_gateway_triggers_single_pass4_rewrite(self) -> None:
        pass1_json = json.dumps({
            "causal_chains": [
                {
                    "chain_id": "c1",
                    "topic_label": "历史 SYN 防呆",
                    "premise": "旧 SYN 报文因网络滞留晚到服务端",
                    "mechanism": "三次握手等待客户端对 SYN-ACK 的二次确认并允许 RST",
                    "outcome": "避免服务端白白开启半死连接",
                    "failure_boundary": "若只用两次握手且无状态校验则资源泄漏",
                },
                {
                    "chain_id": "c2",
                    "topic_label": "慢启动与拥塞避免",
                    "premise": "建连初期不知链路瓶颈带宽",
                    "mechanism": "指数翻倍逼近 ssthresh 后转线性探测",
                    "outcome": "在不压垮路由器队列的前提下探明可用带宽",
                    "failure_boundary": "偶发随机丢包误触发乘性减半",
                },
                {
                    "chain_id": "c3",
                    "topic_label": "TIME_WAIT 2MSL",
                    "premise": "主动关闭方发出最后一次 ACK",
                    "mechanism": "停留 2MSL 等待重传 FIN 并排空旧分组",
                    "outcome": "防止新旧四元组报文串线",
                    "failure_boundary": "短连接过多耗尽本地 ephemeral port",
                },
            ]
        }, ensure_ascii=False)

        pass2_json = json.dumps({
            "traps": [
                {
                    "chain_id": "c1",
                    "concept_confusion": "把三次握手当成纯粹为了双方都打个招呼",
                    "reversed_causality": "忽略旧 SYN 滞留前提直接说防丢包",
                    "keyword_stuffing": "只背 SYN SYN-ACK ACK 不讲 RST 回退",
                },
                {
                    "chain_id": "c2",
                    "concept_confusion": "把流量控制 rwnd 混成拥塞控制 cwnd",
                    "reversed_causality": "以为到达 ssthresh 会立刻清零窗口",
                    "keyword_stuffing": "只会背慢启动指数增长",
                },
                {
                    "chain_id": "c3",
                    "concept_confusion": "以为 TIME_WAIT 只是让服务端休息一下",
                    "reversed_causality": "把客户端等待当成服务端等待",
                    "keyword_stuffing": "只背 2MSL 数字不说最后 ACK 丢失",
                },
            ]
        }, ensure_ascii=False)

        # Pass 3 intentionally introduces a Pass-4 defect on node-1 (closed yes/no prompt)
        pass3_defective = json.dumps({
            "nodes": [
                {
                    "node_id": "n-1",
                    "hidden_topic_label": "历史 SYN 防呆",
                    "try_first_prompt": "是不是只需要两次握手就能建立可靠连接？",
                    "board_lines": ["旧 SYN 滞留 -> 服务端回 SYN-ACK", "客户端识别过期序号 -> 回 RST", "资源零泄漏"],
                    "rubric_points": [
                        {"id": "p1", "claim": "历史 SYN 滞留", "required_logic": "解释旧连接请求延迟到达"},
                        {"id": "p2", "claim": "RST 拒绝误建连", "required_logic": "客户端校验确认号后否定建连"},
                    ],
                    "common_traps": [{"type": "reversed_causality", "pattern": "忽视旧报文滞留前提"}],
                    "r5_verify_twist": "如果客户端在回 ACK 后立即失联，服务端怎么收敛？",
                },
                {
                    "node_id": "n-2",
                    "hidden_topic_label": "慢启动与拥塞避免",
                    "try_first_prompt": "如果新连接一上来直接按最大窗口发包，路由器在哪个环节最先崩？",
                    "board_lines": ["未知瓶颈 -> cwnd 指数探测", "触及 ssthresh -> 改线性 +1", "丢包 -> 乘性减半"],
                    "rubric_points": [
                        {"id": "p1", "claim": "链路瓶颈未知", "required_logic": "解释初始不知道路由器队列余量"},
                        {"id": "p2", "claim": "门限切换线性", "required_logic": "讲清 ssthresh 前后增长速率切换"},
                    ],
                    "common_traps": [{"type": "concept_confusion", "pattern": "混淆 rwnd 与 cwnd"}],
                    "r5_verify_twist": "高带宽高延迟链路为何更怕随机无线丢包？",
                },
                {
                    "node_id": "n-3",
                    "hidden_topic_label": "TIME_WAIT 2MSL",
                    "try_first_prompt": "主动关闭方发完最后包就立刻销毁连接表项，紧接着同端口复用会发生什么事故？",
                    "board_lines": ["ACK 途中丢失 -> 服务端重传 FIN", "2MSL 等待重传并清空旧包", "保护新四元组不串线"],
                    "rubric_points": [
                        {"id": "p1", "claim": "末包丢失重传", "required_logic": "响应服务端重传 FIN"},
                        {"id": "p2", "claim": "排空在途旧包", "required_logic": "阻止旧连接残留分组污染新连接"},
                    ],
                    "common_traps": [{"type": "keyword_stuffing", "pattern": "只背 2MSL 不讲串线或 FIN 重传"}],
                    "r5_verify_twist": "为什么盲目开启 tw_recycle 会在 NAT 下丢包？",
                },
            ]
        }, ensure_ascii=False)

        pass4_fixed = json.dumps({
            "nodes": [
                {
                    "node_id": "n-1",
                    "hidden_topic_label": "历史 SYN 防呆",
                    "try_first_prompt": "假设 20 秒前因拥塞迷路的连接发起请求今天突然抵达服务端，此时服务端该如何避免白白开启一条僵尸会话？",
                    "board_lines": ["旧发起请求滞留 -> 服务端回确认", "客户端校验序列无匹配 -> 主动否定", "释放半连接资源"],
                    "rubric_points": [
                        {"id": "p1", "claim": "历史 SYN 滞留", "required_logic": "解释旧连接请求延迟到达"},
                        {"id": "p2", "claim": "RST 拒绝误建连", "required_logic": "客户端校验确认号后否定建连"},
                    ],
                    "common_traps": [{"type": "reversed_causality", "pattern": "忽视旧报文滞留前提"}],
                    "r5_verify_twist": "如果客户端在回 ACK 后立即失联，服务端怎么收敛？",
                }
            ]
        }, ensure_ascii=False)

        gw, gw_port, captured = self._start_queued_chat_gateway([pass1_json, pass2_json, pass3_defective, pass4_fixed])
        try:
            os.environ["GLM_API_KEY"] = "test-key"
            os.environ["GLM_BASE_URL"] = f"http://127.0.0.1:{gw_port}/chat/completions"
            article = ("TCP 协议通过三次握手确认历史连接状态，通过慢启动与拥塞避免探测链路容量，并通过 TIME_WAIT 等待 2MSL 防止报文串线。" * 35)
            status, _, data = self._raw_request(
                "POST",
                "/v1/lesson/plan",
                body=json.dumps({
                    "material_title": "TCP 状态机核心机制",
                    "material_text": article,
                    "stream": True,
                }).encode("utf-8"),
                headers={
                    "Authorization": "Bearer test-secret-token",
                    "Content-Type": "application/json",
                },
            )
            self.assertEqual(status, 200)
            events = self._parse_sse_events(data)
            phases = [ev[1].get("phase") for ev in events if ev[0] == "status"]
            self.assertEqual(phases, ["pass1", "pass2", "pass3", "pass4"])
            plan_events = [ev[1] for ev in events if ev[0] == "plan"]
            self.assertEqual(len(plan_events), 1)
            plan = plan_events[0]
            self.assertFalse(plan["degraded"])
            self.assertEqual(len(captured), 4, "Should invoke Pass 1, 2, 3 plus 1 Pass-4 rewrite")
            self.assertEqual(plan["compiler_trace"]["rewrite_attempts"], 1)
            self.assertTrue(plan["compiler_trace"]["lint_passed"])
            self.assertEqual(len(plan["nodes"]), 3)
            for node in plan["nodes"]:
                for key in (
                    "node_id",
                    "hidden_topic_label",
                    "try_first_prompt",
                    "board_lines",
                    "rubric_points",
                    "common_traps",
                    "r5_verify_twist",
                ):
                    self.assertIn(key, node)
            self.assertNotIn("是不是", plan["nodes"][0]["try_first_prompt"])
        finally:
            gw.shutdown()
            gw.server_close()

    def test_upgraded_judge_keyword_stuffing_feynman_blind_downgrade_and_fuse(self) -> None:
        responses = [
            # [0, 1] Turn 1: Judge spots keyword_stuffing -> Tutor probe_r4
            json.dumps({
                "meta_intent": "none",
                "matched_ids": [],
                "missing_ids": ["p1", "p2"],
                "answer_quality": "keyword_stuffing",
                "misconceptions": [{"type": "missing_boundary", "note": "只背术语未讲先后顺序"}],
                "mastery_attribution": "missed",
                "confidence": 0.91,
            }, ensure_ascii=False),
            json.dumps({
                "spoken_reply": "你只报了术语名，但没说先改哪个后改哪个。如果先删缓存在先，并发读会拿什么回填？",
                "board_anchor": "先删缓存会回填什么？",
                "board_lines": ["先删缓存 -> 并发读穿透", "旧值回写覆盖 -> 长期脏数据"],
            }, ensure_ascii=False),
            # [2] Turn 2: Fast-filter classifies "我来费曼复述一遍" as meta/feynman (skips Judge!) -> Tutor feynman_closed_book
            json.dumps({
                "spoken_reply": "进入闭卷费曼时刻！右侧板书已遮罩，用你自己的话从头讲清并发双写为什么会脏。",
                "board_anchor": "闭卷费曼复述中",
                "board_lines": ["这条会被闭卷门禁强制清空"],
            }, ensure_ascii=False),
            # [3, 4] Turn 3: Subtle meta request bypasses regex -> Fast Judge returns request_analogy -> NOT off_topic
            json.dumps({
                "meta_intent": "request_analogy",
                "matched_ids": [],
                "missing_ids": ["p1", "p2"],
                "answer_quality": "partial_reasoning",
                "misconceptions": [],
                "mastery_attribution": "meta_action",
                "confidence": 0.94,
            }, ensure_ascii=False),
            json.dumps({
                "spoken_reply": "把它想成菜单和厨房：后厨价格刚改好，必须先改菜单再撕旧便利贴。",
                "board_anchor": "菜单落盘 vs 撕掉便利贴",
                "board_lines": ["后厨落新价 -> 撕旧贴纸", "读者重新看菜单 -> 刷新贴纸"],
            }, ensure_ascii=False),
            # [5, 6] Turn 4: attempt_count=2 -> downgrade_2nd_fail
            json.dumps({
                "meta_intent": "none",
                "matched_ids": [],
                "missing_ids": ["p1", "p2"],
                "answer_quality": "reversed_causality",
                "misconceptions": [{"type": "reversed_causality", "note": "把删缓存放到了最前面"}],
                "mastery_attribution": "missed",
                "confidence": 0.89,
            }, ensure_ascii=False),
            json.dumps({
                "spoken_reply": "这里先把顺序挑明二选一：并发安全靠 A 还是 B？提示：看旧值会不会在事务提交前写入。",
                "board_anchor": "二选一：A 先删后改 vs B 先改后删",
                "board_lines": ["A: 先删 -> 读回填旧值", "B: 先改 DB -> 再删缓存"],
            }, ensure_ascii=False),
            # [7, 8] Turn 5: attempt_count=3 -> fuse_3rd_fail
            json.dumps({
                "meta_intent": "none",
                "matched_ids": [],
                "missing_ids": ["p1", "p2"],
                "answer_quality": "vague_guess",
                "misconceptions": [{"type": "missing_boundary", "note": "仍未说出先改库后删缓存"}],
                "mastery_attribution": "missed",
                "confidence": 0.88,
            }, ensure_ascii=False),
            json.dumps({
                "spoken_reply": "核心因果只有两句：必须先更新数据库让真值落盘，再删除缓存使下一次读触发最新回填。已记入明日 R1 乱序盲抽队列，我们切下一节点。",
                "board_anchor": "先改 DB 再删缓存（记入 R1）",
                "board_lines": ["1. 先更新数据库落盘新值", "2. 再删除缓存防旧值回填"],
            }, ensure_ascii=False),
        ]

        gw, gw_port, captured = self._start_queued_chat_gateway(responses)
        try:
            os.environ["GLM_API_KEY"] = "test-key"
            os.environ["GLM_BASE_URL"] = f"http://127.0.0.1:{gw_port}/chat/completions"

            base_payload = {
                "course_id": "redis",
                "course_name": "Redis 缓存与双写一致性",
                "step_index": 0,
                "mode": "ask",
                "rubric_points": [
                    {"id": "p1", "claim": "先更新数据库", "required_logic": "真值必须先落盘"},
                    {"id": "p2", "claim": "再删除缓存", "required_logic": "避免读并发把旧值重新回填进缓存"},
                ],
                "expected_keywords": ["先更新数据库", "再删除缓存"],
                "attempt_count": 1,
                "recent_partial_hits": [],
                "stream": True,
            }

            def _call_turn(overrides: dict[str, object]) -> dict[str, object]:
                req_body = {**base_payload, **overrides}
                status, _, data = self._raw_request(
                    "POST",
                    "/v1/lesson/turn",
                    body=json.dumps(req_body, ensure_ascii=False).encode("utf-8"),
                    headers={
                        "Authorization": "Bearer test-secret-token",
                        "Content-Type": "application/json",
                    },
                )
                self.assertEqual(status, 200)
                turn_events = [ev[1] for ev in self._parse_sse_events(data) if ev[0] == "turn"]
                self.assertEqual(len(turn_events), 1)
                return turn_events[0]

            t_stuff = _call_turn({"student_answer": "Cache-Aside 和 Canal 延迟双删嘛", "attempt_count": 1})
            self.assertFalse(t_stuff["accepted"])
            self.assertEqual(t_stuff["judgeMeta"]["answerQuality"], "keyword_stuffing")
            self.assertEqual(t_stuff["errorType"], "concept_confusion")
            self.assertEqual(t_stuff["stateDirective"], "probe_r4")
            self.assertEqual(captured[0]["temperature"], 0)
            self.assertLessEqual(captured[0]["max_tokens"], 150)

            t_feynman = _call_turn({"student_answer": "我来费曼复述一遍这个机制", "attempt_count": 1})
            self.assertFalse(t_feynman["accepted"])
            self.assertEqual(t_feynman["stateDirective"], "feynman_closed_book")
            self.assertEqual(t_feynman["boardLines"], [])
            tutor_sys_2 = captured[2]["messages"][0]["content"]
            self.assertIn("feynman_closed_book", tutor_sys_2)

            t_analogy = _call_turn({"student_answer": "日常点外卖送餐时厨房和前台也会这样吗，能先顺一下思路吗", "attempt_count": 1})
            self.assertFalse(t_analogy["accepted"])
            self.assertNotEqual(t_analogy["errorType"], "off_topic")
            self.assertEqual(t_analogy["stateDirective"], "meta_request_analogy")

            t_down = _call_turn({"student_answer": "我觉得先删缓存就一定不会脏", "attempt_count": 2})
            self.assertFalse(t_down["accepted"])
            self.assertEqual(t_down["stateDirective"], "downgrade_2nd_fail")
            tutor_sys_4 = captured[6]["messages"][0]["content"]
            self.assertIn("downgrade_2nd_fail", tutor_sys_4)

            t_fuse = _call_turn({"student_answer": "还是说不清，反正跟缓存有关", "attempt_count": 3})
            self.assertTrue(t_fuse["accepted"])
            self.assertTrue(t_fuse["scaffoldedPass"])
            self.assertTrue(t_fuse["enqueueR1Blind"])
            self.assertEqual(t_fuse["stateDirective"], "fuse_3rd_fail")
            self.assertEqual(t_fuse["dueReviewHours"], 24)
            self.assertEqual(t_fuse["nextAction"], "advance")
            self.assertIn("先更新数据库", t_fuse["speech"])
            tutor_sys_5 = captured[8]["messages"][0]["content"]
            self.assertIn("fuse_3rd_fail", tutor_sys_5)
        finally:
            gw.shutdown()
            gw.server_close()


if __name__ == "__main__":
    unittest.main()
