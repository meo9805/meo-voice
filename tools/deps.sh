#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/deps
cd .build/deps
fetch() {
  if ! echo "$3  $1" | shasum -a 256 -c - >/dev/null 2>&1; then
    curl -fLsS --max-time 200 --retry 2 --proto '=https' --proto-redir '=https' "$2" -o "$1.part"
    echo "$3  $1.part" | shasum -a 256 -c -
    mv "$1.part" "$1"
  fi
}
base=https://github.com/k2-fsa/sherpa-onnx/releases/download
fetch c-api.h https://raw.githubusercontent.com/k2-fsa/sherpa-onnx/v1.13.3/sherpa-onnx/c-api/c-api.h 587e1039cc4ee242169494f3c0ba5baecc22482341168d88d57db965e1e77fa9
fetch sherpa.tar.bz2 "$base/v1.13.3/sherpa-onnx-v1.13.3-osx-arm64-shared-no-tts-lib.tar.bz2" 429d184b7f19937f299f2e01fcdedadaf02a46cc6e584da60ef30a504e329d7d
tar -xf sherpa.tar.bz2
headers=https://raw.githubusercontent.com/microsoft/onnxruntime/v1.24.4/include/onnxruntime/core/session
fetch onnxruntime_c_api.h "$headers/onnxruntime_c_api.h" 9ed0d7054a4e74249467365b25b415d36f51a44a6349e2a994a1812e4723d1e2
fetch onnxruntime_ep_c_api.h "$headers/onnxruntime_ep_c_api.h" e94ac3490697bdb107844fa9d403952ee7136134132a057eae5c1207b57ce352
fetch turns.tar.bz2 "$base/speaker-segmentation-models/sherpa-onnx-pyannote-segmentation-3-0.tar.bz2" 24615ee884c897d9d2ba09bb4d30da6bb1b15e685065962db5b02e76e4996488
turns=sherpa-onnx-pyannote-segmentation-3-0
tar -xjf turns.tar.bz2 "$turns/model.onnx" "$turns/LICENSE"
cp "$turns/model.onnx" turns.onnx
echo '220ad67ca923bef2fa91f2390c786097bf305bceb5e261d4af67b38e938e1079  turns.onnx' | shasum -a 256 -c -
if [ "${1:-}" = --with-model ]; then
  fetch voice.onnx "$base/speaker-recongition-models/3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx" 53cab20ba8f2eb2f6e2d89ecc18e88ef3222169b61b4419cbc13666744a4574b
fi
