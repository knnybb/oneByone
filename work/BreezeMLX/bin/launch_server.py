#!/usr/bin/env python3
"""Launch the local Breeze-TTS-2 MLX inference server with dynamic snapshot resolution."""

from __future__ import annotations

import os
import runpy
import sys
from pathlib import Path


def _find_snapshot_in_cache(cache_root: Path) -> str | None:
    repo_dir = cache_root / "hub" / "models--mlx-community--Breeze-TTS-2-mlx-8bit"
    snapshots_dir = repo_dir / "snapshots"
    ref_main = repo_dir / "refs" / "main"
    if ref_main.is_file():
        rev = ref_main.read_text(encoding="utf-8").strip()
        if rev:
            candidate = snapshots_dir / rev
            if (candidate / "model.safetensors").is_file() and (candidate / "config.json").is_file():
                return str(candidate)

    if snapshots_dir.is_dir():
        candidates = sorted(
            (
                p
                for p in snapshots_dir.iterdir()
                if p.is_dir() and (p / "model.safetensors").is_file() and (p / "config.json").is_file()
            ),
            key=lambda p: p.stat().st_mtime,
            reverse=True,
        )
        if candidates:
            return str(candidates[0])
    return None


def resolve_model_arg(cache_root: Path) -> str:
    """Resolve cached Breeze-TTS-2 snapshot path across repo and App Support caches."""
    app_support_root = Path.home() / "Library/Application Support/同桌老师/VoiceModels/BreezeMLX"
    for root_dir in (cache_root, app_support_root):
        found = _find_snapshot_in_cache(root_dir)
        if found:
            return found
    return "mlx-community/Breeze-TTS-2-mlx-8bit"


def main() -> None:
    root = Path(__file__).resolve().parents[3]
    server = root / "work/gust-breeze-tts-2-mlx-server"
    cache_root = Path(os.environ.get("HF_HOME", str(root / "work/BreezeMLX/cache")))
    model_arg = os.environ.get("BREEZE_MODEL") or resolve_model_arg(cache_root)
    host = os.environ.get("BREEZE_HOST", "127.0.0.1")
    port = os.environ.get("BREEZE_PORT", "8080")
    cors = os.environ.get("BREEZE_CORS", "*")

    if not server.is_dir():
        print(f"Breeze server directory not found: {server}", file=sys.stderr)
        sys.exit(1)

    os.chdir(server)
    sys.path.insert(0, str(server))
    os.environ.setdefault("HF_HOME", str(cache_root))
    os.environ.setdefault("BREEZE_MLX_CACHE_GB", "1")
    os.environ.setdefault("BREEZE_MLX_COMPILE", "1")
    os.environ.setdefault("BREEZE_MLX_FAST_FIRST", "6")
    sys.argv = [
        "python",
        model_arg,
        "--host",
        host,
        "--port",
        port,
        f"--cors={cors}",
    ]
    runpy.run_module("breeze_infer.api", run_name="__main__")


if __name__ == "__main__":
    main()
