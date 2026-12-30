#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash tools/deps.sh --with-model
mkdir -p .build/qa
cp .build/check/{1,3,4,5}.wav .build/qa/
say -v Tingting -r 205 -o .build/qa/2.aiff '我们明天去北京，不对，改去郑州。'
say -v 'Eddy (中文（中国大陆）)' -r 205 -o .build/qa/other.aiff '今天下午三点，把新版发给我。'
say -v 'Eddy (中文（中国大陆）)' -r 205 -o .build/qa/guest.aiff '请通知前台，外卖到了。'
say -v Tingting -r 205 -o .build/qa/after.aiff '我就测试一下效果。'
say -v 'Flo (中文（中国大陆）)' -r 210 -o .build/qa/second.aiff '前台有人找你，快来一下。'
say -v Tingting -r 193 -o .build/qa/testline.aiff '嗯，还行吧，我就测试一下效果。'
for i in 2 other guest after second testline;do afconvert -f WAVE -d LEI16@16000 -c 1 ".build/qa/$i.aiff" ".build/qa/$i.wav"; done
lib="$PWD/.build/deps/sherpa-onnx-v1.13.3-osx-arm64-shared-no-tts-lib/lib"
swiftc -D SPEAKER_TEST -O -import-objc-header tools/TurnModel.h -L "$lib" -lsherpa-onnx-c-api -lonnxruntime -Xlinker -rpath -Xlinker "$lib" Speech.swift Speaker.swift tools/SpeakerTest.swift -o .build/deps/testVoice
.build/deps/testVoice
