#!/usr/bin/env bash
set -euo pipefail

REPO_URL="${BREEZE_MLX_SERVER_REPO:-https://github.com/Shoofio/gust-breeze-tts-2-mlx-server.git}"
FORCE=0

usage() {
  cat <<'EOF'
oneByone · macOS Breeze-TTS-2 MLX 推理服务环境一键安装脚本

用法:
  bash work/BreezeMLX/setup_server.sh [选项]

选项:
  --repo-url <git-url>   指定 gust-breeze-tts-2-mlx-server 仓库地址
  --force                在非 arm64 macOS 上继续尝试安装依赖
  -h, --help             显示帮助
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo-url)
      REPO_URL="${2:-}"
      shift 2
      ;;
    --force)
      FORCE=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "未知参数: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
SERVER_DIR="$ROOT/work/gust-breeze-tts-2-mlx-server"
UV_CACHE="$ROOT/work/BreezeMLX/uv-cache"

if [[ "$FORCE" -ne 1 ]] && { [[ "$(uname -s)" != "Darwin" ]] || [[ "$(uname -m)" != "arm64" ]]; }; then
  echo "错误：Breeze MLX 推理服务仅支持 Apple Silicon macOS (arm64)，当前环境为 $(uname -s) $(uname -m)。" >&2
  echo "如仍需继续，可附加 --force 参数。" >&2
  exit 1
fi

echo "============================================================"
echo " oneByone · Breeze-TTS-2 MLX 服务端安装"
echo " 目标目录: $SERVER_DIR"
echo "============================================================"

if [[ ! -f "$SERVER_DIR/requirements.txt" ]]; then
  if ! command -v git >/dev/null 2>&1; then
    echo "错误：未检测到 git，无法克隆 $REPO_URL" >&2
    exit 1
  fi
  echo "[1/3] 克隆推理服务仓库：$REPO_URL"
  mkdir -p "$(dirname "$SERVER_DIR")"
  git clone --depth 1 "$REPO_URL" "$SERVER_DIR"
else
  echo "[1/3] 检测到现有服务源码目录，跳过克隆。"
fi

UV_BIN=""
if command -v uv >/dev/null 2>&1; then
  UV_BIN="$(command -v uv)"
elif [[ -x "$ROOT/work/tools/bin/uv" ]]; then
  UV_BIN="$ROOT/work/tools/bin/uv"
fi

VENV_PY="$SERVER_DIR/.venv/bin/python"
if [[ ! -x "$VENV_PY" ]]; then
  echo "[2/3] 创建虚拟环境..."
  if [[ -n "$UV_BIN" ]]; then
    if ! "$UV_BIN" venv --python 3.12 "$SERVER_DIR/.venv"; then
      "$UV_BIN" venv "$SERVER_DIR/.venv"
    fi
  else
    python3 -m venv "$SERVER_DIR/.venv"
  fi
else
  echo "[2/3] 检测到现有 .venv 虚拟环境。"
fi

echo "[3/3] 安装 MLX 服务依赖..."
cd "$SERVER_DIR"
if [[ -n "$UV_BIN" ]]; then
  mkdir -p "$UV_CACHE"
  UV_CACHE_DIR="$UV_CACHE" "$UV_BIN" pip install \
    --python "$VENV_PY" \
    -r requirements.txt \
    --overrides requirements-mac-overrides.txt
else
  "$VENV_PY" -m pip install --upgrade pip
  "$VENV_PY" -m pip install -r requirements.txt -c requirements-mac-overrides.txt
fi

if ! "$VENV_PY" -c "import breeze_infer" >/dev/null 2>&1; then
  echo "警告：依赖已安装，但 import breeze_infer 校验未通过，请检查日志。" >&2
  exit 1
fi

echo ""
echo "✅ Breeze MLX 推理服务环境已就绪！"
echo "   下一步请确保已下载 8-bit 语音权重：bash \"$ROOT/work/BreezeMLX/download_model.sh\""
echo "   然后启动语音服务：bash \"$ROOT/work/BreezeMLX/start.command\""
