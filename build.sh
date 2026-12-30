#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ ! -d ui/node_modules ]];then npm ci --prefix ui --no-audit --no-fund;fi
node ui/build.mjs
if [[ $# -ne 0 ]]; then echo "只提供统一版，直接执行 ./build.sh"; exit 2; fi
sparkle="$PWD/.build/sparkle"
mkdir -p "$sparkle"
if [[ ! -f "$sparkle.tar.xz" ]]; then
  curl -fsSL --retry 2 --proto '=https' --proto-redir '=https' https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/Sparkle-2.11.1.tar.xz -o "$sparkle.tar.xz"
fi
echo "d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98  $sparkle.tar.xz" | shasum -a 256 -c -
tar -xf "$sparkle.tar.xz" -C "$sparkle"
flags=(-F "$sparkle" -framework Sparkle)
bash tools/deps.sh
app=".build/unified/meo 语音输入.app"
if [[ -e "$app" ]]; then mv "$app" "$(mktemp -d .build/previous.XXXXXX)/"; fi
lib=.build/deps/sherpa-onnx-v1.13.3-osx-arm64-shared-no-tts-lib/lib
mkdir -p "$app/Contents/Frameworks"
for name in libsherpa-onnx-c-api.dylib libonnxruntime.1.24.4.dylib; do
  cp "$lib/$name" "$app/Contents/Frameworks/"
  codesign --force --sign "${SIGN_IDENTITY:--}" "$app/Contents/Frameworks/$name"
done
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/deps/turns.onnx "$app/Contents/Resources/"
cp .build/deps/sherpa-onnx-pyannote-segmentation-3-0/LICENSE "$app/Contents/Resources/Segmentation-LICENSE.txt"
ditto "$sparkle/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
cp "$sparkle/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE"
cp Info.plist "$app/Contents/"
plutil -lint Info.plist
if [[ ! -s .build/AppIcon.icns || tools/Icon.swift -nt .build/AppIcon.icns ]]; then
  swift tools/Icon.swift
  iconutil -c icns .build/AppIcon.iconset
fi
if [[ ! -s .build/sample.wav ]]; then
  say -v Tingting -r 205 -o .build/example.aiff "今天下午三点，把新版发给我。"
  afconvert -f WAVE -d LEI16@16000 -c 1 .build/example.aiff .build/sample.wav
fi
cp .build/studio.html .build/AppIcon.icns .build/sample.wav "$app/Contents/Resources/"
swiftc "${flags[@]}" -import-objc-header tools/TurnModel.h -L "$lib" -lsherpa-onnx-c-api -lonnxruntime -Xlinker -rpath -Xlinker @executable_path/../Frameworks -parse-as-library -swift-version 5 -O -whole-module-optimization -target "$(uname -m)-apple-macos26.0" *.swift -o "$app/Contents/MacOS/MeoVoice"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --deep --strict "$app"
echo "$app"
