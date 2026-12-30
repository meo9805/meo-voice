#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/long
count="${2:-20}"
[[ "$count" == 20 || "$count" == 57 ]] || exit 2
out="$PWD/.build/long/$count"
mkdir -p "$out"
{
  echo '项目启动。请大家注意接下来的工作安排。'
  for ((n=1;n<=count;n++)); do
    if ((n==count/2+1)); then echo '中期检查。现在我们已经完成了一半。'; fi
    echo "第${n}组。请设计师核对每一张照片的曝光、构图和白平衡。确认没有问题以后，把原图和精修图分开保存，下午开会的时候一起看一下最终的效果。"
  done
  echo '最后验收。全部完成以后，把核对结果发给我。'
} > "$out/script.txt"
say -v Tingting -r 164 -f "$out/script.txt" -o "$out/speech.aiff"
afconvert -f WAVE -d LEI16@16000 -c 1 "$out/speech.aiff" "$out/speech.wav"
lib="$PWD/.build/deps/sherpa-onnx-v1.13.3-osx-arm64-shared-no-tts-lib/lib"
swiftc -swift-version 5 -target arm64-apple-macos26.0 -import-objc-header tools/TurnModel.h -L "$lib" -lsherpa-onnx-c-api -lonnxruntime -Xlinker -rpath -Xlinker "$lib" Speech.swift Speaker.swift tools/LongTest.swift -o .build/long/test
.build/long/test "$out/speech.wav" "${1:-4}" "$count"
