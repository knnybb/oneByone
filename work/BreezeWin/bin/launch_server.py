#!/usr/bin/env python3
"""Launch the local Windows Breeze-TTS-2.cpp inference server with dynamic asset resolution."""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

PREFERRED_GGUF_NAMES: tuple[str, ...] = (
    "breeze-tts-2-q8_0.gguf",
    "breeze-tts-2-q6_k.gguf",
    "breeze-tts-2-q4_k.gguf",
    "breeze-tts-2-f16.gguf",
    "breeze-tts-2-q8_0-dd4.gguf",
    "breeze-tts-2-q8_0-dd2.gguf",
    "breeze-tts-2-q4_k-dd2.gguf",
)

MIN_GGUF_BYTES = 1_000_000_000


def _breeze_win_root() -> Path:
    return Path(__file__).resolve().parents[1]


def default_local_appdata_dir(env: dict[str, str] | None = None) -> Path:
    source_env = os.environ if env is None else env
    local_app = (source_env.get("LOCALAPPDATA") or "").strip()
    if local_app:
        return Path(local_app) / "oneByone" / "BreezeWin"
    return Path.home() / "AppData" / "Local" / "oneByone" / "BreezeWin"


def _candidate_roots(
    *,
    repo_breeze_win: Path | None = None,
    appdata_root: Path | None = None,
    env: dict[str, str] | None = None,
) -> list[Path]:
    source_env = os.environ if env is None else env
    base = repo_breeze_win or _breeze_win_root()
    app = appdata_root or default_local_appdata_dir(source_env)
    roots: list[Path] = []
    explicit_home = (source_env.get("BREEZE_WIN_HOME") or "").strip()
    if explicit_home:
        roots.append(Path(explicit_home).expanduser())
    roots.extend([base, app])
    deduped: list[Path] = []
    seen: set[str] = set()
    for root in roots:
        key = str(root)
        if key not in seen:
            seen.add(key)
            deduped.append(root)
    return deduped


def resolve_server_binary(
    *,
    repo_breeze_win: Path | None = None,
    appdata_root: Path | None = None,
    env: dict[str, str] | None = None,
) -> Path | None:
    source_env = os.environ if env is None else env
    explicit = (source_env.get("BREEZE_SERVER_BIN") or "").strip()
    if explicit:
        candidate = Path(explicit).expanduser()
        if candidate.is_file():
            return candidate

    names = ("breeze-server.exe", "breeze-server")
    for root in _candidate_roots(repo_breeze_win=repo_breeze_win, appdata_root=appdata_root, env=source_env):
        runtime_dir = root / "runtime"
        if not runtime_dir.is_dir():
            continue
        for name in names:
            direct = runtime_dir / name
            if direct.is_file():
                return direct
        for name in names:
            matches = sorted(runtime_dir.rglob(name), key=lambda p: len(p.parts))
            for match in matches:
                if match.is_file():
                    return match

    for name in names:
        which = shutil.which(name)
        if which:
            return Path(which)
    return None


def _is_usable_gguf(path: Path, *, min_bytes: int = MIN_GGUF_BYTES) -> bool:
    try:
        return path.is_file() and path.stat().st_size >= min_bytes
    except OSError:
        return False


def resolve_model_path(
    *,
    repo_breeze_win: Path | None = None,
    appdata_root: Path | None = None,
    env: dict[str, str] | None = None,
    min_bytes: int = MIN_GGUF_BYTES,
) -> Path | None:
    source_env = os.environ if env is None else env
    explicit = (source_env.get("BREEZE_MODEL") or "").strip()
    if explicit:
        candidate = Path(explicit).expanduser()
        if candidate.is_file():
            return candidate

    search_dirs: list[Path] = []
    explicit_cache = (source_env.get("BREEZE_WIN_CACHE") or "").strip()
    if explicit_cache:
        search_dirs.append(Path(explicit_cache).expanduser())
    for root in _candidate_roots(repo_breeze_win=repo_breeze_win, appdata_root=appdata_root, env=source_env):
        search_dirs.append(root / "cache")

    for cache_dir in search_dirs:
        if not cache_dir.is_dir():
            continue
        for filename in PREFERRED_GGUF_NAMES:
            candidate = cache_dir / filename
            if _is_usable_gguf(candidate, min_bytes=min_bytes):
                return candidate
        ggufs = sorted(
            (p for p in cache_dir.rglob("*.gguf") if _is_usable_gguf(p, min_bytes=min_bytes)),
            key=lambda p: p.stat().st_mtime,
            reverse=True,
        )
        if ggufs:
            return ggufs[0]
    return None


