#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
OUT="$ROOT/../../outputs/同桌老师原生版.app"
CONTENTS="$OUT/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

mkdir -p "$MACOS" "$RESOURCES"

TOOLCHAIN="$(/usr/bin/xcrun --find swiftc)"
DEVELOPER_DIR="$(/usr/bin/xcode-select -p)"
PLUGINS="$DEVELOPER_DIR/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins"
PLUGIN_SERVER="$DEVELOPER_DIR/Platforms/MacOSX.platform/Developer/usr/bin/swift-plugin-server"
SDK="$(/usr/bin/xcrun --sdk macosx --show-sdk-path)"
ARCH="${ARCH:-$(uname -m)}"

SWIFT_SOURCES=()
while IFS= read -r file; do
  SWIFT_SOURCES+=("$file")
done < <(find "$ROOT/Sources" -name '*.swift' | sort)

PLUGIN_FLAGS=()
if [ -d "$PLUGINS" ] && [ -x "$PLUGIN_SERVER" ]; then
  PLUGIN_FLAGS=(-external-plugin-path "$PLUGINS#$PLUGIN_SERVER")
fi

"$TOOLCHAIN" \
  -parse-as-library \
  -O \
  -target "${ARCH}-apple-macosx13.0" \
  -sdk "$SDK" \
  "${PLUGIN_FLAGS[@]}" \
  "${SWIFT_SOURCES[@]}" \
  -o "$MACOS/TutorVoice"

cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key>
  <string>同桌老师原生版</string>
  <key>CFBundleDisplayName</key>
  <string>同桌老师原生版</string>
  <key>CFBundleIdentifier</key>
  <string>local.tutorvoice.native</string>
  <key>CFBundleVersion</key>
  <string>0.3.0</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleExecutable</key>
  <string>TutorVoice</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSMicrophoneUsageDescription</key>
  <string>用于让学生通过语音回答老师的问题。</string>
  <key>NSSpeechRecognitionUsageDescription</key>
  <string>用于将学生的语音回答实时转写为文字，实现一对一沉浸式课堂互动。</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
</dict>
</plist>
PLIST

BACKEND_SRC="$ROOT/../TutorBackend"
BACKEND_DST="$RESOURCES/TutorBackend"
if [ -f "$BACKEND_SRC/server.py" ] && [ -f "$BACKEND_SRC/pedagogy.py" ]; then
  mkdir -p "$BACKEND_DST"
  cp "$BACKEND_SRC/server.py" "$BACKEND_DST/server.py"
  cp "$BACKEND_SRC/pedagogy.py" "$BACKEND_DST/pedagogy.py"
  echo "Bundled TutorBackend -> $BACKEND_DST"
else
  echo "Warning: TutorBackend scripts missing at $BACKEND_SRC"
fi

if [ -f "$RESOURCES/AppIcon.icns" ]; then
  echo "Icon: $RESOURCES/AppIcon.icns"
else
  echo "Warning: AppIcon.icns not found in Resources; run the icon generator to add it."
fi

if [ -n "${CODESIGN_IDENTITY:-}" ]; then
  /usr/bin/codesign --force --deep --options runtime --sign "$CODESIGN_IDENTITY" "$OUT"
  echo "Signed with Developer ID: $CODESIGN_IDENTITY"
else
  echo "Note: ad-hoc local build (set CODESIGN_IDENTITY to sign for Gatekeeper distribution)"
fi

echo "Built: $OUT"
