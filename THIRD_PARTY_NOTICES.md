# 第三方组件与模型

仓库根目录 [MIT 许可](LICENSE) 适用于 HearClip 原创代码。下列第三方组件保留各自条款。模型在构建时按锁定来源下载，Windows 和 Android 应用随包携带模型。仓库不托管模型权重。

| 组件 | 使用位置 | 许可和来源 |
| --- | --- | --- |
| [sherpa-onnx 2.0.4](https://github.com/k2-fsa/sherpa-onnx/tree/v2.0.4) | Windows、Android 本地推理 | [Apache-2.0](Windows/Licenses/Apache-2.0.txt) |
| [普通话 Streaming Zipformer INT8](https://huggingface.co/csukuangfj/sherpa-onnx-streaming-zipformer-zh-int8-2025-06-30/tree/a65c41b60ff6b0a4da38b0e64eabf038861c2318) | Windows、Android | 上游标记 Apache-2.0，保留原始内容 |
| [美国英语 Streaming Zipformer](https://huggingface.co/csukuangfj/sherpa-onnx-streaming-zipformer-en-2023-06-26/tree/672fbf1b30579d6585301139bb363f42a0ad4a24) | Windows、Android | 上游标记 Apache-2.0，使用 left-128，缩短文件名 |
| [ONNX Runtime 1.28.2](https://github.com/microsoft/onnxruntime/tree/v1.28.2) | 推理运行库 | [MIT](Windows/Licenses/onnxruntime-MIT.txt) · [附加通知](Windows/Licenses/onnxruntime-notices.txt) |
| [NAudio 2.2.1](https://github.com/naudio/NAudio) | Windows WASAPI | [MIT](Windows/Licenses/NAudio-MIT.txt) |
| .NET 与 Windows Desktop Runtime 10 | Windows 自包含安装包 | [许可与通知](Windows/Licenses) |
| Kotlin 2.2.21 | Android | [Apache-2.0](Android/app/src/main/assets/licenses/Kotlin-Apache-2.0.txt) |
| [Gradle Wrapper 8.14.3](https://github.com/gradle/gradle/tree/v8.14.3) | Android 构建 | [Apache-2.0](Android/app/src/main/assets/licenses/Apache-2.0.txt) |

Windows 的 [NuGet 锁文件](Windows/src/Desktop/packages.lock.json) 和 [模型清单](Windows/tools/assets.lock.json)、Android 的 [模型及 AAR 清单](Android/tools/assets.lock.json) 列出精确依赖。包内声明见 [Windows](Windows/Licenses/Models-and-runtime.txt) 和 [Android](Android/app/src/main/assets/licenses/Models-and-runtime.txt)。

Apple 系统语音资源由设备管理。仓库中的 WAV 是双音探针，不含人声。语音样本生成脚本仅供开发者在本机合成测试内容，仓库与发布包不附带系统语音合成的录音。
