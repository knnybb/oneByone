#!/usr/bin/env python3
"""oneByone Reference Agent Backend & ModelGateway.

Zero external dependencies (Python 3 stdlib only).

Endpoints:
  GET    /health           Health check & active ModelGateway config
  POST   /v1/lesson/turn   Guarded Education Agent turn (GLM / OpenAI-compatible + scripted fallback)
  POST   /v1/tts/speech    Commercial TTS proxy (forwards JSON payload to CLOUD_TTS_URL)
  GET    /v1/state/sync    Fetch LearnerState snapshot for user_id
  POST   /v1/state/sync    Save LearnerState snapshot for user_id (optimistic concurrency)
  DELETE /v1/state/sync    Logical delete of LearnerState snapshot (privacy erasure)
"""

from __future__ import annotations

import base64
import binascii
import hmac
import http.client
import ipaddress
import json
import math
import os
import re
import shutil
import socket
import ssl
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
import uuid
from collections import OrderedDict, deque
from collections.abc import Callable
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any
from urllib.parse import parse_qs, unquote, urlparse

_MODULE_DIR = str(Path(__file__).resolve().parent)
if _MODULE_DIR not in sys.path:
    sys.path.insert(0, _MODULE_DIR)

from pedagogy import (  # noqa: E402
    ADVERSARIAL_COMPILER_VERSION,
    ERROR_GENE_LABELS,
    LESSON_PLAN_SCHEMA_VERSION,
    PLAN_SPOKEN_MAX_CHARS,
    STRICT_CATEGORIES,
    StreamingTurnExtractor,
    append_unique_tag as _append_unique_tag,
    apply_judge_verdict,
    as_str_list as _as_str_list,
    assemble_compiled_plan,
    build_chat_messages,
    build_compiler_pass1_messages,
    build_compiler_pass2_messages,
    build_compiler_pass3_messages,
    build_compiler_pass4_repair_messages,
    build_error_gene_labels,
    build_fast_judge_messages,
    build_lesson_plan,
    build_lesson_plan_messages,
    build_low_confidence_degraded_turn,
    build_plan_system_prompt,
    build_tutor_system_prompt,
    classify_fast_filter,
    coerce_bool as _coerce_bool,
    coerce_confidence as _coerce_confidence,
    compile_lesson_plan_offline,
    compiler_pass2_trap_miner_offline,
    compiler_pass3_codegen_offline,
    detect_classroom_intent as _detect_classroom_intent,
    evaluate_keywords as _evaluate_keywords,
    evaluate_keywords_detailed,
    extract_json_object,
    extract_recurring_error_genes,
    guardian_validate,
    is_speech_friendly,
    is_speech_leaking_answer,
    is_valid_judge_payload,
    lint_compiled_nodes,
    merge_llm_plan,
    normalize_rubric_points,
    repair_compiled_node_deterministic,
    resolve_r_stage,
    resolve_turn_mode,
    sanitize_board_action,
    sanitize_compiled_node,
    sanitize_reveal_plan,
    scripted_mode_turn,
    scripted_turn_decide,
)

DEFAULT_STATE_DIR = Path.home() / ".local/share/onebyone/state"
STATE_DIR = Path(os.environ.get("TUTOR_STATE_DIR", str(DEFAULT_STATE_DIR)))
BREEZE_MODEL_REPO = "mlx-community/Breeze-TTS-2-mlx-8bit"
BREEZE_MODEL_REVISION = "c6e4a2ff6ab9afba68b7853de802273ffe23fb49"
BREEZE_WIN_MODEL_REPO = "HoppouAI/Breeze-TTS-2.cpp"
BREEZE_WIN_MODEL_REVISION = "e4fae6493ffb8bbeacc402d1b36f18dfa18fc8d5"
BREEZE_WIN_RUNTIME_RELEASE = "https://github.com/HoppouAI/Breeze-TTS-2.cpp/releases/download/v0.1.7/breeze-tts-2-v0.1.7-windows-x64-vulkan.zip"
MODEL_STREAM_CHUNK_BYTES = 256 * 1024

MAX_BODY_BYTES = 1_048_576
MAX_ASR_BODY_BYTES = 20 * 1024 * 1024
MAX_ASR_AUDIO_BYTES = 15 * 1024 * 1024
MAX_UPSTREAM_JSON_BYTES = 1_048_576
MAX_TTS_BYTES = 16 * 1024 * 1024
MAX_USER_ID_LEN = 64
MAX_TRACKED_KEYS = 4096

_LOCAL_TTS_LOCK = threading.Lock()
_LOCAL_TTS_PROC: subprocess.Popen[bytes] | None = None

DEFAULT_GATEWAY_MODEL = "glm-4.7-flash"
DEFAULT_GATEWAY_TIMEOUT_SEC = 10.5
_SAFE_MODEL_NAME_RE = re.compile(r"^[a-zA-Z0-9._:/-]{1,96}$")
_FAST_FAIL_HTTP_CODES = frozenset({401, 403, 404})
RATE_LIMIT_WINDOW_SEC = 60.0
try:
    RATE_LIMIT_MAX_REQ = max(1, int(os.environ.get("TUTOR_RATE_LIMIT_RPM", "60")))
except ValueError:
    RATE_LIMIT_MAX_REQ = 60


class _NoRedirectHandler(urllib.request.HTTPRedirectHandler):
    """Block HTTP 3xx redirects to prevent upstream SSRF redirect bypasses."""

    def redirect_request(self, req: Any, fp: Any, code: int, msg: str, headers: Any, newurl: str) -> None:
        raise urllib.error.HTTPError(newurl, code, f"Redirects are disabled ({code})", headers, fp)


def _resolve_and_validate_ips(
    host: str,
    port: int | None,
    resolver: Callable[..., list[Any]] | None = None,
) -> list[str]:
    """Resolve and validate target IPs once so TCP connects cannot rebind to private networks."""
    active_resolver = socket.getaddrinfo if resolver is None else resolver
    clean_host = (host or "").strip("[]").rstrip(".").lower()
    if not clean_host:
        raise urllib.error.URLError("blocked unsafe upstream host")
    is_loopback_host = clean_host in {"127.0.0.1", "localhost", "::1"}
    if not is_loopback_host and clean_host.endswith((".local", ".internal", ".localhost", ".arpa")):
        raise urllib.error.URLError("blocked unsafe upstream hostname")

    try:
        literal_ip = ipaddress.ip_address(clean_host)
    except ValueError:
        literal_ip = None

    if literal_ip is not None:
        if not is_loopback_host and not _is_public_ip(literal_ip, allow_tun_fake_ip=False):
            raise urllib.error.URLError("blocked unsafe upstream IP")
        return [str(literal_ip)]

    try:
        infos = active_resolver(clean_host, port, type=socket.SOCK_STREAM)
    except OSError as exc:
        raise urllib.error.URLError(f"upstream DNS resolution failed: {exc}") from exc

    validated_ips: list[str] = []
    for info in infos:
        sockaddr = info[4] if len(info) > 4 else ()
        if not sockaddr:
            continue
        ip_str = str(sockaddr[0]).split("%", 1)[0]
        try:
            resolved_ip = ipaddress.ip_address(ip_str)
        except ValueError as exc:
            raise urllib.error.URLError("blocked invalid upstream IP") from exc
        if not is_loopback_host and not _is_public_ip(resolved_ip, allow_tun_fake_ip=True):
            raise urllib.error.URLError("blocked unsafe upstream IP")
        if ip_str not in validated_ips:
            validated_ips.append(ip_str)

    if not validated_ips:
        raise urllib.error.URLError("blocked unsafe upstream IP")
    return validated_ips


def _connect_pinned_socket(
    host: str,
    port: int,
    timeout: Any,
    source_address: Any,
) -> socket.socket:
    ips = _resolve_and_validate_ips(host, port)
    last_err: OSError | None = None
    for ip in ips:
        try:
            return socket.create_connection((ip, port), timeout, source_address)
        except OSError as exc:
            last_err = exc
    if last_err is not None:
        raise last_err
    raise OSError("failed to connect to validated upstream IP")


class _PinnedHTTPConnection(http.client.HTTPConnection):
    """HTTPConnection pinned to the validated resolved IP to defeat DNS rebinding."""

    def connect(self) -> None:
        self.sock = _connect_pinned_socket(self.host, self.port, self.timeout, self.source_address)
        if self._tunnel_host:
            self._tunnel()


class _PinnedHTTPSConnection(http.client.HTTPSConnection):
    """HTTPSConnection pinned to the validated IP while preserving original SNI and cert verification."""

    def connect(self) -> None:
        self.sock = _connect_pinned_socket(self.host, self.port, self.timeout, self.source_address)
        if self._tunnel_host:
            self._tunnel()
            server_hostname = self._tunnel_host
        else:
            server_hostname = self.host
        self.sock = self._context.wrap_socket(self.sock, server_hostname=server_hostname)


class _PinnedHTTPHandler(urllib.request.HTTPHandler):
    def http_open(self, req: urllib.request.Request) -> http.client.HTTPResponse:
        return self.do_open(_PinnedHTTPConnection, req)


class _PinnedHTTPSHandler(urllib.request.HTTPSHandler):
    def https_open(self, req: urllib.request.Request) -> http.client.HTTPResponse:
        return self.do_open(
            _PinnedHTTPSConnection,
            req,
            context=self._context,
            check_hostname=self._check_hostname,
        )


_SAFE_OPENER = urllib.request.build_opener(_NoRedirectHandler(), _PinnedHTTPHandler(), _PinnedHTTPSHandler())


class SlidingWindowRateLimiter:
    """Thread-safe per-key sliding-window rate limiter with bounded key cardinality."""

    def __init__(self, window_sec: float = RATE_LIMIT_WINDOW_SEC, max_keys: int = MAX_TRACKED_KEYS) -> None:
        self._window_sec = window_sec
        self._max_keys = max_keys
        self._buckets: OrderedDict[str, deque[float]] = OrderedDict()
        self._guard = threading.Lock()

    def allow(self, key: str, limit: int | None = None, now: float | None = None) -> bool:
        max_req = max(1, RATE_LIMIT_MAX_REQ if limit is None else limit)
        ts = time.monotonic() if now is None else now
        cutoff = ts - self._window_sec
        with self._guard:
            bucket = self._buckets.get(key)
            if bucket is None:
                bucket = deque()
                self._buckets[key] = bucket
            else:
                self._buckets.move_to_end(key)

            while bucket and bucket[0] < cutoff:
                bucket.popleft()

            allowed = len(bucket) < max_req
            if allowed:
                bucket.append(ts)

            self._evict_overflow_locked(cutoff)
            return allowed

    def _evict_overflow_locked(self, cutoff: float) -> None:
        if len(self._buckets) <= self._max_keys:
            return
        stale_keys = [k for k, q in self._buckets.items() if not q or q[-1] < cutoff]
        for k in stale_keys:
            del self._buckets[k]
        while len(self._buckets) > self._max_keys:
            self._buckets.popitem(last=False)


class UserLockRegistry:
    """Thread-safe per-user mutex registry with bounded LRU eviction."""

    def __init__(self, max_entries: int = MAX_TRACKED_KEYS) -> None:
        self._max_entries = max_entries
        self._locks: OrderedDict[str, threading.Lock] = OrderedDict()
        self._guard = threading.Lock()

    def get(self, user_id: str) -> threading.Lock:
        with self._guard:
            lock = self._locks.get(user_id)
            if lock is None:
                lock = threading.Lock()
                self._locks[user_id] = lock
            else:
                self._locks.move_to_end(user_id)

            if len(self._locks) > self._max_entries:
                for key in list(self._locks.keys()):
                    if key == user_id:
                        continue
                    candidate = self._locks[key]
                    if candidate.acquire(blocking=False):
                        try:
                            del self._locks[key]
                        finally:
                            candidate.release()
                        if len(self._locks) <= self._max_entries:
                            break
            return lock


_STATE_LOCKS = UserLockRegistry()
_RATE_LIMITER = SlidingWindowRateLimiter()


def _lock_for_user(user_id: str) -> threading.Lock:
    return _STATE_LOCKS.get(user_id)


def _check_rate_limit(key: str) -> bool:
    return _RATE_LIMITER.allow(key)


def sanitize_user_id(raw: Any) -> str:
    """Normalize a user_id into a safe filename stem."""
    cleaned = re.sub(r"[^a-zA-Z0-9_-]+", "_", str(raw or "").strip())[:MAX_USER_ID_LEN]
    if not cleaned or not cleaned.strip("_-"):
        return "default"
    return cleaned


def _ensure_private_dir(path: Path) -> None:
    path.mkdir(parents=True, exist_ok=True)
    try:
        os.chmod(path, 0o700)
    except OSError:
        pass


def _atomic_write_json(path: Path, data: dict[str, Any]) -> None:
    _ensure_private_dir(path.parent)
    tmp = path.with_name(f"{path.name}.{threading.get_ident()}.tmp")
    try:
        tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
        try:
            os.chmod(tmp, 0o600)
        except OSError:
            pass
        os.replace(tmp, path)
    finally:
        if tmp.exists():
            try:
                tmp.unlink()
            except OSError:
                pass


