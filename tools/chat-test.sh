#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ELECTRON:?Set ELECTRON to the local Electron executable for this test}"
mkdir -p .build/editor-profile
swiftc -parse-as-library Input.swift Shortcut.swift tools/ChatTest.swift -o .build/chat-test
"$ELECTRON" tools/ChatFixture.cjs >.build/editor.log 2>&1 &
pid=$!
trap 'kill -TERM "$pid" 2>/dev/null || true' EXIT
.build/chat-test "$pid"
