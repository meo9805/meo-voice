#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bundle=".build/qa/VoiceSample.app"
mkdir -p "$bundle/Contents/MacOS"
cat > "$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>VoiceSample</string>
<key>CFBundleIdentifier</key><string>local.meo.voice.fixture</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
swiftc tools/Fixture.swift -o "$bundle/Contents/MacOS/VoiceSample"
codesign --force --sign - "$bundle"