_TUN_FAKE_IP_V4 = ipaddress.ip_network("198.18.0.0/15")
_TUN_FAKE_IP_V6 = ipaddress.ip_network("2001:2::/48")


def _is_public_ip(ip: ipaddress.IPv4Address | ipaddress.IPv6Address, *, allow_tun_fake_ip: bool = False) -> bool:
    if isinstance(ip, ipaddress.IPv6Address) and ip.ipv4_mapped is not None:
        ip = ip.ipv4_mapped
    if allow_tun_fake_ip:
        if isinstance(ip, ipaddress.IPv4Address) and ip in _TUN_FAKE_IP_V4:
            return True
        if isinstance(ip, ipaddress.IPv6Address) and ip in _TUN_FAKE_IP_V6:
            return True
    return not (
        ip.is_private
        or ip.is_link_local
        or ip.is_loopback
        or ip.is_multicast
        or ip.is_reserved
        or ip.is_unspecified
    )


def _is_safe_upstream_url(
    raw_url: str,
    resolver: Callable[..., list[Any]] = socket.getaddrinfo,
) -> bool:
    """Validate upstream URL against SSRF rules (scheme, internal hostnames, private IPs)."""
    try:
        parsed = urlparse(raw_url.strip())
    except ValueError:
        return False
    if parsed.username is not None or parsed.password is not None:
        return False
    host = (parsed.hostname or "").rstrip(".").lower()
    if not host:
        return False
    if host in {"127.0.0.1", "localhost", "::1"}:
        return parsed.scheme in {"http", "https"}
    if parsed.scheme != "https":
        return False
    if host.endswith((".local", ".internal", ".localhost", ".arpa")):
        return False

    try:
        ip = ipaddress.ip_address(host)
        return _is_public_ip(ip)
    except ValueError:
        pass

    try:
        infos = resolver(host, None, type=socket.SOCK_STREAM)
    except socket.gaierror:
        # Allow offline URL policy validation when DNS is unreachable.
        return True
    except OSError:
        return False

    for info in infos:
        sockaddr = info[4] if len(info) > 4 else ()
        if not sockaddr:
            continue
        ip_str = str(sockaddr[0]).split("%", 1)[0]
        try:
            resolved_ip = ipaddress.ip_address(ip_str)
        except ValueError:
            return False
        if not _is_public_ip(resolved_ip, allow_tun_fake_ip=True):
            return False
    return True


_ALLOWED_LOOPBACK_ASR_SUFFIXES = (
    "/transcriptions",
    "/transcribe",
    "/inference",
    "/asr",
    "/speech-to-text",
    "/stt",
)


def _is_safe_asr_url(raw_url: str, *, from_env: bool, server_port: int | None = None) -> bool:
    """Validate ASR upstream URL and restrict caller-supplied loopback URLs to dedicated ASR paths."""
    if not _is_safe_upstream_url(raw_url):
        return False
    if from_env:
        return True
    try:
        parsed = urlparse(raw_url.strip())
    except ValueError:
        return False
    host = (parsed.hostname or "").rstrip(".").lower()
    if host not in {"127.0.0.1", "localhost", "::1"}:
        return True

    if server_port is None:
        try:
            server_port = int(os.environ.get("TUTOR_PORT", "8787"))
        except ValueError:
            server_port = 8787
    target_port = parsed.port or (443 if parsed.scheme == "https" else 80)
    if target_port == server_port:
        return False
    clean_path = parsed.path.rstrip("/").lower()
    return any(clean_path.endswith(suffix) for suffix in _ALLOWED_LOOPBACK_ASR_SUFFIXES)


def _resolve_timeout_sec(raw: str | None, default: float = DEFAULT_GATEWAY_TIMEOUT_SEC) -> float:
    try:
        parsed = float(raw) if raw is not None else default
    except ValueError:
        return default
    if math.isnan(parsed) or math.isinf(parsed):
        return default
    return max(1.0, min(DEFAULT_GATEWAY_TIMEOUT_SEC, parsed))


def _sanitize_model_name(raw: Any) -> str:
    candidate = str(raw or "").strip()
    if candidate and _SAFE_MODEL_NAME_RE.match(candidate):
        return candidate
    return ""


def _resolve_model_candidates(payload: dict[str, Any]) -> list[str]:
    explicit_llm_model = _sanitize_model_name(payload.get("llm_model")) or _sanitize_model_name(payload.get("model"))
    requested_tier = _sanitize_model_name(payload.get("model_tier"))
    env_model = _sanitize_model_name(os.environ.get("GLM_MODEL"))
    primary_model = explicit_llm_model or env_model or requested_tier or DEFAULT_GATEWAY_MODEL
    default_fallback = DEFAULT_GATEWAY_MODEL if primary_model.startswith("glm-5") else ""
    fallback_raw = os.environ.get("GLM_FALLBACK_MODELS", default_fallback)
    candidates = [primary_model]
    for item in fallback_raw.split(","):
        model = _sanitize_model_name(item)
        if model and model not in candidates:
            candidates.append(model)
    return candidates


def _is_anthropic_messages(base_url: str, payload: dict[str, Any]) -> bool:
    explicit = str(payload.get("llm_protocol") or "").strip().lower()
    if explicit == "anthropic_messages":
        return True
    try:
        parsed = urlparse(base_url.strip())
    except ValueError:
        return False
    host = (parsed.hostname or "").lower()
    path = parsed.path.rstrip("/").lower()
    if host == "api.anthropic.com" or host.endswith(".anthropic.com"):
        return True
    return path.endswith("/v1/messages") or path.endswith("/anthropic/v1/messages")


def _uses_max_completion_tokens(model_name: str) -> bool:
    lower = model_name.lower()
    return lower.startswith(("gpt-5", "gpt-6", "o1", "o3", "o4"))


def _is_reasoning_only_model(model_name: str) -> bool:
    return model_name.lower().startswith(("o1", "o3", "o4"))


def _make_anthropic_messages(chat_messages: list[dict[str, str]]) -> list[dict[str, str]]:
    merged: list[dict[str, str]] = []
    for item in chat_messages:
        role = "assistant" if item.get("role") == "assistant" else "user"
        content = str(item.get("content") or "").strip()
        if not content:
            continue
        if merged and merged[-1]["role"] == role:
            merged[-1]["content"] = merged[-1]["content"] + "\n" + content
        else:
            merged.append({"role": role, "content": content})
    while merged and merged[0]["role"] != "user":
        merged.pop(0)
    return merged


def _build_gateway_request(
    *,
    base_url: str,
    api_key: str,
    model: str,
    sys_prompt: str,
    chat_messages: list[dict[str, str]],
    is_anthropic: bool,
    stream: bool,
    max_tokens: int = 720,
    temperature: float = 0.35,
) -> urllib.request.Request:
    headers = {"Content-Type": "application/json"}
    if is_anthropic:
        if api_key:
            headers["x-api-key"] = api_key
        headers["anthropic-version"] = "2023-06-01"
        req_payload: dict[str, Any] = {
            "model": model,
            "max_tokens": max_tokens,
            "temperature": temperature,
            "system": sys_prompt,
            "messages": _make_anthropic_messages(chat_messages),
            "stream": stream,
        }
    else:
        if api_key:
            headers["Authorization"] = f"Bearer {api_key}"
        messages = [{"role": "system", "content": sys_prompt}, *chat_messages]
        req_payload = {
            "model": model,
            "messages": messages,
            "stream": stream,
        }
        if _uses_max_completion_tokens(model):
            req_payload["max_completion_tokens"] = max_tokens
            if not _is_reasoning_only_model(model):
                req_payload["temperature"] = temperature
        else:
            req_payload["temperature"] = temperature
            req_payload["max_tokens"] = max_tokens
        if model.startswith(("glm-4.5", "glm-4.7", "glm-5")):
            req_payload["thinking"] = {"type": "disabled"}

    return urllib.request.Request(
        base_url,
        data=json.dumps(req_payload, ensure_ascii=False).encode("utf-8"),
        headers=headers,
        method="POST",
    )


def _extract_gateway_content_and_tokens(raw: dict[str, Any], is_anthropic: bool) -> tuple[str | None, int, str]:
    usage = raw.get("usage")
    if is_anthropic:
        blocks = raw.get("content")
        if not isinstance(blocks, list) or not blocks:
            return None, 0, "empty-choices"
        text_parts = [
            str(block.get("text"))
            for block in blocks
            if isinstance(block, dict)
            and block.get("type") in (None, "text")
            and isinstance(block.get("text"), str)
        ]
        joined = "".join(text_parts)
        if not joined.strip():
            return None, 0, "missing-content"
        in_tok = int(usage.get("input_tokens") or 0) if isinstance(usage, dict) else 0
        out_tok = int(usage.get("output_tokens") or 0) if isinstance(usage, dict) else 0
        return joined, max(0, in_tok + out_tok), ""

    choices = raw.get("choices")
    if not isinstance(choices, list) or not choices or not isinstance(choices[0], dict):
        return None, 0, "empty-choices"
    message = choices[0].get("message")
    if not isinstance(message, dict) or not isinstance(message.get("content"), str):
        return None, 0, "missing-content"
    total_tokens = usage.get("total_tokens") if isinstance(usage, dict) else 0
    try:
        tokens = max(0, int(total_tokens or 0))
    except (TypeError, ValueError):
        tokens = 0
    return message["content"], tokens, ""


def _extract_upstream_sse_delta(payload_str: str, is_anthropic: bool) -> tuple[str, int]:
    """Return (text_delta, reported_total_tokens_or_0) from a single SSE data payload."""
    if not payload_str or payload_str == "[DONE]":
        return "", 0
    try:
        obj = json.loads(payload_str)
    except json.JSONDecodeError:
        return "", 0
    if not isinstance(obj, dict):
        return "", 0

    tokens = 0
    usage = obj.get("usage")
    if isinstance(usage, dict):
        try:
            tokens = max(
                0,
                int(usage.get("total_tokens") or (int(usage.get("input_tokens") or 0) + int(usage.get("output_tokens") or 0))),
            )
        except (TypeError, ValueError):
            tokens = 0

    if is_anthropic:
        ev_type = str(obj.get("type") or "")
        if ev_type == "content_block_delta":
            delta = obj.get("delta")
            if isinstance(delta, dict) and delta.get("type") in (None, "text_delta"):
                text = delta.get("text")
                if isinstance(text, str) and text:
                    return text, tokens
        elif ev_type == "content_block_start":
            block = obj.get("content_block")
            if isinstance(block, dict) and block.get("type") == "text":
                text = block.get("text")
                if isinstance(text, str) and text:
                    return text, tokens
        return "", tokens

    choices = obj.get("choices")
    if isinstance(choices, list) and choices and isinstance(choices[0], dict):
        delta = choices[0].get("delta")
        if isinstance(delta, dict) and isinstance(delta.get("content"), str) and delta["content"]:
            return delta["content"], tokens
        msg = choices[0].get("message")
        if isinstance(msg, dict) and isinstance(msg.get("content"), str) and msg["content"]:
            return msg["content"], tokens
    return "", tokens


def _validate_gateway_setup(payload: dict[str, Any]) -> tuple[str, str, bool, str]:
    payload_api_key = str(payload.get("api_key") or payload.get("llm_api_key") or "").strip()
    payload_base_url = str(payload.get("base_url") or payload.get("llm_endpoint") or "").strip()
    api_key = payload_api_key or os.environ.get("GLM_API_KEY") or os.environ.get("OPENAI_API_KEY") or ""

    if payload_base_url:
        try:
            parsed_custom = urlparse(payload_base_url)
        except ValueError:
            return "", "", False, "gateway-blocked-unsafe-url"
        custom_host = (parsed_custom.hostname or "").rstrip(".").lower()
        if (
            parsed_custom.scheme.lower() != "https"
            or custom_host in {"127.0.0.1", "localhost", "::1"}
            or not _is_safe_upstream_url(payload_base_url)
        ):
            return "", "", False, "gateway-blocked-unsafe-url"
        base_url = payload_base_url
    else:
        base_url = os.environ.get("GLM_BASE_URL", "https://open.bigmodel.cn/api/paas/v4/chat/completions")
        if not _is_safe_upstream_url(base_url):
            return "", "", False, "gateway-blocked-unsafe-url"

    parsed_url = urlparse(base_url.strip())
    host = (parsed_url.hostname or "").lower()
    if not api_key and host not in {"127.0.0.1", "localhost", "::1"}:
        return "", "", False, "gateway-no-api-key"

    is_anthropic = _is_anthropic_messages(base_url, payload)
    return base_url, api_key, is_anthropic, ""


def _is_grading_mode(payload: dict[str, Any]) -> bool:
    return resolve_turn_mode(payload) == "ask"


