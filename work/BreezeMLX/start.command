#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SERVER_DIR="$ROOT/work/gust-breeze-tts-2-mlx-server"
PYTHON="$SERVER_DIR/.venv/bin/python"
LAUNCHER="$ROOT/work/BreezeMLX/bin/launch_server.py"
LOG="/private/tmp/breeze-mlx-server.log"

if [ ! -d "$SERVER_DIR" ] || [ ! -x "$PYTHON" ]; then
  echo "错误：尚未安装 Breeze MLX 推理服务环境（缺少 $PYTHON）。" >&2
  echo "请先运行一次安装脚本：" >&2
  echo "  bash \"$ROOT/work/BreezeMLX/setup_server.sh\"" >&2
  exit 1
fi

if curl -fsS --max-time 1 http://127.0.0.1:8080/health >/dev/null 2>&1; then
  echo "Breeze MLX 已在本机运行：http://127.0.0.1:8080/health"
  exit 0
fi

cd "$ROOT/work/gust-breeze-tts-2-mlx-server"
export HF_HOME="${HF_HOME:-$ROOT/work/BreezeMLX/cache}"
export BREEZE_MLX_CACHE_GB=1
export BREEZE_MLX_COMPILE="${BREEZE_MLX_COMPILE:-1}"
export BREEZE_MLX_FAST_FIRST="${BREEZE_MLX_FAST_FIRST:-6}"

echo "正在启动 Breeze MLX 本机语音服务…"
echo "日志：$LOG"
nohup "$PYTHON" "$LAUNCHER" > "$LOG" 2>&1 &

for _ in $(seq 1 60); do
  if curl -fsS --max-time 1 http://127.0.0.1:8080/health >/dev/null 2>&1; then
    echo "启动完成：http://127.0.0.1:8080/health"
    echo "现在可以打开 outputs/同桌老师原生版.app"
    exit 0
  fi
  sleep 1
done

echo "启动超时，请查看日志：$LOG" >&2
exit 1
