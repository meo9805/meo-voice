#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/.build/check"
mkdir -p "$out"
sample() {
  say -v Tingting -r 205 -o "$out/$1.aiff" "$2"
  afconvert -f WAVE -d LEI16@16000 -c 1 "$out/$1.aiff" "$out/$1.wav"
  test -s "$out/$1.wav"
}
sample 1 '今天下午三点，把新版发给我。'
sample 3 '预算从一千五百元改成一千零五十元，不含税。'
sample 4 '这个功能先不要上线，等我确认。'
sample 5 '请用 DeepSeek 整理这段话，再提交到 GitHub。'
sample 6 '请检查 API 接口，然后更新文档。'
sample 7 '请用 ChatGPT 整理会议记录。'
app=".build/unified/meo 语音输入.app"
"$app/Contents/MacOS/MeoVoice" --check "$out" "$@" | tee "$out/check.log"
test "$(grep -c '^case ' "$out/check.log")" = 6
grep -qx PASS "$out/check.log"