def call_fast_judge_gateway(payload: dict[str, Any]) -> tuple[dict[str, Any] | None, str]:
    """Tier-1 Cold Semantic Judge LLM (Prompt B): temperature=0, max_tokens<=150, strict JSON."""
    base_url, api_key, is_anthropic, setup_err = _validate_gateway_setup(payload)
    if setup_err:
        return None, setup_err

    candidates = _resolve_model_candidates(payload)
    judge_budget = min(5.5, _resolve_timeout_sec(os.environ.get("GLM_TIMEOUT_SEC")))
    deadline = time.monotonic() + judge_budget
    sys_prompt, chat_messages = build_fast_judge_messages(payload)

    last_reason = "judge-unavailable"
    for model in candidates:
        remaining = deadline - time.monotonic()
        if remaining < 0.8:
            last_reason = f"judge-timeout-budget:{model}"
            break
        req = _build_gateway_request(
            base_url=base_url,
            api_key=api_key,
            model=model,
            sys_prompt=sys_prompt,
            chat_messages=chat_messages,
            is_anthropic=is_anthropic,
            stream=False,
            max_tokens=150,
            temperature=0.0,
        )
        try:
            with _SAFE_OPENER.open(req, timeout=remaining) as resp:
                raw_bytes = resp.read(MAX_UPSTREAM_JSON_BYTES + 1)
            if len(raw_bytes) > MAX_UPSTREAM_JSON_BYTES:
                last_reason = f"judge-response-too-large:{model}"
                continue
            raw = json.loads(raw_bytes.decode("utf-8"))
            if not isinstance(raw, dict):
                last_reason = f"judge-invalid-envelope:{model}"
                continue
            content, total_tokens, err_tag = _extract_gateway_content_and_tokens(raw, is_anthropic)
            if content is None:
                last_reason = f"judge-{err_tag}:{model}"
                continue
            parsed = json.loads(extract_json_object(content))
            if not is_valid_judge_payload(parsed):
                last_reason = f"judge-schema-mismatch:{model}"
                continue
            parsed["_judge_model"] = model
            parsed["_judge_tokens"] = total_tokens
            return parsed, ""
        except urllib.error.HTTPError as exc:
            last_reason = f"judge-http-{exc.code}:{model}"
            if exc.code in _FAST_FAIL_HTTP_CODES:
                break
        except (
            urllib.error.URLError,
            TimeoutError,
            OSError,
            KeyError,
            IndexError,
            TypeError,
            ValueError,
            UnicodeDecodeError,
            json.JSONDecodeError,
        ) as exc:
            last_reason = f"judge-fallback:{type(exc).__name__}:{model}"
    return None, last_reason


def _prepare_three_tier_payload(
    payload: dict[str, Any],
    on_status: Callable[[dict[str, str]], None] | None = None,
) -> tuple[dict[str, Any], dict[str, Any]]:
    """Run 5ms fast-filter and, for substantive answers with API Key, mandatory Prompt B Judge."""
    enriched_base = dict(payload)
    if not _as_str_list(enriched_base.get("expected_keywords"), max_items=16):
        claims = [p["claim"] for p in normalize_rubric_points(enriched_base)]
        if claims:
            enriched_base["expected_keywords"] = claims

    if not _coerce_bool(enriched_base.get("three_tier"), default=True):
        return enriched_base, {"fastFilterAction": "legacy-single-turn", "fastFilterReason": "three_tier=false", "judgeTokens": 0}
    _, _, _, setup_err = _validate_gateway_setup(enriched_base)
    has_gateway = (setup_err == "")
    fast = classify_fast_filter(enriched_base, has_gateway=has_gateway)
    trace: dict[str, Any] = {
        "fastFilterAction": fast["action"],
        "fastFilterReason": fast["reason"],
        "judgeTokens": 0,
    }
    if fast["action"] != "needs_judge":
        if has_gateway and fast["action"] == "meta" and fast["intent"] in {"analogy", "prereq", "feynman", "skip"}:
            meta_map = {
                "analogy": "request_analogy",
                "prereq": "request_prereq",
                "feynman": "request_feynman",
                "skip": "skip",
            }
            mapped_meta = meta_map[fast["intent"]]
            enriched_base["_state_decision"] = apply_judge_verdict(
                enriched_base,
                {
                    "meta_intent": mapped_meta,
                    "answer_quality": "meta_intent",
                    "mastery_attribution": "meta_action",
                    "matched_ids": [],
                    "missing_ids": [],
                    "misconceptions": [],
                    "confidence": 0.92,
                },
            )
        return enriched_base, trace

    if on_status is not None:
        on_status({"phase": "judging", "message": "已提交 · 正在核对因果..."})

    judge_raw, judge_err = call_fast_judge_gateway(enriched_base)
    if judge_raw is None:
        trace["judgeFallbackReason"] = judge_err
        return enriched_base, trace

    state_decision = apply_judge_verdict(enriched_base, judge_raw)
    enriched_base["_state_decision"] = state_decision
    trace["judgeTokens"] = int(judge_raw.get("_judge_tokens") or 0)
    trace["judgeModel"] = str(judge_raw.get("_judge_model") or "")
    return enriched_base, trace


def call_model_gateway(payload: dict[str, Any]) -> tuple[dict[str, Any] | None, str]:
    """Query configured OpenAI/GLM/Anthropic chat endpoint within <=10.5s total budget."""
    base_url, api_key, is_anthropic, setup_err = _validate_gateway_setup(payload)
    if setup_err:
        return None, setup_err

    candidates = _resolve_model_candidates(payload)
    budget_sec = _resolve_timeout_sec(os.environ.get("GLM_TIMEOUT_SEC"))
    deadline = time.monotonic() + budget_sec
    sys_prompt, chat_messages = build_chat_messages(payload)
    mode = resolve_turn_mode(payload)

    last_reason = "gateway-unavailable"
    for model in candidates:
        remaining = deadline - time.monotonic()
        if remaining < 0.8:
            last_reason = f"gateway-timeout-budget:{model}"
            break

        req = _build_gateway_request(
            base_url=base_url,
            api_key=api_key,
            model=model,
            sys_prompt=sys_prompt,
            chat_messages=chat_messages,
            is_anthropic=is_anthropic,
            stream=False,
        )
        try:
            with _SAFE_OPENER.open(req, timeout=remaining) as resp:
                raw_bytes = resp.read(MAX_UPSTREAM_JSON_BYTES + 1)
            if len(raw_bytes) > MAX_UPSTREAM_JSON_BYTES:
                last_reason = f"gateway-response-too-large:{model}"
                continue
            raw = json.loads(raw_bytes.decode("utf-8"))
            if not isinstance(raw, dict):
                last_reason = f"gateway-invalid-envelope:{model}"
                continue
            content, total_tokens, err_tag = _extract_gateway_content_and_tokens(raw, is_anthropic)
            if content is None:
                last_reason = f"gateway-{err_tag}:{model}"
                continue
            parsed = json.loads(extract_json_object(content))
            if not isinstance(parsed, dict):
                last_reason = f"gateway-non-object-turn:{model}"
                continue
            parsed["_model_used"] = model
            parsed["_total_tokens"] = total_tokens
            parsed.setdefault("mode", mode)
            return parsed, ""
        except urllib.error.HTTPError as exc:
            last_reason = f"gateway-http-{exc.code}:{model}"
            if exc.code in _FAST_FAIL_HTTP_CODES:
                break
        except (
            urllib.error.URLError,
            TimeoutError,
            OSError,
            KeyError,
            IndexError,
            TypeError,
            ValueError,
            UnicodeDecodeError,
            json.JSONDecodeError,
        ) as exc:
            last_reason = f"gateway-fallback:{type(exc).__name__}:{model}"
    return None, last_reason


def _invoke_json_gateway_step(
    *,
    base_url: str,
    api_key: str,
    is_anthropic: bool,
    candidates: list[str],
    sys_prompt: str,
    chat_messages: list[dict[str, str]],
    max_tokens: int,
    temperature: float,
    deadline: float,
    tag: str,
) -> tuple[dict[str, Any] | None, str]:
    """Execute one non-streaming JSON gateway step with shared error/budget handling."""
    last_reason = f"{tag}-unavailable"
    for model in candidates:
        remaining = deadline - time.monotonic()
        if remaining < 0.8:
            last_reason = f"{tag}-timeout-budget:{model}"
            break
        req = _build_gateway_request(
            base_url=base_url,
            api_key=api_key,
            model=model,
            sys_prompt=sys_prompt,
            chat_messages=chat_messages,
            is_anthropic=is_anthropic,
            stream=False,
            max_tokens=max_tokens,
            temperature=temperature,
        )
        try:
            with _SAFE_OPENER.open(req, timeout=remaining) as resp:
                raw_bytes = resp.read(MAX_UPSTREAM_JSON_BYTES + 1)
            if len(raw_bytes) > MAX_UPSTREAM_JSON_BYTES:
                last_reason = f"{tag}-response-too-large:{model}"
                continue
            raw = json.loads(raw_bytes.decode("utf-8"))
            if not isinstance(raw, dict):
                last_reason = f"{tag}-invalid-envelope:{model}"
                continue
            content, _tokens, err_tag = _extract_gateway_content_and_tokens(raw, is_anthropic)
            if content is None:
                last_reason = f"{tag}-{err_tag}:{model}"
                continue
            parsed = json.loads(extract_json_object(content))
            if not isinstance(parsed, dict):
                last_reason = f"{tag}-non-object:{model}"
                continue
            return parsed, ""
        except urllib.error.HTTPError as exc:
            last_reason = f"{tag}-http-{exc.code}:{model}"
            if exc.code in _FAST_FAIL_HTTP_CODES:
                break
        except (
            urllib.error.URLError,
            TimeoutError,
            OSError,
            KeyError,
            IndexError,
            TypeError,
            ValueError,
            UnicodeDecodeError,
            json.JSONDecodeError,
        ) as exc:
            last_reason = f"{tag}-fallback:{type(exc).__name__}:{model}"
    return None, last_reason


def _normalize_pass1_chains(raw_chains: Any, fallback_chains: list[dict[str, str]]) -> list[dict[str, str]]:
    out: list[dict[str, str]] = []
    if isinstance(raw_chains, list):
        for idx, item in enumerate(raw_chains[:5]):
            if not isinstance(item, dict):
                continue
            premise = str(item.get("premise") or "").strip()
            mech = str(item.get("mechanism") or "").strip()
            outcome = str(item.get("outcome") or "").strip()
            boundary = str(item.get("failure_boundary") or "").strip()
            if not (premise and mech):
                continue
            out.append({
                "chain_id": str(item.get("chain_id") or f"c{idx + 1}").strip() or f"c{idx + 1}",
                "topic_label": str(item.get("topic_label") or f"核心节点 {idx + 1}").strip(),
                "premise": premise,
                "mechanism": mech,
                "outcome": outcome or "维持机制预期结果",
                "failure_boundary": boundary or "抽离前提条件后触发退化边界",
            })
    if not out:
        return []
    for fb in fallback_chains:
        if len(out) >= 3:
            break
        out.append(dict(fb, chain_id=f"c{len(out) + 1}"))
    return out[:5]


def _normalize_pass2_traps(
    raw_traps: Any,
    chains: list[dict[str, str]],
) -> dict[str, list[dict[str, str]]]:
    offline_traps = compiler_pass2_trap_miner_offline(chains)
    traps_by_chain: dict[str, list[dict[str, str]]] = {}
    if isinstance(raw_traps, list):
        for idx, item in enumerate(raw_traps):
            if not isinstance(item, dict):
                continue
            cid = str(item.get("chain_id") or (chains[idx]["chain_id"] if idx < len(chains) else f"c{idx + 1}")).strip()
            raw_list = item.get("common_traps")
            cleaned: list[dict[str, str]] = []
            if isinstance(raw_list, list):
                for tr in raw_list[:4]:
                    if isinstance(tr, dict) and str(tr.get("pattern") or "").strip():
                        ttype = str(tr.get("type") or "concept_confusion").strip()
                        if ttype not in {"concept_confusion", "reversed_causality", "keyword_stuffing"}:
                            ttype = "concept_confusion"
                        cleaned.append({"type": ttype, "pattern": str(tr["pattern"]).strip()})
            if cleaned:
                traps_by_chain[cid] = cleaned
    for ch in chains:
        cid = ch["chain_id"]
        if cid not in traps_by_chain:
            traps_by_chain[cid] = offline_traps[cid]
    return traps_by_chain


