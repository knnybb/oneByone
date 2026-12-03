#!/usr/bin/env python3
"""Unit tests for Windows Breeze-TTS-2.cpp launcher, scripts, and backend download metadata."""

from __future__ import annotations

import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import threading
import unittest
import urllib.request
from http.server import ThreadingHTTPServer
from pathlib import Path
from unittest import mock

REPO_ROOT = Path(__file__).resolve().parents[2]
BREEZE_WIN_DIR = REPO_ROOT / "work" / "BreezeWin"
LAUNCHER_PATH = BREEZE_WIN_DIR / "bin" / "launch_server.py"
BACKEND_DIR = Path(__file__).resolve().parent
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

import server as backend_server  # noqa: E402


def _load_breeze_win_launcher():
    spec = importlib.util.spec_from_file_location("breeze_win_launch_server", LAUNCHER_PATH)
    assert spec is not None and spec.loader is not None
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class BreezeWinTests(unittest.TestCase):
    def test_scripts_are_pure_ascii_for_windows_cp936_safety(self) -> None:
        script_names = [
            "download_model.ps1",
            "download_model.bat",
            "start.ps1",
            "start.bat",
            "start_tutor_win.ps1",
            "start_tutor_win.bat",
        ]
        for name in script_names:
            path = BREEZE_WIN_DIR / name
            self.assertTrue(path.is_file(), f"Missing script: {path}")
            raw = path.read_bytes()
            try:
                raw.decode("ascii")
            except UnicodeDecodeError as exc:
                self.fail(f"{name} must stay pure ASCII for Windows PowerShell 5.1/cmd safety: {exc}")

    def test_resolve_server_binary_and_preferred_gguf_order(self) -> None:
        launcher = _load_breeze_win_launcher()
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            rt_sub = root / "runtime" / "breeze-tts-2-win"
            cache_dir = root / "cache"
            rt_sub.mkdir(parents=True)
            cache_dir.mkdir(parents=True)

            exe = rt_sub / "breeze-server.exe"
            exe.write_bytes(b"MZ")

            q4 = cache_dir / "breeze-tts-2-q4_k.gguf"
            q8 = cache_dir / "breeze-tts-2-q8_0.gguf"
            tiny = cache_dir / "breeze-tts-2-f16.gguf"
            q4.write_bytes(b"x" * 1024)
            q8.write_bytes(b"x" * 1024)
            tiny.write_bytes(b"incomplete")

            resolved_exe = launcher.resolve_server_binary(
                repo_breeze_win=root,
                appdata_root=root / "appdata",
                env={},
            )
            self.assertEqual(resolved_exe, exe)

            resolved_model = launcher.resolve_model_path(
                repo_breeze_win=root,
                appdata_root=root / "appdata",
                env={},
                min_bytes=512,
            )
            self.assertEqual(resolved_model, q8)

            # Explicit BREEZE_MODEL overrides cache priority
            override_model = launcher.resolve_model_path(
                repo_breeze_win=root,
                appdata_root=root / "appdata",
                env={"BREEZE_MODEL": str(q4)},
                min_bytes=512,
            )
            self.assertEqual(override_model, q4)

    def test_build_server_command_flags_and_cors(self) -> None:
        launcher = _load_breeze_win_launcher()
        exe = Path("C:/oneByone/work/BreezeWin/runtime/breeze-server.exe")
        model = Path("C:/oneByone/work/BreezeWin/cache/breeze-tts-2-q8_0.gguf")
        voices = Path("C:/oneByone/work/BreezeWin/voices")

        cmd_default = launcher.build_server_command(
            server_bin=exe,
            model_path=model,
            voices_dir=voices,
            env={},
        )
        self.assertIn("--cors", cmd_default)
        self.assertNotIn("--cors=*", cmd_default)
        self.assertEqual(cmd_default[0:2], [str(exe), str(model)])

        cmd_cpu = launcher.build_server_command(
            server_bin=exe,
            model_path=model,
            voices_dir=voices,
            env={
                "BREEZE_HOST": "0.0.0.0",
                "BREEZE_PORT": "8090",
                "BREEZE_CORS": "http://127.0.0.1:8787",
                "BREEZE_CPU": "1",
                "BREEZE_TE_CPU": "true",
                "BREEZE_PARALLEL": "2",
                "BREEZE_NO_WARMUP": "1",
            },
        )
        self.assertIn("--host", cmd_cpu)
        self.assertIn("0.0.0.0", cmd_cpu)
        self.assertIn("8090", cmd_cpu)
        self.assertIn("--cpu", cmd_cpu)
        self.assertIn("--te-cpu", cmd_cpu)
        self.assertIn("--no-warmup", cmd_cpu)
        self.assertIn("--parallel", cmd_cpu)
        cors_idx = cmd_cpu.index("--cors")
        self.assertEqual(cmd_cpu[cors_idx + 1], "http://127.0.0.1:8787")

        cmd_no_cors = launcher.build_server_command(
            server_bin=exe,
            model_path=model,
            voices_dir=voices,
            env={"BREEZE_CORS": "off"},
        )
        self.assertNotIn("--cors", cmd_no_cors)

    def test_backend_downloads_info_exposes_windows_breeze_metadata(self) -> None:
        info = backend_server._build_downloads_info()
        self.assertEqual(info["win_tts_repo"], "HoppouAI/Breeze-TTS-2.cpp")
        self.assertIn("windows-x64-vulkan.zip", info["win_tts_release_url"])
        self.assertIn("HoppouAI/Breeze-TTS-2.cpp", info["win_hf_mirror_url"])
        self.assertIn("HoppouAI/Breeze-TTS-2.cpp", info["win_huggingface_url"])

    def test_launcher_cli_dry_run_and_backend_win_script_route(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            exe = Path(tmp) / "breeze-server.exe"
            model = Path(tmp) / "breeze-tts-2-q8_0.gguf"
            voices = Path(tmp) / "voices"
            exe.write_bytes(b"MZ")
            model.write_bytes(b"GGUF")

            env = dict(os.environ)
            env["BREEZE_SERVER_BIN"] = str(exe)
            env["BREEZE_MODEL"] = str(model)
            env["BREEZE_VOICES_DIR"] = str(voices)
            env["BREEZE_CPU"] = "1"
            proc = subprocess.run(
                [sys.executable, str(LAUNCHER_PATH), "--dry-run"],
                capture_output=True,
                text=True,
                env=env,
                check=False,
            )
            self.assertEqual(proc.returncode, 0, proc.stderr)
            payload = json.loads(proc.stdout)
            self.assertEqual(payload["server_bin"], str(exe))
            self.assertEqual(payload["model_path"], str(model))
            self.assertIn("--cpu", payload["command"])
            self.assertIn("--cors", payload["command"])

        httpd = ThreadingHTTPServer(("127.0.0.1", 0), backend_server.TutorBackendHandler)
        thread = threading.Thread(target=httpd.serve_forever, daemon=True)
        thread.start()
        try:
            port = httpd.server_address[1]
            with urllib.request.urlopen(f"http://127.0.0.1:{port}/download_model_win.ps1", timeout=5) as resp:
                self.assertEqual(resp.status, 200)
                body = resp.read().decode("utf-8")
                self.assertIn("breeze-tts-2-", body)
                self.assertIn("HoppouAI/Breeze-TTS-2.cpp", body)
        finally:
            httpd.shutdown()
            httpd.server_close()

    def test_backend_win_launcher_info_detects_cache_gguf_and_runtime(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            fake_root = Path(tmp) / "repo"
            win_dir = fake_root / "work" / "BreezeWin"
            rt_dir = win_dir / "runtime"
            cache_dir = win_dir / "cache"
            rt_dir.mkdir(parents=True)
            cache_dir.mkdir(parents=True)
            (win_dir / "start.ps1").write_text("# stub\n", encoding="utf-8")
            (rt_dir / "breeze-server.exe").write_bytes(b"MZ")
            (cache_dir / "breeze-tts-2-q8_0.gguf").write_bytes(b"GGUF" * 32)

            assets = backend_server._find_win_breeze_assets(fake_root, env={}, min_gguf_bytes=16)
            self.assertEqual(assets["server_bin"], rt_dir / "breeze-server.exe")
            self.assertEqual(assets["model_path"], cache_dir / "breeze-tts-2-q8_0.gguf")

            with (
                mock.patch.object(backend_server.sys, "platform", "win32"),
                mock.patch.object(backend_server, "_repo_root", return_value=fake_root),
                mock.patch.object(
                    backend_server,
                    "_find_win_breeze_assets",
                    return_value={"server_bin": rt_dir / "breeze-server.exe", "model_path": cache_dir / "breeze-tts-2-q8_0.gguf"},
                ),
            ):
                info = backend_server._local_tts_launcher_info()
            self.assertEqual(info["platform"], "win32")
            self.assertTrue(info["launcher_available"])
            self.assertTrue(info["runtime_installed"])
            self.assertTrue(info["model_installed"])


if __name__ == "__main__":
    unittest.main()
