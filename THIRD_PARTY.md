# 外部组件

- [sherpa-onnx v1.13.3](https://github.com/k2-fsa/sherpa-onnx/tree/v1.13.3) 提供本机声纹提取 C 接口，项目采用 Apache-2.0。构建时使用官方 macOS arm64 预编译库。
- [ONNX Runtime](https://github.com/microsoft/onnxruntime) 由上述预编译包提供，核心项目使用 MIT。其各项依赖有独立声明。
- [pyannote segmentation 3.0](https://huggingface.co/pyannote/segmentation-3.0) 用于 Mac 和 Windows 本机说话人切换及重叠检测。构建脚本从 [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx/releases/tag/speaker-segmentation-models) 获取 ONNX 版本。MIT，Copyright (c) 2022 CNRS。原许可随应用附在 Resources/Segmentation-LICENSE.txt 或 Windows 的 models/Segmentation-LICENSE.txt。
- [CAM++ 说话人模型](https://github.com/k2-fsa/sherpa-onnx/releases/tag/speaker-recongition-models) 使用 3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx，供用户按需下载。模型权重不纳入本项目 MIT 许可。
- macOS 系统语音识别、合成声音和图形符号由用户设备提供。测试语音由构建机现场生成。源码包不含录音、合成音频、第三方二进制或权重。
- 文字整理为可选 DeepSeek 接口调用，须遵守服务提供方的使用规则。源码不提供任何账户或密钥。

分发二进制文件前请复核对应版本的许可、第三方声明和模型分发条件，并随软件提供应附的声明。
## 桌面界面及 Windows 依赖

- React、React DOM、Radix UI、Motion、Lucide、esbuild 等前端依赖见 ui/package-lock.json。预览界面仅包含静态打包结果。
- WebView2、.NET Windows Desktop、NAudio、sherpa-onnx 以及 ProtectedData 的版本与依赖锁定在 windows/packages.lock.json。
- Windows 本机转写使用 SenseVoiceSmall（FunAudioLLM / Alibaba，作者及来源见 [原项目](https://huggingface.co/FunAudioLLM/SenseVoiceSmall)），转换版来自 [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx/releases/tag/asr-models)，2024-07-17 INT8。保留 SenseVoiceSmall 名称、来源及 FunASR 模型许可，详见 [原始许可](https://github.com/modelscope/FunASR/blob/main/MODEL_LICENSE)。
- [TinyPinyin.Net](https://github.com/hueifeng/TinyPinyin.Net) 1.0.2，MIT，Jay.M.Hu。Windows 汉语近音纠正使用，包内附许可。
- [Sparkle 2.11.1](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.1) 用于 Mac 更新。原始许可随应用提供，见 Resources/Sparkle-LICENSE。
