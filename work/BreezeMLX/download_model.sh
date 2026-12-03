#!/usr/bin/env bash
set -euo pipefail

REPO_ID="mlx-community/Breeze-TTS-2-mlx-8bit"
REVISION="c6e4a2ff6ab9afba68b7853de802273ffe23fb49"
SOURCE="hf-mirror"
IMPORT_PATH=""
TARGET_MODE="auto"
CUSTOM_DIR=""
WITH_SERVER=0

usage() {
  cat <<'EOF'
oneByone · Breeze-TTS-2-mlx-8bit 本地语音权重一键下载与导入工具

用法:
  bash download_model.sh [选项]

选项:
  --source <hf-mirror|huggingface>   选择下载源（默认: hf-mirror 国内高速镜像）
  --import-archive <路径>            导入从 GitHub/Gitee Releases 下载的本地模型目录或压缩包 (.tar.gz/.tgz/.zip)
  --target <auto|repo|app-support>   指定安装位置（默认自动检测仓库目录或 macOS Application Support）
  --dir <自定义目录>                 直接指定缓存根目录
  --with-server                      下载完成后自动安装/检查 Breeze MLX 推理服务端虚拟环境
  -h, --help                         显示帮助
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --source)
      SOURCE="${2:-}"
      shift 2
      ;;
    --import-archive)
      IMPORT_PATH="${2:-}"
      shift 2
      ;;
    --target)
      TARGET_MODE="${2:-auto}"
      shift 2
      ;;
    --dir)
      CUSTOM_DIR="${2:-}"
      shift 2
      ;;
    --with-server)
      WITH_SERVER=1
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

detect_repo_root() {
  local script_path="${BASH_SOURCE[0]:-}"
  if [[ -n "$script_path" && -f "$script_path" ]]; then
    local candidate
    candidate="$(cd "$(dirname "$script_path")/../.." && pwd)"
    if [[ -f "$candidate/work/BreezeMLX/bin/launch_server.py" ]]; then
      echo "$candidate"
      return 0
    fi
  fi
  if [[ -f "$PWD/work/BreezeMLX/bin/launch_server.py" ]]; then
    echo "$PWD"
    return 0
  fi
  return 1
}

REPO_ROOT="$(detect_repo_root || true)"
APP_SUPPORT_CACHE="$HOME/Library/Application Support/同桌老师/VoiceModels/BreezeMLX"

if [[ -n "$CUSTOM_DIR" ]]; then
  CACHE_ROOT="$CUSTOM_DIR"
elif [[ "$TARGET_MODE" == "repo" && -n "$REPO_ROOT" ]]; then
  CACHE_ROOT="$REPO_ROOT/work/BreezeMLX/cache"
elif [[ "$TARGET_MODE" == "app-support" ]]; then
  CACHE_ROOT="$APP_SUPPORT_CACHE"
elif [[ -n "$REPO_ROOT" ]]; then
  CACHE_ROOT="$REPO_ROOT/work/BreezeMLX/cache"
elif [[ "$(uname -s)" == "Darwin" ]]; then
  CACHE_ROOT="$APP_SUPPORT_CACHE"
else
  CACHE_ROOT="$HOME/.local/share/onebyone/BreezeMLX"
fi

HUB_REPO_DIR="$CACHE_ROOT/hub/models--mlx-community--Breeze-TTS-2-mlx-8bit"
SNAP_DIR="$HUB_REPO_DIR/snapshots/$REVISION"
REFS_DIR="$HUB_REPO_DIR/refs"

mkdir -p "$SNAP_DIR/audio_tokenizer" "$REFS_DIR"

echo "============================================================"
echo " oneByone · Breeze-TTS-2-mlx-8bit 本地语音权重安装"
echo " 模型仓库: $REPO_ID"
echo " 安装目录: $SNAP_DIR"
echo "============================================================"

