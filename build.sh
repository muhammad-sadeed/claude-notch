#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release "$@"
bin="$(swift build -c release "$@" --show-bin-path)/ClaudeNotch"
app="build/ClaudeNotch.app"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin" "$app/Contents/MacOS/ClaudeNotch"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>ClaudeNotch</string>
    <key>CFBundleIdentifier</key><string>local.claude-notch</string>
    <key>CFBundleName</key><string>ClaudeNotch</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key><string>0.1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSAppleEventsUsageDescription</key><string>Switches to the Terminal tab of the session you click.</string>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
echo "built $PWD/$app"