def compile_lesson_plan_via_gateway(
    payload: dict[str, Any],
    fallback_plan: dict[str, Any],
    on_status: Callable[[dict[str, str]], None] | None = None,
) -> tuple[dict[str, Any] | None, str]:
    """Run the 4-Pass Adversarial Curriculum Compiler over the LLM gateway with Pass 4 Linter + 1-retry rewrite."""
    base_url, api_key, is_anthropic, setup_err = _validate_gateway_setup(payload)
    if setup_err:
        return None, setup_err

    candidates = _resolve_model_candidates(payload)
    per_step_budget = _resolve_timeout_sec(os.environ.get("GLM_TIMEOUT_SEC"))
    deadline = time.monotonic() + max(per_step_budget * 2.5, 18.0)
    material_title = str(payload.get("material_title") or payload.get("course_name") or "未命名资料").strip() or "未命名资料"
    offline_nodes = list(fallback_plan.get("nodes") or [])

    # Pass 1: Causal Distiller
    if on_status is not None:
        on_status({"phase": "pass1", "pass": "1/4", "message": "Pass 1/4 · 因果骨架提取 (Causal Distiller)..."})
    p1_sys, p1_msgs = build_compiler_pass1_messages(payload)
    parsed1, err1 = _invoke_json_gateway_step(
        base_url=base_url,
        api_key=api_key,
        is_anthropic=is_anthropic,
        candidates=candidates,
        sys_prompt=p1_sys,
        chat_messages=p1_msgs,
        max_tokens=1200,
        temperature=0.2,
        deadline=deadline,
        tag="plan-pass1",
    )
    if parsed1 is None:
        return None, err1

    # Backward compatibility for legacy single-shot mock gateways returning {"steps": [...]}
    if "causal_chains" not in parsed1 and "nodes" not in parsed1 and isinstance(parsed1.get("steps"), list):
        merged = merge_llm_plan(parsed1, fallback_plan)
        merged["nodes"] = offline_nodes
        merged["compiler_version"] = ADVERSARIAL_COMPILER_VERSION
        merged["compiler_trace"] = {
            "passes": [{"id": "legacy_single_pass", "status": "ok", "mode": "llm"}],
            "node_count": len(offline_nodes),
            "lint_passed": True,
            "rewrite_attempts": 0,
        }
        return merged, ""

    pass_logs: list[dict[str, Any]] = []
    if "nodes" in parsed1 and "causal_chains" not in parsed1:
        raw_nodes = parsed1.get("nodes") if isinstance(parsed1.get("nodes"), list) else []
        nodes = [sanitize_compiled_node(n, idx) for idx, n in enumerate(raw_nodes[:5])]
        pass_logs.append({"id": "pass1_causal_distiller", "status": "skipped", "mode": "direct_nodes"})
        pass_logs.append({"id": "pass2_trap_miner", "status": "skipped", "mode": "direct_nodes"})
        pass_logs.append({"id": "pass3_codegen", "status": "ok", "mode": "llm", "nodes": len(nodes)})
    else:
        offline_chains = [
            {
                "chain_id": f"c{idx + 1}",
                "topic_label": str(n.get("hidden_topic_label") or f"节点 {idx + 1}"),
                "premise": (n.get("rubric_points") or [{}])[0].get("claim", "前置条件"),
                "mechanism": "核心机制控制状态流转",
                "outcome": "保障系统一致性",
                "failure_boundary": "抽离前提条件后触发失效边界",
            }
            for idx, n in enumerate(offline_nodes)
        ]
        chains = _normalize_pass1_chains(parsed1.get("causal_chains"), offline_chains)
        if not chains:
            return None, "plan-pass1-empty-chains"
        pass_logs.append({"id": "pass1_causal_distiller", "status": "ok", "mode": "llm", "chains": len(chains)})

        # Pass 2: Adversarial Trap Miner
        if on_status is not None:
            on_status({"phase": "pass2", "pass": "2/4", "message": "Pass 2/4 · 对抗性陷阱挖掘 (Trap Miner)..."})
        p2_sys, p2_msgs = build_compiler_pass2_messages(chains, material_title)
        parsed2, _err2 = _invoke_json_gateway_step(
            base_url=base_url,
            api_key=api_key,
            is_anthropic=is_anthropic,
            candidates=candidates,
            sys_prompt=p2_sys,
            chat_messages=p2_msgs,
            max_tokens=1200,
            temperature=0.25,
            deadline=deadline,
            tag="plan-pass2",
        )
        traps_by_chain = _normalize_pass2_traps(parsed2.get("traps") if isinstance(parsed2, dict) else None, chains)
        pass_logs.append({
            "id": "pass2_trap_miner",
            "status": "ok",
            "mode": "llm" if isinstance(parsed2, dict) and parsed2.get("traps") else "deterministic-fallback",
            "trap_groups": len(traps_by_chain),
        })

        # Pass 3: Curriculum Codegen
        if on_status is not None:
            on_status({"phase": "pass3", "pass": "3/4", "message": "Pass 3/4 · 可运行节点 IR 合成 (Codegen)..."})
        p3_sys, p3_msgs = build_compiler_pass3_messages(chains, traps_by_chain, material_title)
        parsed3, _err3 = _invoke_json_gateway_step(
            base_url=base_url,
            api_key=api_key,
            is_anthropic=is_anthropic,
            candidates=candidates,
            sys_prompt=p3_sys,
            chat_messages=p3_msgs,
            max_tokens=1600,
            temperature=0.2,
            deadline=deadline,
            tag="plan-pass3",
        )
        raw_nodes = parsed3.get("nodes") if isinstance(parsed3, dict) and isinstance(parsed3.get("nodes"), list) else []
        if raw_nodes:
            nodes = [sanitize_compiled_node(n, idx) for idx, n in enumerate(raw_nodes[:5])]
            pass_logs.append({"id": "pass3_codegen", "status": "ok", "mode": "llm", "nodes": len(nodes)})
        else:
            nodes = compiler_pass3_codegen_offline(chains, traps_by_chain, material_title)
            pass_logs.append({"id": "pass3_codegen", "status": "fallback", "mode": "deterministic", "nodes": len(nodes)})

    # Pass 4: Zero-Token Static Pedagogy Linter + at most 1 local rewrite
    if on_status is not None:
        on_status({"phase": "pass4", "pass": "4/4", "message": "Pass 4/4 · 静态门禁体检 (Pedagogy Linter)..."})
    lint_before = lint_compiled_nodes(nodes)
    rewrite_attempts = 0
    if not lint_before["passed"]:
        rewrite_attempts = 1
        defective_ids = set(lint_before["issues_by_node"].keys())
        defective_nodes = [n for n in nodes if n["node_id"] in defective_ids] or list(nodes)
        p4_sys, p4_msgs = build_compiler_pass4_repair_messages(defective_nodes, lint_before["issues_by_node"])
        parsed4, _err4 = _invoke_json_gateway_step(
            base_url=base_url,
            api_key=api_key,
            is_anthropic=is_anthropic,
            candidates=candidates,
            sys_prompt=p4_sys,
            chat_messages=p4_msgs,
            max_tokens=1400,
            temperature=0.1,
            deadline=deadline,
            tag="plan-pass4",
        )
        if isinstance(parsed4, dict) and isinstance(parsed4.get("nodes"), list):
            rewritten = [sanitize_compiled_node(n, idx) for idx, n in enumerate(parsed4["nodes"][:5])]
            by_id = {rn["node_id"]: rn for rn in rewritten if rn.get("node_id")}
            merged_nodes: list[dict[str, Any]] = []
            for idx, orig in enumerate(nodes):
                if orig["node_id"] in by_id:
                    merged_nodes.append(by_id[orig["node_id"]])
                elif idx < len(rewritten) and not lint_before["node_count_ok"]:
                    merged_nodes.append(rewritten[idx])
                else:
                    merged_nodes.append(orig)
            if not lint_before["node_count_ok"] and len(rewritten) >= 3:
                merged_nodes = rewritten[:5]
            nodes = merged_nodes

    # Final deterministic guarantee so Pass 4 post-condition always holds (3-5 nodes, zero lint errors)
    for fb in offline_nodes:
        if len(nodes) >= 3:
            break
        nodes.append(dict(fb))
    nodes = nodes[:5]
    lint_mid = lint_compiled_nodes(nodes)
    final_nodes = [
        repair_compiled_node_deterministic(n, offline_nodes[idx % max(1, len(offline_nodes))] if offline_nodes else None, idx)
        if n["node_id"] in lint_mid["issues_by_node"]
        else n
        for idx, n in enumerate(nodes)
    ]
    lint_after = lint_compiled_nodes(final_nodes)
    pass_logs.append({
        "id": "pass4_pedagogy_linter",
        "status": "passed" if lint_after["passed"] else "repaired",
        "mode": "zero-token-static",
        "initial_issues": len(lint_before["all_issues"]),
        "rewrite_attempts": rewrite_attempts,
        "final_passed": lint_after["passed"],
    })
    trace = {
        "passes": pass_logs,
        "node_count": len(final_nodes),
        "lint_passed": lint_after["passed"],
        "rewrite_attempts": rewrite_attempts,
    }
    return assemble_compiled_plan(final_nodes, payload, source="llm", compiler_trace=trace), ""


def call_model_gateway_for_plan(payload: dict[str, Any]) -> tuple[dict[str, Any] | None, str]:
    """Run the 4-Pass Adversarial Compiler over LLM gateway; failures return (None, reason)."""
    fallback_plan = compile_lesson_plan_offline(payload)
    return compile_lesson_plan_via_gateway(payload, fallback_plan)


def call_model_gateway_stream(
    payload: dict[str, Any],
    on_delta: Callable[[str], None],
) -> tuple[dict[str, Any] | None, str, dict[str, Any]]:
    """Stream upstream LLM deltas, gating <think> and premature answer leaks before emitting."""
    meta: dict[str, Any] = {"streamed_speech": "", "stream_leak_detected": False}
    base_url, api_key, is_anthropic, setup_err = _validate_gateway_setup(payload)
    if setup_err:
        return None, setup_err, meta

    candidates = _resolve_model_candidates(payload)
    budget_sec = _resolve_timeout_sec(os.environ.get("GLM_TIMEOUT_SEC"))
    deadline = time.monotonic() + budget_sec
    sys_prompt, chat_messages = build_chat_messages(payload)

    expected = _as_str_list(payload.get("expected_keywords"), max_items=16) or [
        p["claim"] for p in normalize_rubric_points(payload)
    ]
    prior_hits = _as_str_list(
        payload.get("recent_partial_hits") or payload.get("recentPartialHits"),
        max_items=16,
    )
    student_answer = str(payload.get("student_answer") or "")
    question = str(payload.get("question") or "")
    try:
        attempt_count = max(1, int(payload.get("attempt_count") or 1))
    except (TypeError, ValueError):
        attempt_count = 1
    r_stage = resolve_r_stage(payload)
    intent = _detect_classroom_intent(student_answer, expected) if student_answer else "substantive"

    last_reason = "gateway-unavailable"
    for model in candidates:
        remaining = deadline - time.monotonic()
        if remaining < 0.8:
            last_reason = f"gateway-timeout-budget:{model}"
            break

        req = _build_gateway_request(
            base_url=base_url,
            api_key=api_key,
            model=model,
            sys_prompt=sys_prompt,
            chat_messages=chat_messages,
            is_anthropic=is_anthropic,
            stream=True,
        )
        extractor = StreamingTurnExtractor()
        emitted_chunks: list[str] = []
        leak_detected = False
        reported_tokens = 0

        state_decision = payload.get("_state_decision")
        is_valve_unlock = isinstance(state_decision, dict) and (
            state_decision.get("valveStage") == "scaffolded_pass_unlock"
            or state_decision.get("stateDirective") == "fuse_3rd_fail"
        )

        def _maybe_emit(new_chunk: str) -> None:
            nonlocal leak_detected
            if not new_chunk or leak_detected:
                return
            if not is_valve_unlock and is_speech_leaking_answer(
                extractor.speech_text,
                expected,
                student_answer=student_answer,
                attempt_count=attempt_count,
                r_stage=r_stage,
                intent=intent,
                question=question,
                prior_hits=prior_hits,
            ):
                leak_detected = True
                return
            emitted_chunks.append(new_chunk)
            on_delta(new_chunk)

        try:
            with _SAFE_OPENER.open(req, timeout=remaining) as resp:
                ctype = (resp.headers.get("Content-Type") or "").lower()
                if "event-stream" in ctype:
                    total_bytes = 0
                    while True:
                        if time.monotonic() > deadline:
                            raise TimeoutError("stream deadline exceeded")
                        raw_line = resp.readline()
                        if not raw_line:
                            break
                        total_bytes += len(raw_line)
                        if total_bytes > MAX_UPSTREAM_JSON_BYTES:
                            raise ValueError("upstream stream too large")
                        line = raw_line.decode("utf-8", errors="replace").strip()
                        if not line.startswith("data:"):
                            continue
                        data_str = line[5:].strip()
                        if data_str == "[DONE]":
                            break
                        delta_text, tok = _extract_upstream_sse_delta(data_str, is_anthropic)
                        if tok > 0:
                            reported_tokens = max(reported_tokens, tok)
                        if delta_text:
                            _maybe_emit(extractor.feed(delta_text))
                    _maybe_emit(extractor.finalize())
                    full_text = extractor.raw_clean_text
                else:
                    raw_bytes = resp.read(MAX_UPSTREAM_JSON_BYTES + 1)
                    if len(raw_bytes) > MAX_UPSTREAM_JSON_BYTES:
                        last_reason = f"gateway-response-too-large:{model}"
                        continue
                    raw = json.loads(raw_bytes.decode("utf-8"))
                    if not isinstance(raw, dict):
                        last_reason = f"gateway-invalid-envelope:{model}"
                        continue
                    content, tok, err_tag = _extract_gateway_content_and_tokens(raw, is_anthropic)
                    if content is None:
                        last_reason = f"gateway-{err_tag}:{model}"
                        continue
                    reported_tokens = tok
                    _maybe_emit(extractor.feed(content))
                    _maybe_emit(extractor.finalize())
                    full_text = content

            meta["streamed_speech"] = "".join(emitted_chunks)
            meta["stream_leak_detected"] = leak_detected
            parsed = json.loads(extract_json_object(full_text))
            if not isinstance(parsed, dict):
                last_reason = f"gateway-non-object-turn:{model}"
                continue
            parsed["_model_used"] = model
            parsed["_total_tokens"] = reported_tokens
            return parsed, "", meta
        except urllib.error.HTTPError as exc:
            last_reason = f"gateway-http-{exc.code}:{model}"
            if exc.code in _FAST_FAIL_HTTP_CODES:
                break
        except (
            urllib.error.URLError,
            TimeoutError,
            OSError,
            KeyError,
            IndexError,
            TypeError,
            ValueError,
            UnicodeDecodeError,
            json.JSONDecodeError,
        ) as exc:
            meta["streamed_speech"] = "".join(emitted_chunks)
            meta["stream_leak_detected"] = leak_detected
            last_reason = f"gateway-fallback:{type(exc).__name__}:{model}"
    return None, last_reason, meta


