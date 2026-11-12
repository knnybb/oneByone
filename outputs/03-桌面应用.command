#!/bin/bash
set -euo pipefail

APP_DIR="$(cd "$(dirname "$0")" && pwd)/同桌老师.app"
APP_SUPPORT="$HOME/Library/Application Support/同桌老师"
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
PROFILE="$APP_SUPPORT/ChromeProfile"

if [ ! -d "$APP_DIR" ]; then
  osascript -e 'display alert "找不到「同桌老师.app」" message "请确认它和这个启动器在同一目录。"' >/dev/null 2>&1 || true
  exit 1
fi

mkdir -p "$APP_SUPPORT" "$PROFILE"

if [ ! -x "$CHROME" ]; then
  CHROME="/Applications/Safari.app/Contents/MacOS/Safari"
  open -a "$CHROME" "file://$APP_DIR/Contents/Resources/app/index.html"
  exit 0
fi

"$CHROME" \
  --app="file://$APP_DIR/Contents/Resources/app/index.html" \
  --user-data-dir="$PROFILE" \
  --no-first-run \
  --no-default-browser-check \
  --disable-features=TranslateUI \
  --window-size=1440,900 \
  --window-position=120,80 \
  --allow-file-access-from-files \
  >/dev/null 2>&1 &
