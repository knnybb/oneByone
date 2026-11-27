#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$ROOT/dist"
mkdir -p "$DIST"

APP_PATH="$ROOT/outputs/同桌老师原生版.app"
APP_ZIP="$DIST/oneByone-macOS-Native-App.zip"
STARTER_TGZ="$DIST/oneByone-Local-Voice-Starter.tar.gz"

echo "=== 1. 打包 macOS 原生客户端 ==="
if [[ -d "$APP_PATH" ]]; then
  rm -f "$APP_ZIP"
  ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$APP_ZIP"
  echo "✅ 已生成：$APP_ZIP ($(du -sh "$APP_ZIP" | awk '{print $1}'))"
else
  echo "⚠️ 未找到 $APP_PATH，请先运行 bash work/TutorVoiceNative/build.sh"
fi

echo ""
echo "=== 2. 打包本地 Breeze MLX 启动与模型下载脚本包 ==="
rm -f "$STARTER_TGZ"
tar -czf "$STARTER_TGZ" -C "$ROOT" \
  work/BreezeMLX/bin/launch_server.py \
  work/BreezeMLX/start.command \
  work/BreezeMLX/start.sh \
  work/BreezeMLX/download_model.sh \
  outputs/08-Breeze-MLX本机语音说明.md
echo "✅ 已生成：$STARTER_TGZ ($(du -sh "$STARTER_TGZ" | awk '{print $1}'))"

echo ""
echo "============================================================"
echo " 📦 发布与模型托管说明（请按以下方式上传到 GitHub / Gitee）"
echo "============================================================"
echo "1. 可直接上传到 GitHub Releases 与 Gitee Releases 的轻量包："
echo "   - $APP_ZIP"
echo "   - $STARTER_TGZ"
echo ""
echo "2. 关于 4.3 GB 本地语音权重 (Breeze-TTS-2-mlx-8bit)："
echo "   - 其中 model.safetensors 单文件 3.62 GiB (3.88 GB)。"
echo "   - Gitee 免费版单文件/附件上限通常为 100 MB；GitHub Release 单文件上限 2 GB。"
echo "   - 如需自建 GitHub Release 镜像，可对模型目录按 1.5 GB 分卷打包上传："
echo "     tar -cz -C work/BreezeMLX/cache/hub/models--mlx-community--Breeze-TTS-2-mlx-8bit/snapshots c6e4a2ff6ab9afba68b7853de802273ffe23fb49 | split -b 1500m - \"$DIST/Breeze-TTS-2-mlx-8bit.tar.gz.part_\""
echo "   - 日常更推荐用户直接运行脚本从 HF-Mirror 国内高速镜像自动下载："
echo "     bash work/BreezeMLX/download_model.sh"
echo "============================================================"