def _allowed_cors_origin(origin: str) -> str | None:
    cleaned = origin.strip()
    if not cleaned:
        return None
    lowered = cleaned.lower()
    has_session_token = bool(os.environ.get("TUTOR_SESSION_TOKEN", "").strip())
    if lowered == "null":
        if os.environ.get("TUTOR_ALLOW_FILE_ORIGIN", "1") == "0":
            return None
        if not has_session_token and os.environ.get("TUTOR_ALLOW_ANON_NULL_ORIGIN", "") != "1":
            return None
        return "null"
    if lowered.startswith("file://"):
        return cleaned if os.environ.get("TUTOR_ALLOW_FILE_ORIGIN", "1") != "0" else None
    extra = {item.strip() for item in os.environ.get("TUTOR_CORS_ORIGINS", "").split(",") if item.strip()}
    if "*" in extra or cleaned in extra:
        return cleaned
    try:
        parsed = urlparse(cleaned)
    except ValueError:
        return None
    host = (parsed.hostname or "").lower()
    if parsed.scheme in {"http", "https"} and host in {"127.0.0.1", "localhost", "::1"}:
        return cleaned
    return None


def _build_downloads_info() -> dict[str, Any]:
    """Return repository, release, and local voice model download metadata."""
    github_repo = os.environ.get("TUTOR_GITHUB_REPO_URL", "https://github.com/knnybb/oneByone").rstrip("/")
    gitee_repo = os.environ.get("TUTOR_GITEE_REPO_URL", "https://gitee.com/knnybb/oneByone").rstrip("/")
    return {
        "github_repo_url": github_repo,
        "github_releases_url": os.environ.get("TUTOR_GITHUB_RELEASES_URL", f"{github_repo}/releases"),
        "gitee_repo_url": gitee_repo,
        "gitee_releases_url": os.environ.get("TUTOR_GITEE_RELEASES_URL", f"{gitee_repo}/releases"),
        "hf_mirror_url": f"https://hf-mirror.com/{BREEZE_MODEL_REPO}",
        "huggingface_url": f"https://huggingface.co/{BREEZE_MODEL_REPO}",
        "local_tts_url": "http://127.0.0.1:8080",
        "model_repo": BREEZE_MODEL_REPO,
        "model_revision": BREEZE_MODEL_REVISION,
        "model_size_gb": 4.3,
        "win_tts_repo": BREEZE_WIN_MODEL_REPO,
        "win_tts_revision": BREEZE_WIN_MODEL_REVISION,
        "win_tts_release_url": BREEZE_WIN_RUNTIME_RELEASE,
        "win_hf_mirror_url": f"https://hf-mirror.com/{BREEZE_WIN_MODEL_REPO}",
        "win_huggingface_url": f"https://huggingface.co/{BREEZE_WIN_MODEL_REPO}",
    }


def _repo_root() -> Path:
    return Path(__file__).resolve().parents[2]