def resolve_voices_dir(
    *,
    repo_breeze_win: Path | None = None,
    appdata_root: Path | None = None,
    env: dict[str, str] | None = None,
) -> Path:
    source_env = os.environ if env is None else env
    explicit = (source_env.get("BREEZE_VOICES_DIR") or "").strip()
    if explicit:
        return Path(explicit).expanduser()
    base = repo_breeze_win or _breeze_win_root()
    if (base / "download_model.ps1").is_file():
        return base / "voices"
    app = appdata_root or default_local_appdata_dir(source_env)
    return app / "voices"


def _is_truthy(value: str | None) -> bool:
    return (value or "").strip().lower() in {"1", "true", "yes", "on"}


def build_server_command(
    *,
    server_bin: Path,
    model_path: Path,
    voices_dir: Path,
    env: dict[str, str] | None = None,
) -> list[str]:
    source_env = os.environ if env is None else env
    host = (source_env.get("BREEZE_HOST") or "127.0.0.1").strip() or "127.0.0.1"
    port = (source_env.get("BREEZE_PORT") or "8080").strip() or "8080"
    cors = (source_env.get("BREEZE_CORS") if "BREEZE_CORS" in source_env else "*").strip()

    cmd = [
        str(server_bin),
        str(model_path),
        "--host",
        host,
        "--port",
        port,
        "--voices-dir",
        str(voices_dir),
    ]

    if cors in {"", "*"}:
        cmd.append("--cors")
    elif cors.lower() not in {"off", "none", "0", "false"}:
        cmd.extend(["--cors", cors])

    if _is_truthy(source_env.get("BREEZE_CPU")):
        cmd.append("--cpu")
    if _is_truthy(source_env.get("BREEZE_TE_CPU")):
        cmd.append("--te-cpu")
    if _is_truthy(source_env.get("BREEZE_NO_WARMUP")):
        cmd.append("--no-warmup")
    if _is_truthy(source_env.get("BREEZE_WEBUI")):
        cmd.append("--webui")

    parallel = (source_env.get("BREEZE_PARALLEL") or "").strip()
    if parallel.isdigit() and int(parallel) >= 1:
        cmd.extend(["--parallel", parallel])

    return cmd


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Launch Windows Breeze-TTS-2.cpp server.")
    parser.add_argument("--dry-run", action="store_true", help="Print resolved command JSON and exit.")
    args = parser.parse_args(argv)

    server_bin = resolve_server_binary()
    if server_bin is None:
        print(
            "breeze-server.exe not found. Run: powershell -ExecutionPolicy Bypass -File work\\BreezeWin\\download_model.ps1",
            file=sys.stderr,
        )
        return 1

    model_path = resolve_model_path()
    if model_path is None:
        print(
            "Breeze-TTS-2 GGUF model not found. Run: powershell -ExecutionPolicy Bypass -File work\\BreezeWin\\download_model.ps1",
            file=sys.stderr,
        )
        return 1

    voices_dir = resolve_voices_dir()
    voices_dir.mkdir(parents=True, exist_ok=True)
    cmd = build_server_command(server_bin=server_bin, model_path=model_path, voices_dir=voices_dir)

    if args.dry_run:
        print(
            json.dumps(
                {
                    "server_bin": str(server_bin),
                    "model_path": str(model_path),
                    "voices_dir": str(voices_dir),
                    "command": cmd,
                },
                ensure_ascii=False,
            )
        )
        return 0

    proc = subprocess.run(cmd, cwd=str(server_bin.parent), check=False)
    return int(proc.returncode)


if __name__ == "__main__":
    raise SystemExit(main())
