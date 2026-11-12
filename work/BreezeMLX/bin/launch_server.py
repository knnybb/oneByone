import os
import runpy
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[3]
server = root / "work/gust-breeze-tts-2-mlx-server"
model = root / "work/BreezeMLX/cache/hub/models--mlx-community--Breeze-TTS-2-mlx-8bit/snapshots/c6e4a2ff6ab9afba68b7853de802273ffe23fb49"

os.chdir(server)
sys.path.insert(0, str(server))
os.environ.setdefault("HF_HOME", str(root / "work/BreezeMLX/cache"))
os.environ.setdefault("BREEZE_MLX_CACHE_GB", "1")
sys.argv = [
    "python",
    str(model),
    "--host",
    "127.0.0.1",
    "--port",
    "8080",
    "--cors",
    "http://127.0.0.1",
]
runpy.run_module("breeze_infer.api", run_name="__main__")