class TutorBackendHandler(BaseHTTPRequestHandler):
    """Thread-safe HTTP handler for lesson turns, state sync, and TTS proxy."""

    server_version = "OneByOneTutorBackend/1.1"

    def log_message(self, fmt: str, *args: Any) -> None:
        if os.environ.get("TUTOR_ACCESS_LOG") != "1":
            return
        sys.stderr.write(f"[TutorBackend] {self.address_string()} - {fmt % args}\n")

    def _send_cors_headers(self) -> None:
        origin = self.headers.get("Origin", "")
        allowed = _allowed_cors_origin(origin)
        if allowed is not None:
            self.send_header("Access-Control-Allow-Origin", allowed)
            self.send_header("Vary", "Origin")
            self.send_header("Access-Control-Allow-Methods", "GET, POST, DELETE, OPTIONS")
            self.send_header(
                "Access-Control-Allow-Headers",
                "Content-Type, Authorization, Accept, Cache-Control, Pragma, Last-Event-ID, X-Requested-With, X-LLM-API-Key, X-ASR-API-Key",
            )
            self.send_header("Access-Control-Expose-Headers", "Content-Type")
            self.send_header("Access-Control-Max-Age", "600")
            if (self.headers.get("Access-Control-Request-Private-Network") or "").strip().lower() == "true":
                self.send_header("Access-Control-Allow-Private-Network", "true")

    def _send_file(self, path: Path, content_type: str) -> None:
        try:
            raw = path.read_bytes()
        except OSError:
            self._send_json(404, {"error": "not_found"})
            return
        self.send_response(200)
        self._send_cors_headers()
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def _send_json(self, status: int, data: Any) -> None:
        raw = json.dumps(data, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self._send_cors_headers()
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def _client_key(self) -> str:
        return self.client_address[0] if self.client_address else "unknown"

    def _check_auth(self) -> bool:
        required = os.environ.get("TUTOR_SESSION_TOKEN", "").strip()
        if not required:
            return os.environ.get("TUTOR_ALLOW_DEV_ANON", "") == "1"
        header = self.headers.get("Authorization", "")
        expected = f"Bearer {required}"
        return hmac.compare_digest(header.encode("utf-8"), expected.encode("utf-8"))

    def _read_json(self, max_bytes: int = MAX_BODY_BYTES) -> tuple[dict[str, Any] | None, int, str]:
        raw_len = self.headers.get("Content-Length")
        if raw_len is None or not raw_len.strip():
            return {}, 200, ""
        try:
            length = int(raw_len.strip())
        except ValueError:
            return None, 400, "invalid_content_length"
        if length < 0:
            return None, 400, "invalid_content_length"
        if length == 0:
            return {}, 200, ""
        if length > max_bytes:
            return None, 413, "payload_too_large"
        try:
            raw = self.rfile.read(length)
        except (OSError, TimeoutError):
            return None, 400, "incomplete_body"
        if len(raw) != length:
            return None, 400, "incomplete_body"
        try:
            parsed = json.loads(raw.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError):
            return None, 400, "invalid_json"
        if not isinstance(parsed, dict):
            return None, 400, "json_object_required"
        hdr_api_key = (self.headers.get("X-LLM-API-Key") or "").strip()
        if hdr_api_key and not str(parsed.get("api_key") or parsed.get("llm_api_key") or "").strip():
            parsed["api_key"] = hdr_api_key
        return parsed, 200, ""

    def _read_state_record(self, path: Path) -> tuple[dict[str, Any] | None, bool]:
        """Return (record_dict_or_None_if_missing, ok). False indicates corrupted JSON."""
        if not path.exists():
            return None, True
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, UnicodeDecodeError, json.JSONDecodeError):
            return None, False
        if not isinstance(data, dict):
            return None, False
        return data, True

    def do_OPTIONS(self) -> None:
        self.send_response(204)
        self._send_cors_headers()
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_GET(self) -> None:
        parsed = urlparse(self.path)
        if parsed.path in {"/", "/index.html"}:
            web_path = _repo_root() / "outputs/02-语音家教体验小样.html"
            if web_path.is_file():
                self._send_file(web_path, "text/html; charset=utf-8")
                return
            self._send_json(404, {"error": "web_ui_not_found"})
            return

        if parsed.path == "/download_model.sh":
            script_path = _repo_root() / "work/BreezeMLX/download_model.sh"
            if script_path.is_file():
                self._send_file(script_path, "text/x-shellscript; charset=utf-8")
                return
            self._send_json(404, {"error": "download_script_not_found"})
            return

        if parsed.path == "/download_model_win.ps1":
            script_path = _repo_root() / "work/BreezeWin/download_model.ps1"
            if script_path.is_file():
                self._send_file(script_path, "text/plain; charset=utf-8")
                return
            self._send_json(404, {"error": "win_download_script_not_found"})
            return

        if parsed.path == "/sample-course.tutorcourse.json":
            sample_path = _repo_root() / "outputs/示例课程包-高三地理大气环流.tutorcourse.json"
            if sample_path.is_file():
                self._send_file(sample_path, "application/json; charset=utf-8")
                return
            self._send_json(404, {"error": "sample_course_not_found"})
            return

        if parsed.path == "/health":
            tts_probe = _probe_local_tts_health(timeout=0.25)
            asr_backends = _detect_local_asr_backends()
            self._send_json(200, {
                "status": "ok",
                "service": "onebyone-tutor-backend",
                "default_model": os.environ.get("GLM_MODEL", "glm-4.7-flash"),
                "gateway_configured": bool(os.environ.get("GLM_API_KEY") or os.environ.get("OPENAI_API_KEY")),
                "byok_supported": True,
                "voice_model_hosted": _resolve_voice_model_dir() is not None,
                "local_tts_online": bool(tts_probe.get("online")),
                "local_tts_status": tts_probe.get("status", "offline"),
                "local_tts_ws_port": tts_probe.get("ws_port", 0),
                "asr_backends": asr_backends,
                "asr_available": bool(asr_backends),
            })
            return

        if parsed.path == "/v1/tts/local/status":
            if not self._check_auth():
                self._send_json(401, {"error": "unauthorized"})
                return
            qs = parse_qs(parsed.query)
            tts_url = (qs.get("url") or [os.environ.get("BREEZE_URL", "http://127.0.0.1:8080")])[0]
            self._send_json(200, _probe_local_tts_health(tts_url, timeout=0.6))
            return

        if parsed.path == "/v1/downloads/info":
            self._send_json(200, _build_downloads_info())
            return

        if parsed.path == "/v1/tts/model/manifest":
            if not self._check_auth():
                self._send_json(401, {"error": "unauthorized"})
                return
            self._handle_voice_model_manifest()
            return

        if parsed.path.startswith("/v1/tts/model/files/"):
            if not self._check_auth():
                self._send_json(401, {"error": "unauthorized"})
                return
            rel = unquote(parsed.path[len("/v1/tts/model/files/"):])
            self._handle_voice_model_file(rel)
            return

        if parsed.path == "/v1/state/sync":
            if not self._check_auth():
                self._send_json(401, {"error": "unauthorized"})
                return
            if not _check_rate_limit(f"state:{self._client_key()}"):
                self._send_json(429, {"error": "rate_limit_exceeded"})
                return
            qs = parse_qs(parsed.query)
            user_id = sanitize_user_id((qs.get("user_id") or ["default"])[0])
            with _lock_for_user(user_id):
                path = STATE_DIR / f"{user_id}.json"
                record, ok = self._read_state_record(path)
                if not ok:
                    self._send_json(500, {"error": "corrupted_state_record"})
                    return
                if record is None or record.get("is_deleted"):
                    self._send_json(200, {"user_id": user_id, "state": None})
                    return
                self._send_json(200, record)
            return

        self._send_json(404, {"error": "not_found"})

    def do_POST(self) -> None:
        parsed = urlparse(self.path)
        if not self._check_auth():
            self._send_json(401, {"error": "unauthorized"})
            return

        if parsed.path == "/v1/lesson/turn":
            self._handle_lesson_turn()
            return
        if parsed.path == "/v1/lesson/plan":
            self._handle_lesson_plan()
            return
        if parsed.path == "/v1/state/sync":
            self._handle_state_sync_post()
            return
        if parsed.path == "/v1/tts/speech":
            self._handle_tts_speech()
            return
        if parsed.path == "/v1/tts/local/start":
            self._handle_local_tts_start()
            return
        if parsed.path == "/v1/asr/transcribe":
            self._handle_asr_transcribe()
            return

        self._send_json(404, {"error": "not_found"})

    def _finalize_lesson_turn(
        self,
        *,
        payload: dict[str, Any],
        gateway_turn: dict[str, Any] | None,
        reason: str,
        started: float,
        streamed_speech: str = "",
        stream_leak_detected: bool = False,
    ) -> dict[str, Any]:
        subject_category = str(payload.get("subject_category") or "")
        mode = resolve_turn_mode(payload)
        is_remote = gateway_turn is not None
        raw_turn = gateway_turn if gateway_turn is not None else scripted_turn_decide(payload)
        turn = dict(raw_turn)
        turn.setdefault("mode", mode)
        model_used = str(turn.pop("_model_used", "scripted")) if is_remote else "scripted"
        raw_tokens = turn.pop("_total_tokens", 0) if is_remote else 0
        try:
            total_tokens = max(0, int(raw_tokens or 0))
        except (TypeError, ValueError):
            total_tokens = 0

        evidence = _as_str_list(turn.get("evidence"), max_items=16)
        if reason:
            _append_unique_tag(evidence, reason)
        turn["evidence"] = evidence

        guarded = guardian_validate(
            turn,
            subject_category=subject_category,
            is_remote=is_remote,
            context=payload,
        )

        if mode != "ask":
            # Non-grading modes must stay non-grading even if Guardian downgraded confidence.
            if (not is_remote) or "guardian:empty-speech" in guarded["evidence"]:
                guarded = guardian_validate(
                    scripted_mode_turn(payload, mode),
                    subject_category=subject_category,
                    is_remote=False,
                    context=payload,
                )
                model_used = "scripted-mode-turn"
            elif guarded["confidence"] < 0.55:
                guarded = guardian_validate(
                    scripted_mode_turn(payload, mode),
                    subject_category=subject_category,
                    is_remote=False,
                    context=payload,
                )
                guarded["evidence"].append(f"fallback:{reason or 'low-confidence'}")
                model_used = f"{model_used}->scripted-mode-fallback"
            guarded["accepted"] = False
        elif is_remote and (
            guarded["confidence"] < 0.55
            or "guardian:empty-speech" in guarded["evidence"]
            or "guardian:missing-evidence" in guarded["evidence"]
            or "guardian:ungrounded-evidence" in guarded["evidence"]
        ):
            guarded = build_low_confidence_degraded_turn(payload, guarded)
            guarded = guardian_validate(guarded, subject_category=subject_category, is_remote=False, context=payload)
            model_used = f"{model_used}->guardian-fallback"

        replaced = (
            bool(guarded.get("replaced"))
            or stream_leak_detected
            or (bool(streamed_speech) and guarded["speech"] != streamed_speech)
        )
        guarded["replaced"] = replaced
        guarded["mode"] = mode
        guarded["modelUsed"] = model_used
        guarded["totalTokens"] = total_tokens
        guarded["serverLatencyMs"] = round((time.perf_counter() - started) * 1000, 2)
        return guarded

    def _write_sse_event(self, event_name: str, data: Any) -> None:
        body = data if isinstance(data, str) else json.dumps(data, ensure_ascii=False)
        frame = f"event: {event_name}\ndata: {body}\n\n".encode("utf-8")
        self.wfile.write(frame)
        self.wfile.flush()

    def _handle_lesson_plan(self) -> None:
        if not _check_rate_limit(f"plan:{self._client_key()}"):
            self._send_json(429, {"error": "rate_limit_exceeded"})
            return
        started = time.perf_counter()
        payload, err_code, err_msg = self._read_json()
        if payload is None:
            self._send_json(err_code, {"error": err_msg})
            return

        accept_header = (self.headers.get("Accept") or "").lower()
        wants_stream = _coerce_bool(payload.get("stream"), default=False) or ("text/event-stream" in accept_header)
        if wants_stream:
            self.close_connection = True
            self.send_response(200)
            self._send_cors_headers()
            self.send_header("Content-Type", "text/event-stream; charset=utf-8")
            self.send_header("Cache-Control", "no-cache")
            self.send_header("X-Accel-Buffering", "no")
            self.send_header("Connection", "close")
            self.end_headers()

        def _on_status(status_obj: dict[str, str]) -> None:
            if wants_stream:
                self._write_sse_event("status", status_obj)

        # Deterministic 4-Pass compiler always exists, so the endpoint never returns 500.
        fallback_plan = compile_lesson_plan_offline(payload)
        plan = fallback_plan
        reason = ""
        used_llm = False
        try:
            compiled, reason = compile_lesson_plan_via_gateway(
                payload,
                fallback_plan,
                on_status=_on_status if wants_stream else None,
            )
            if isinstance(compiled, dict):
                plan = compiled
                used_llm = plan.get("source") == "llm"
        except Exception as exc:  # noqa: BLE001 - plan endpoint must degrade, never fail
            reason = f"plan-llm-error:{type(exc).__name__}"

        if wants_stream and not used_llm:
            for pass_info in (
                {"phase": "pass1", "pass": "1/4", "message": "Pass 1/4 · 因果骨架提取（离线确定性引擎）"},
                {"phase": "pass2", "pass": "2/4", "message": "Pass 2/4 · 对抗性陷阱挖掘"},
                {"phase": "pass3", "pass": "3/4", "message": "Pass 3/4 · 可运行节点 IR 合成"},
                {"phase": "pass4", "pass": "4/4", "message": "Pass 4/4 · 静态门禁体检通过"},
            ):
                _on_status(pass_info)

        plan["schemaVersion"] = LESSON_PLAN_SCHEMA_VERSION
        plan["compiler_version"] = ADVERSARIAL_COMPILER_VERSION
        plan["degraded"] = not used_llm
        plan["modelUsed"] = "scripted-plan" if not used_llm else "llm-compiler-4pass"
        plan["serverLatencyMs"] = round((time.perf_counter() - started) * 1000, 2)
        if reason:
            plan["fallbackReason"] = reason

        if wants_stream:
            try:
                self._write_sse_event("plan", plan)
                self._write_sse_event("done", "[DONE]")
            except (BrokenPipeError, ConnectionResetError, OSError):
                return
            return
        self._send_json(200, plan)

    def _handle_lesson_turn(self) -> None:
        if not _check_rate_limit(f"turn:{self._client_key()}"):
            self._send_json(429, {"error": "rate_limit_exceeded"})
            return
        started = time.perf_counter()
        payload, err_code, err_msg = self._read_json()
        if payload is None:
            self._send_json(err_code, {"error": err_msg})
            return

        accept_header = (self.headers.get("Accept") or "").lower()
        wants_stream = _coerce_bool(payload.get("stream"), default=False) or ("text/event-stream" in accept_header)
        if not wants_stream:
            enriched_payload, tier_trace = _prepare_three_tier_payload(payload)
            gateway_turn, reason = call_model_gateway(enriched_payload)
            guarded = self._finalize_lesson_turn(
                payload=enriched_payload,
                gateway_turn=gateway_turn,
                reason=reason,
                started=started,
            )
            guarded["fastFilterAction"] = tier_trace["fastFilterAction"]
            guarded["totalTokens"] = int(guarded.get("totalTokens") or 0) + int(tier_trace.get("judgeTokens") or 0)
            self._send_json(200, guarded)
            return

        self.close_connection = True
        self.send_response(200)
        self._send_cors_headers()
        self.send_header("Content-Type", "text/event-stream; charset=utf-8")
        self.send_header("Cache-Control", "no-cache")
        self.send_header("X-Accel-Buffering", "no")
        self.send_header("Connection", "close")
        self.end_headers()

        emitted_chunks: list[str] = []

        def _on_delta(chunk: str) -> None:
            emitted_chunks.append(chunk)
            self._write_sse_event("delta", {"delta": chunk})

        def _on_status(status_obj: dict[str, str]) -> None:
            self._write_sse_event("status", status_obj)

        try:
            enriched_payload, tier_trace = _prepare_three_tier_payload(payload, on_status=_on_status)
            gateway_turn, reason, meta = call_model_gateway_stream(enriched_payload, _on_delta)
            streamed_speech = str(meta.get("streamed_speech") or "".join(emitted_chunks))
            stream_leak_detected = bool(meta.get("stream_leak_detected"))
            guarded = self._finalize_lesson_turn(
                payload=enriched_payload,
                gateway_turn=gateway_turn,
                reason=reason,
                started=started,
                streamed_speech=streamed_speech,
                stream_leak_detected=stream_leak_detected,
            )
            guarded["fastFilterAction"] = tier_trace["fastFilterAction"]
            guarded["totalTokens"] = int(guarded.get("totalTokens") or 0) + int(tier_trace.get("judgeTokens") or 0)
            if not emitted_chunks and not stream_leak_detected and guarded["speech"]:
                self._write_sse_event("delta", {"delta": guarded["speech"]})
            self._write_sse_event("turn", guarded)
            self._write_sse_event("done", "[DONE]")
        except (BrokenPipeError, ConnectionResetError, OSError):
            return

    def _handle_state_sync_post(self) -> None:
        if not _check_rate_limit(f"state:{self._client_key()}"):
            self._send_json(429, {"error": "rate_limit_exceeded"})
            return
        payload, err_code, err_msg = self._read_json()
        if payload is None:
            self._send_json(err_code, {"error": err_msg})
            return

        expected_raw = payload.get("expected_version")
        expected_version: int | None = None
        if expected_raw is not None:
            if isinstance(expected_raw, bool):
                self._send_json(400, {"error": "invalid_expected_version"})
                return
            try:
                expected_version = int(expected_raw)
            except (TypeError, ValueError):
                self._send_json(400, {"error": "invalid_expected_version"})
                return

        state_raw = payload.get("state")
        if state_raw is None:
            state_obj: dict[str, Any] = {}
        elif isinstance(state_raw, dict):
            state_obj = state_raw
        else:
            self._send_json(400, {"error": "state_object_required"})
            return

        user_id = sanitize_user_id(payload.get("user_id") or "default")
        with _lock_for_user(user_id):
            path = STATE_DIR / f"{user_id}.json"
            prev, ok = self._read_state_record(path)
            if not ok:
                self._send_json(500, {"error": "corrupted_state_record"})
                return
            try:
                current_version = int((prev or {}).get("version") or 0)
            except (TypeError, ValueError):
                self._send_json(500, {"error": "corrupted_state_record"})
                return
            if expected_version is not None and expected_version != current_version:
                self._send_json(409, {"error": "version_conflict", "current_version": current_version})
                return
            record = {
                "user_id": user_id,
                "version": current_version + 1,
                "is_deleted": False,
                "deleted_at": None,
                "updated_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
                "state": state_obj,
            }
            _atomic_write_json(path, record)
        self._send_json(200, {"status": "synced", "user_id": user_id, "version": record["version"]})

    def _handle_tts_speech(self) -> None:
        if not _check_rate_limit(f"tts:{self._client_key()}"):
            self._send_json(429, {"error": "rate_limit_exceeded"})
            return
        payload, err_code, err_msg = self._read_json()
        if payload is None:
            self._send_json(err_code, {"error": err_msg})
            return
        upstream = os.environ.get("CLOUD_TTS_URL", "").strip()
        if not upstream:
            self._send_json(503, {"error": "cloud_tts_not_configured", "hint": "Set CLOUD_TTS_URL or use local Breeze MLX fallback"})
            return
        if not _is_safe_upstream_url(upstream):
            self._send_json(400, {"error": "unsafe_upstream_url"})
            return

        headers = {"Content-Type": "application/json"}
        tts_key = os.environ.get("CLOUD_TTS_API_KEY", "").strip()
        if tts_key:
            headers["Authorization"] = f"Bearer {tts_key}"
        req = urllib.request.Request(
            upstream,
            data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
            headers=headers,
            method="POST",
        )
        try:
            with _SAFE_OPENER.open(req, timeout=15.0) as resp:
                audio = resp.read(MAX_TTS_BYTES + 1)
                upstream_type = (resp.headers.get("Content-Type") or "audio/wav").split(";")[0].strip()
            if len(audio) > MAX_TTS_BYTES:
                self._send_json(502, {"error": "cloud_tts_response_too_large"})
                return
            content_type = upstream_type if upstream_type.startswith("audio/") else "audio/wav"
            self.send_response(200)
            self._send_cors_headers()
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(audio)))
            self.end_headers()
            self.wfile.write(audio)
        except (urllib.error.URLError, TimeoutError, OSError):
            self._send_json(502, {"error": "cloud_tts_upstream_unavailable"})

    def _handle_local_tts_start(self) -> None:
        if not _check_rate_limit(f"tts-start:{self._client_key()}"):
            self._send_json(429, {"error": "rate_limit_exceeded"})
            return
        payload, err_code, err_msg = self._read_json()
        if payload is None:
            self._send_json(err_code, {"error": err_msg})
            return
        tts_url = str(payload.get("url") or os.environ.get("BREEZE_URL") or "http://127.0.0.1:8080").strip()
        status_code, body = _start_local_tts_service(tts_url)
        self._send_json(status_code, body)

    def _handle_asr_transcribe(self) -> None:
        if not _check_rate_limit(f"asr:{self._client_key()}"):
            self._send_json(429, {"error": "rate_limit_exceeded"})
            return
        payload, err_code, err_msg = self._read_json(max_bytes=MAX_ASR_BODY_BYTES)
        if payload is None:
            self._send_json(err_code, {"error": err_msg})
            return

        raw_b64 = str(payload.get("audio_base64") or "").strip()
        if not raw_b64:
            self._send_json(400, {"error": "audio_required"})
            return
        if raw_b64.startswith("data:") and "," in raw_b64:
            raw_b64 = raw_b64.split(",", 1)[1].strip()
        try:
            audio_bytes = base64.b64decode(raw_b64, validate=True)
        except (ValueError, binascii.Error):
            self._send_json(400, {"error": "invalid_audio_base64"})
            return
        if not audio_bytes:
            self._send_json(400, {"error": "empty_audio"})
            return
        if len(audio_bytes) > MAX_ASR_AUDIO_BYTES:
            self._send_json(413, {"error": "audio_too_large"})
            return

        mime_type = str(payload.get("mime_type") or "audio/wav").split(";")[0].strip().lower() or "audio/wav"
        ext = _audio_ext_for_mime(mime_type)
        lang_raw = str(payload.get("language") or "auto").strip().lower()
        lang = "zh" if lang_raw.startswith("zh") else ("en" if lang_raw.startswith("en") else "auto")

        payload_asr_url = str(payload.get("asr_url") or "").strip()
        target_url = str(
            payload_asr_url
            or os.environ.get("ASR_API_URL")
            or os.environ.get("WHISPER_API_URL")
            or ""
        ).strip()
        if target_url:
            srv_port = self.server.server_address[1] if hasattr(self, "server") and self.server else None
            if not _is_safe_asr_url(target_url, from_env=not bool(payload_asr_url), server_port=srv_port):
                self._send_json(400, {"error": "unsafe_upstream_url"})
                return
            asr_model = str(payload.get("asr_model") or os.environ.get("ASR_MODEL") or "whisper-1").strip() or "whisper-1"
            asr_key = str(
                payload.get("asr_api_key")
                or self.headers.get("X-ASR-API-Key")
                or os.environ.get("ASR_API_KEY")
                or ""
            ).strip()
            fields = {"model": asr_model}
            if lang in {"zh", "en"}:
                fields["language"] = lang
            body, content_type = _build_multipart_form(fields, "file", f"speech{ext}", audio_bytes, mime_type)
            headers = {"Content-Type": content_type, "Accept": "application/json"}
            if asr_key:
                headers["Authorization"] = f"Bearer {asr_key}"
            req = urllib.request.Request(target_url, data=body, headers=headers, method="POST")
            try:
                with _SAFE_OPENER.open(req, timeout=25.0) as resp:
                    raw_resp = resp.read(MAX_UPSTREAM_JSON_BYTES)
                text_val = _extract_asr_text(raw_resp)
                self._send_json(200, {"text": text_val, "engine": "http", "language": lang, "model": asr_model})
                return
            except urllib.error.HTTPError as exc:
                detail = ""
                try:
                    detail = exc.read(512).decode("utf-8", errors="ignore")
                except Exception:
                    pass
                self._send_json(502, {"error": "asr_upstream_error", "status": exc.code, "detail": detail})
                return
            except (urllib.error.URLError, TimeoutError, OSError, UnicodeDecodeError, json.JSONDecodeError):
                self._send_json(502, {"error": "asr_upstream_unavailable"})
                return

        cli_text, cli_engine, cli_err = _transcribe_via_local_cli(audio_bytes, ext, lang)
        if cli_engine is not None:
            if cli_err:
                self._send_json(502, {"error": "asr_cli_failed", "engine": cli_engine, "detail": cli_err})
                return
            self._send_json(200, {"text": cli_text, "engine": cli_engine, "language": lang})
            return

        self._send_json(503, {
            "error": "asr_not_configured",
            "message": "未检测到本地 Whisper/SenseVoice 引擎，也未配置 ASR 端点。可在设置中填写本地 Whisper Server (如 http://127.0.0.1:8082/v1/audio/transcriptions) 或兼容云端转写端点。",
            "detected_backends": _detect_local_asr_backends(),
        })

    def do_DELETE(self) -> None:
        parsed = urlparse(self.path)
        if not self._check_auth():
            self._send_json(401, {"error": "unauthorized"})
            return
        if parsed.path == "/v1/state/sync":
            if not _check_rate_limit(f"state:{self._client_key()}"):
                self._send_json(429, {"error": "rate_limit_exceeded"})
                return
            qs = parse_qs(parsed.query)
            user_id = sanitize_user_id((qs.get("user_id") or ["default"])[0])
            with _lock_for_user(user_id):
                path = STATE_DIR / f"{user_id}.json"
                prev, ok = self._read_state_record(path)
                if not ok:
                    self._send_json(500, {"error": "corrupted_state_record"})
                    return
                if prev is None:
                    self._send_json(200, {"status": "deleted", "user_id": user_id, "existed": False, "logical": True})
                    return
                existed = not bool(prev.get("is_deleted"))
                try:
                    prev_version = int(prev.get("version") or 0)
                except (TypeError, ValueError):
                    prev_version = 0
                record = {
                    "user_id": user_id,
                    "version": prev_version + 1,
                    "is_deleted": True,
                    "deleted_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
                    "updated_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
                    "state": {},
                }
                _atomic_write_json(path, record)
                self._send_json(200, {"status": "deleted", "user_id": user_id, "existed": existed, "logical": True})
            return
        self._send_json(404, {"error": "not_found"})

    def _handle_voice_model_manifest(self) -> None:
        model_dir = _resolve_voice_model_dir()
        if model_dir is None:
            self._send_json(404, {"error": "voice_model_not_hosted"})
            return
        files: list[dict[str, Any]] = []
        total_bytes = 0
        for p in sorted(model_dir.rglob("*")):
            if not p.is_file():
                continue
            rel = p.relative_to(model_dir).as_posix()
            if rel.startswith("."):
                continue
            try:
                sz = p.stat().st_size
            except OSError:
                continue
            files.append({"path": rel, "size": sz})
            total_bytes += sz
        self._send_json(200, {
            "repo": BREEZE_MODEL_REPO,
            "revision": model_dir.name if model_dir.parent.name == "snapshots" else BREEZE_MODEL_REVISION,
            "total_bytes": total_bytes,
            "files": files,
        })

    def _handle_voice_model_file(self, raw_rel: str) -> None:
        model_dir = _resolve_voice_model_dir()
        if model_dir is None:
            self._send_json(404, {"error": "voice_model_not_hosted"})
            return
        target = _safe_resolve_model_file(model_dir, raw_rel)
        if target is None or not target.is_file():
            self._send_json(404, {"error": "model_file_not_found"})
            return
        try:
            file_size = target.stat().st_size
        except OSError:
            self._send_json(500, {"error": "model_file_stat_failed"})
            return

        range_header = self.headers.get("Range", "").strip()
        start = 0
        end = file_size - 1
        status_code = 200

        if range_header.startswith("bytes=") and file_size > 0:
            spec = range_header[len("bytes="):].strip()
            parts = spec.split("-", 1)
            if len(parts) == 2:
                try:
                    if parts[0]:
                        start = int(parts[0])
                        end = int(parts[1]) if parts[1] else file_size - 1
                    elif parts[1]:
                        suffix = int(parts[1])
                        start = max(0, file_size - suffix)
                        end = file_size - 1
                except ValueError:
                    self._send_json(416, {"error": "invalid_range"})
                    return
                if start < 0 or end >= file_size or start > end:
                    self._send_json(416, {"error": "range_not_satisfiable"})
                    return
                status_code = 206

        remaining = (end - start + 1) if file_size > 0 else 0
        self.send_response(status_code)
        self._send_cors_headers()
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(remaining))
        if status_code == 206:
            self.send_header("Content-Range", f"bytes {start}-{end}/{file_size}")
        self.end_headers()

        if remaining == 0:
            return

        try:
            with target.open("rb") as f:
                f.seek(start)
                while remaining > 0:
                    chunk = f.read(min(MODEL_STREAM_CHUNK_BYTES, remaining))
                    if not chunk:
                        break
                    self.wfile.write(chunk)
                    remaining -= len(chunk)
        except (BrokenPipeError, ConnectionResetError, OSError):
            return


