#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
OUT="$ROOT/../../outputs/同桌老师原生版.app"
CONTENTS="$OUT/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

mkdir -p "$MACOS" "$RESOURCES"

TOOLCHAIN="/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc"
PLUGINS="/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins"
PLUGIN_SERVER="/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/bin/swift-plugin-server"
SDK="$(/usr/bin/xcrun --sdk macosx --show-sdk-path)"

"$TOOLCHAIN" \
  -parse-as-library \
  -O \
  -target arm64-apple-macosx13.0 \
  -sdk "$SDK" \
  -external-plugin-path "$PLUGINS#$PLUGIN_SERVER" \
  "$ROOT/Sources/main.swift" \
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

if [ -f "$RESOURCES/AppIcon.icns" ]; then
  echo "Icon: $RESOURCES/AppIcon.icns"
else
  echo "Warning: AppIcon.icns not found in Resources; run the icon generator to add it."
fi

echo "Built: $OUT"
