#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
lib="$PWD/.build/deps/sherpa-onnx-v1.13.3-osx-arm64-shared-no-tts-lib/lib"
swiftc -parse-as-library -swift-version 5 -target arm64-apple-macos26.0 -import-objc-header tools/TurnModel.h -L "$lib" -lsherpa-onnx-c-api -lonnxruntime -Xlinker -rpath -Xlinker "$lib" Habits.swift Profiles.swift Model.swift Input.swift Cloud.swift Speech.swift Rules.swift Preferences.swift Shortcut.swift Speaker.swift Import.swift tools/FlowTest.swift -o .build/flow-test
.build/qa/VoiceSample.app/Contents/MacOS/VoiceSample --edit-sample &
pid=$!
trap 'kill -TERM "$pid" 2>/dev/null || true' EXIT
sleep 1
.build/flow-test --fixture-audio "$@" "$pid"