def _resolve_voice_model_dir() -> Path | None:
    """Locate hosted Breeze-TTS-2-mlx-8bit snapshot directory for server distribution."""
    explicit = os.environ.get("TUTOR_VOICE_MODEL_DIR", "").strip()
    candidates: list[Path] = []
    if explicit:
        candidates.append(Path(explicit).expanduser())
    repo_snapshots = (
        Path(__file__).resolve().parents[1]
        / "BreezeMLX/cache/hub/models--mlx-community--Breeze-TTS-2-mlx-8bit/snapshots"
    )
    if repo_snapshots.is_dir():
        candidates.extend(sorted((p for p in repo_snapshots.iterdir() if p.is_dir()), reverse=True))
    app_support_snapshots = (
        Path.home()
        / "Library/Application Support/同桌老师/VoiceModels/BreezeMLX/hub/models--mlx-community--Breeze-TTS-2-mlx-8bit/snapshots"
    )
    if app_support_snapshots.is_dir():
        candidates.extend(sorted((p for p in app_support_snapshots.iterdir() if p.is_dir()), reverse=True))

    for cand in candidates:
        if (cand / "model.safetensors").is_file() and (cand / "config.json").is_file():
            return cand
    return None


def _safe_resolve_model_file(model_dir: Path, raw_rel: str) -> Path | None:
    """Resolve relative model path safely, preventing directory traversal while allowing HF blob symlinks."""
    clean = raw_rel.strip().lstrip("/")
    if not clean or "\\" in clean or "\x00" in clean:
        return None
    parts = [p for p in clean.split("/") if p != ""]
    if not parts or any(part in (".", "..") or part.startswith(".") for part in parts):
        return None
    candidate = model_dir.joinpath(*parts)
    try:
        resolved = candidate.resolve(strict=True)
    except OSError:
        return None
    allowed_root = (model_dir.parent.parent if model_dir.parent.name == "snapshots" else model_dir).resolve()
    try:
        if resolved.is_relative_to(allowed_root):
            return resolved
    except AttributeError:
        if str(resolved).startswith(str(allowed_root) + os.sep) or resolved == allowed_root:
            return resolved
    return None


def _normalize_local_tts_origin(tts_url: str) -> tuple[str, str, int] | None:
    """Validate and normalize a loopback Breeze TTS URL into (origin, host, port)."""
    raw = (tts_url or "").strip() or "http://127.0.0.1:8080"
    if "://" not in raw:
        raw = f"http://{raw}"
    try:
        parsed = urlparse(raw)
    except ValueError:
        return None
    if parsed.scheme not in {"http", "https"}:
        return None
    host = (parsed.hostname or "").strip().lower()
    if host not in {"127.0.0.1", "localhost", "::1"}:
        return None
    port = parsed.port or (443 if parsed.scheme == "https" else 8080)
    netloc_host = "[::1]" if host == "::1" else host
    return f"{parsed.scheme}://{netloc_host}:{port}", host, port


def _find_win_breeze_assets(
    root: Path,
    env: dict[str, str] | None = None,
    *,
    min_gguf_bytes: int = 1_000_000_000,
) -> dict[str, Path | None]:
    """Locate Windows Breeze-TTS-2.cpp runtime executable and GGUF weights across standard dirs."""
    source_env = os.environ if env is None else env
    local_app = (source_env.get("LOCALAPPDATA") or "").strip()
    appdata_root = (
        Path(local_app) / "oneByone" / "BreezeWin"
        if local_app
        else Path.home() / "AppData" / "Local" / "oneByone" / "BreezeWin"
    )
    candidate_roots: list[Path] = []
    explicit_home = (source_env.get("BREEZE_WIN_HOME") or "").strip()
    if explicit_home:
        candidate_roots.append(Path(explicit_home).expanduser())
    candidate_roots.extend([root / "work/BreezeWin", appdata_root])

    server_bin: Path | None = None
    explicit_bin = (source_env.get("BREEZE_SERVER_BIN") or "").strip()
    if explicit_bin:
        cand = Path(explicit_bin).expanduser()
        if cand.is_file():
            server_bin = cand
    if server_bin is None:
        for cand_root in candidate_roots:
            rt_dir = cand_root / "runtime"
            if not rt_dir.is_dir():
                continue
            for name in ("breeze-server.exe", "breeze-server"):
                matches = sorted(rt_dir.rglob(name), key=lambda p: len(p.parts))
                for m in matches:
                    if m.is_file():
                        server_bin = m
                        break
                if server_bin is not None:
                    break
            if server_bin is not None:
                break
    if server_bin is None:
        for name in ("breeze-server.exe", "breeze-server"):
            which_bin = shutil.which(name)
            if which_bin:
                server_bin = Path(which_bin)
                break

    model_path: Path | None = None
    explicit_model = (source_env.get("BREEZE_MODEL") or "").strip()
    if explicit_model:
        cand = Path(explicit_model).expanduser()
        if cand.is_file():
            model_path = cand
    if model_path is None:
        search_dirs: list[Path] = []
        explicit_cache = (source_env.get("BREEZE_WIN_CACHE") or "").strip()
        if explicit_cache:
            search_dirs.append(Path(explicit_cache).expanduser())
        for cand_root in candidate_roots:
            search_dirs.append(cand_root / "cache")
        search_dirs.append(root / "work/BreezeWin/bin")
        for s_dir in search_dirs:
            if not s_dir.is_dir():
                continue
            for gguf in sorted(s_dir.rglob("*.gguf"), key=lambda p: len(p.parts)):
                try:
                    if gguf.is_file() and gguf.stat().st_size >= min_gguf_bytes:
                        model_path = gguf
                        break
                except OSError:
                    continue
            if model_path is not None:
                break

    return {"server_bin": server_bin, "model_path": model_path}