if [[ -n "$IMPORT_PATH" ]]; then
  if [[ ! -e "$IMPORT_PATH" ]]; then
    echo "错误：找不到导入路径：$IMPORT_PATH" >&2
    exit 1
  fi
  TMP_EXTRACT=""
  SRC_BASE="$IMPORT_PATH"
  if [[ -f "$IMPORT_PATH" ]]; then
    TMP_EXTRACT="$(mktemp -d "${TMPDIR:-/tmp}/breeze_import.XXXXXX")"
    trap 'rm -rf "$TMP_EXTRACT"' EXIT
    echo "正在解压压缩包：$IMPORT_PATH"
    case "$IMPORT_PATH" in
      *.tar.gz|*.tgz)
        tar -xzf "$IMPORT_PATH" -C "$TMP_EXTRACT"
        ;;
      *.zip)
        unzip -q "$IMPORT_PATH" -d "$TMP_EXTRACT"
        ;;
      *)
        echo "不支持的压缩格式，请提供目录或 .tar.gz / .tgz / .zip 文件。" >&2
        exit 1
        ;;
    esac
    SRC_BASE="$TMP_EXTRACT"
  fi

  FOUND_CFG="$(find "$SRC_BASE" -maxdepth 4 -name "config.json" -print | while read -r cfg; do
    d="$(dirname "$cfg")"
    if [[ -f "$d/model.safetensors" ]]; then
      echo "$d"
      break
    fi
  done)"

  if [[ -z "$FOUND_CFG" ]]; then
    echo "错误：在 $IMPORT_PATH 中未找到同时包含 config.json 和 model.safetensors 的目录。" >&2
    exit 1
  fi

  echo "检测到有效模型目录：$FOUND_CFG"
  echo "正在同步到：$SNAP_DIR"
  cp -RL "$FOUND_CFG"/. "$SNAP_DIR"/
else
  case "$SOURCE" in
    hf-mirror)
      BASE_URL="https://hf-mirror.com/$REPO_ID/resolve/$REVISION"
      ;;
    huggingface)
      BASE_URL="https://huggingface.co/$REPO_ID/resolve/$REVISION"
      ;;
    *)
      echo "未知下载源：$SOURCE（支持 hf-mirror 或 huggingface）" >&2
      exit 1
      ;;
  esac

  FILES=(
    "config.json"
    "generation_config.json"
    "model.safetensors.index.json"
    "special_tokens_map.json"
    "tokenizer.json"
    "tokenizer_config.json"
    "audio_tokenizer/config.json"
    "audio_tokenizer/configuration.json"
    "audio_tokenizer/preprocessor_config.json"
    "audio_tokenizer/model.safetensors"
    "model.safetensors"
    "LICENSE"
    "NOTICE"
    "README.md"
  )

  TOTAL="${#FILES[@]}"
  IDX=0
  for rel in "${FILES[@]}"; do
    IDX=$((IDX + 1))
    dest="$SNAP_DIR/$rel"
    mkdir -p "$(dirname "$dest")"
    echo "[$IDX/$TOTAL] 下载 $rel ..."
    curl -fL --retry 3 --retry-delay 2 -C - -o "$dest" "$BASE_URL/$rel"
  done
fi

printf '%s\n' "$REVISION" > "$REFS_DIR/main"

for required in "config.json" "model.safetensors.index.json" "tokenizer.json" "audio_tokenizer/model.safetensors" "model.safetensors"; do
  if [[ ! -f "$SNAP_DIR/$required" ]]; then
    echo "校验失败：缺少核心文件 $required" >&2
    exit 1
  fi
done

MAIN_BYTES="$(wc -c < "$SNAP_DIR/model.safetensors" | tr -d ' ')"
if [[ "$MAIN_BYTES" -lt 1000000000 ]]; then
  echo "校验失败：model.safetensors 大小异常（${MAIN_BYTES} bytes），请重新运行继续断点续传。" >&2
  exit 1
fi

echo ""
echo "✅ 模型安装与校验成功！"
echo "   快照路径：$SNAP_DIR"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ "$WITH_SERVER" -eq 1 && -f "$SCRIPT_DIR/setup_server.sh" ]]; then
  echo ""
  echo "正在自动配置 Breeze MLX 推理服务环境 (--with-server)..."
  bash "$SCRIPT_DIR/setup_server.sh"
fi
if [[ -n "$REPO_ROOT" ]]; then
  if [[ ! -x "$REPO_ROOT/work/gust-breeze-tts-2-mlx-server/.venv/bin/python" ]]; then
    echo ""
    echo "⚠️ 尚未安装 Breeze MLX 推理服务端（work/gust-breeze-tts-2-mlx-server/.venv）。"
    echo "   请先运行一次环境安装脚本（仅需执行一次）："
    echo "   bash \"$REPO_ROOT/work/BreezeMLX/setup_server.sh\""
  fi
  echo "   然后运行本机语音服务（支持网页端与原生端连接 http://127.0.0.1:8080）："
  echo "   bash \"$REPO_ROOT/work/BreezeMLX/start.command\""
else
  echo "   如使用 macOS 原生客户端，打开「同桌老师原生版.app」即可自动识别。"
  echo "   如配合本地 8080 语音服务使用，请克隆仓库后先运行：bash work/BreezeMLX/setup_server.sh && bash work/BreezeMLX/start.command"
fi