def _local_tts_launcher_info() -> dict[str, Any]:
    """Check whether local Breeze TTS launcher scripts and weights exist on this host."""
    root = _repo_root()
    if sys.platform == "darwin":
        venv_python = root / "work/gust-breeze-tts-2-mlx-server/.venv/bin/python"
        launcher = root / "work/BreezeMLX/bin/launch_server.py"
        model_installed = _resolve_voice_model_dir() is not None
        return {
            "platform": "darwin",
            "launcher_available": venv_python.is_file() and launcher.is_file(),
            "model_installed": model_installed,
            "venv_python": venv_python,
            "launcher_path": launcher,
        }
    if sys.platform == "win32":
        start_ps1 = root / "work/BreezeWin/start.ps1"
        assets = _find_win_breeze_assets(root)
        runtime_installed = assets["server_bin"] is not None
        return {
            "platform": "win32",
            "launcher_available": start_ps1.is_file() and runtime_installed,
            "runtime_installed": runtime_installed,
            "model_installed": assets["model_path"] is not None,
            "launcher_path": start_ps1,
            "server_bin": assets["server_bin"],
            "model_path": assets["model_path"],
        }
    return {
        "platform": sys.platform,
        "launcher_available": False,
        "model_installed": False,
    }


def _probe_local_tts_health(tts_url: str = "http://127.0.0.1:8080", timeout: float = 0.6) -> dict[str, Any]:
    """Probe local Breeze 8080 health endpoint without hitting external hosts."""
    info = _local_tts_launcher_info()
    norm = _normalize_local_tts_origin(tts_url)
    if norm is None:
        return {
            "online": False,
            "status": "invalid_url",
            "url": tts_url,
            "sample_rate": 24000,
            "ws_port": 0,
            "launcher_available": info["launcher_available"],
            "model_installed": info["model_installed"],
            "platform": info["platform"],
        }
    origin, _host, _port = norm
    req = urllib.request.Request(f"{origin}/health", method="GET", headers={"Accept": "application/json"})
    try:
        with _SAFE_OPENER.open(req, timeout=timeout) as resp:
            data = json.loads(resp.read(16_384).decode("utf-8"))
        status_val = str(data.get("status") or "ok") if isinstance(data, dict) else "ok"
        return {
            "online": resp.status == 200 and status_val == "ok",
            "status": status_val,
            "url": origin,
            "sample_rate": int(data.get("sample_rate") or 24000) if isinstance(data, dict) else 24000,
            "ws_port": int(data.get("ws_port") or 0) if isinstance(data, dict) else 0,
            "launcher_available": info["launcher_available"],
            "model_installed": info["model_installed"],
            "platform": info["platform"],
        }
    except urllib.error.HTTPError as exc:
        body = ""
        try:
            body = exc.read(4096).decode("utf-8", errors="ignore")
        except Exception:
            pass
        status_str = "loading" if exc.code == 503 and "loading" in body.lower() else "error"
        return {
            "online": False,
            "status": status_str,
            "url": origin,
            "sample_rate": 24000,
            "ws_port": 0,
            "launcher_available": info["launcher_available"],
            "model_installed": info["model_installed"],
            "platform": info["platform"],
        }
    except (urllib.error.URLError, TimeoutError, OSError, json.JSONDecodeError, ValueError):
        return {
            "online": False,
            "status": "offline",
            "url": origin,
            "sample_rate": 24000,
            "ws_port": 0,
            "launcher_available": info["launcher_available"],
            "model_installed": info["model_installed"],
            "platform": info["platform"],
        }


def _start_local_tts_service(tts_url: str = "http://127.0.0.1:8080") -> tuple[int, dict[str, Any]]:
    """Start local Breeze TTS service in background if installed and not already running."""
    global _LOCAL_TTS_PROC
    norm = _normalize_local_tts_origin(tts_url)
    if norm is None:
        return 400, {"error": "invalid_local_tts_url", "message": "仅支持本机 loopback 地址 (127.0.0.1 / localhost)"}
    origin, host, port = norm

    probe = _probe_local_tts_health(origin, timeout=0.5)
    if probe["online"]:
        return 200, {**probe, "status": "already_running", "health_url": f"{origin}/health"}
    if probe["status"] == "loading":
        return 202, {**probe, "status": "starting", "health_url": f"{origin}/health"}

    with _LOCAL_TTS_LOCK:
        if _LOCAL_TTS_PROC is not None and _LOCAL_TTS_PROC.poll() is None:
            return 202, {
                "status": "starting",
                "pid": _LOCAL_TTS_PROC.pid,
                "url": origin,
                "health_url": f"{origin}/health",
                "launcher_available": probe["launcher_available"],
                "model_installed": probe["model_installed"],
            }

        info = _local_tts_launcher_info()
        if not info["launcher_available"] or not info["model_installed"]:
            return 400, {
                "error": "local_tts_not_installed",
                "message": "本机尚未就绪 Breeze 运行环境或 4.3GB 模型权重，请先运行下载脚本。",
                "launcher_available": info["launcher_available"],
                "model_installed": info["model_installed"],
                "platform": info["platform"],
            }

        root = _repo_root()
        log_path = Path(tempfile.gettempdir()) / "breeze-mlx-server.log"
        if info["platform"] == "darwin":
            server_dir = root / "work/gust-breeze-tts-2-mlx-server"
            env = os.environ.copy()
            env.setdefault("HF_HOME", str(root / "work/BreezeMLX/cache"))
            env.setdefault("BREEZE_MLX_CACHE_GB", "1")
            env.setdefault("BREEZE_MLX_COMPILE", "1")
            env.setdefault("BREEZE_MLX_FAST_FIRST", "6")
            env["BREEZE_HOST"] = "127.0.0.1" if host == "localhost" else host
            env["BREEZE_PORT"] = str(port)
            cmd = [str(info["venv_python"]), str(info["launcher_path"])]
            cwd = server_dir
        else:
            env = os.environ.copy()
            env["BREEZE_HOST"] = "127.0.0.1" if host == "localhost" else host
            env["BREEZE_PORT"] = str(port)
            cmd = ["powershell", "-ExecutionPolicy", "Bypass", "-File", str(info["launcher_path"])]
            cwd = root

        try:
            with log_path.open("ab") as log_fp:
                proc = subprocess.Popen(
                    cmd,
                    cwd=str(cwd),
                    env=env,
                    stdin=subprocess.DEVNULL,
                    stdout=log_fp,
                    stderr=log_fp,
                    start_new_session=True,
                )
        except OSError as exc:
            return 500, {"error": "local_tts_spawn_failed", "message": str(exc)}

        _LOCAL_TTS_PROC = proc
        time.sleep(0.25)
        exit_code = proc.poll()
        if exit_code is not None and exit_code != 0:
            tail = ""
            try:
                tail = log_path.read_text(encoding="utf-8", errors="ignore")[-400:]
            except OSError:
                pass
            return 500, {
                "error": "local_tts_start_failed",
                "exit_code": exit_code,
                "log_path": str(log_path),
                "detail": tail,
            }

        return 202, {
            "status": "starting",
            "pid": proc.pid,
            "url": origin,
            "log_path": str(log_path),
            "health_url": f"{origin}/health",
            "launcher_available": True,
            "model_installed": True,
        }


def _detect_local_asr_backends() -> list[str]:
    """List available ASR backends (configured HTTP endpoint or local Whisper CLIs)."""
    backends: list[str] = []
    if os.environ.get("ASR_API_URL", "").strip() or os.environ.get("WHISPER_API_URL", "").strip():
        backends.append("http_endpoint")
    for binary in ("mlx_whisper", "whisper", "whisper-cli"):
        if shutil.which(binary):
            backends.append(binary)
    return backends


def _audio_ext_for_mime(mime_type: str) -> str:
    return {
        "audio/wav": ".wav",
        "audio/x-wav": ".wav",
        "audio/wave": ".wav",
        "audio/webm": ".webm",
        "audio/ogg": ".ogg",
        "audio/mpeg": ".mp3",
        "audio/mp3": ".mp3",
        "audio/mp4": ".m4a",
        "audio/m4a": ".m4a",
    }.get(mime_type, ".wav")


def _build_multipart_form(
    fields: dict[str, str],
    file_field: str,
    filename: str,
    file_bytes: bytes,
    content_type: str,
) -> tuple[bytes, str]:
    """Construct a multipart/form-data payload using Python stdlib only."""
    boundary = f"----onebyone-{uuid.uuid4().hex}"
    chunks: list[bytes] = []
    for k, v in fields.items():
        chunks.append(
            f'--{boundary}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n{v}\r\n'.encode("utf-8")
        )
    chunks.append(
        (
            f'--{boundary}\r\nContent-Disposition: form-data; name="{file_field}"; '
            f'filename="{filename}"\r\nContent-Type: {content_type}\r\n\r\n'
        ).encode("utf-8")
    )
    chunks.append(file_bytes)
    chunks.append(f"\r\n--{boundary}--\r\n".encode("utf-8"))
    return b"".join(chunks), f"multipart/form-data; boundary={boundary}"


def _extract_asr_text(raw_bytes: bytes) -> str:
    """Extract transcript text from JSON or plain-text ASR response."""
    decoded = raw_bytes.decode("utf-8", errors="replace").strip()
    if not decoded:
        return ""
    if decoded.startswith("{"):
        parsed = json.loads(decoded)
        if isinstance(parsed, dict):
            return str(parsed.get("text") or parsed.get("transcript") or "").strip()
    return decoded


def _transcribe_via_local_cli(audio_bytes: bytes, ext: str, lang: str) -> tuple[str, str | None, str | None]:
    """Attempt transcription via locally installed Whisper CLIs."""
    cli = next((b for b in ("mlx_whisper", "whisper", "whisper-cli") if shutil.which(b)), None)
    if cli is None:
        return "", None, None

    with tempfile.TemporaryDirectory() as tmp_dir:
        tmp_path = Path(tmp_dir)
        audio_path = tmp_path / f"input{ext}"
        audio_path.write_bytes(audio_bytes)
        if cli in {"mlx_whisper", "whisper"}:
            fmt_flag = "--output-format" if cli == "mlx_whisper" else "--output_format"
            dir_flag = "--output-dir" if cli == "mlx_whisper" else "--output_dir"
            cmd = [cli, str(audio_path), fmt_flag, "txt", dir_flag, str(tmp_path)]
            if lang in {"zh", "en"}:
                cmd.extend(["--language", lang])
            try:
                proc = subprocess.run(cmd, capture_output=True, text=True, timeout=30, check=False)
            except (OSError, subprocess.TimeoutExpired) as exc:
                return "", cli, str(exc)
            if proc.returncode != 0:
                return "", cli, (proc.stderr or proc.stdout or f"exit {proc.returncode}")[-300:]
            txt_file = tmp_path / f"{audio_path.stem}.txt"
            text_out = txt_file.read_text(encoding="utf-8", errors="ignore").strip() if txt_file.is_file() else proc.stdout.strip()
            return text_out, cli, None

        cmd = [cli, "-f", str(audio_path), "-nt"]
        cpp_model = os.environ.get("WHISPER_CPP_MODEL", "").strip()
        if cpp_model:
            cmd.extend(["-m", cpp_model])
        cmd.extend(["-l", lang if lang in {"zh", "en"} else "auto"])
        try:
            proc = subprocess.run(cmd, capture_output=True, text=True, timeout=30, check=False)
        except (OSError, subprocess.TimeoutExpired) as exc:
            return "", cli, str(exc)
        if proc.returncode != 0:
            return "", cli, (proc.stderr or proc.stdout or f"exit {proc.returncode}")[-300:]
        return proc.stdout.strip(), cli, None


def main() -> None:
    host = os.environ.get("TUTOR_HOST", "127.0.0.1")
    port = int(os.environ.get("TUTOR_PORT", "8787"))
    server = ThreadingHTTPServer((host, port), TutorBackendHandler)
    print(f"oneByone TutorBackend listening on http://{host}:{port}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
