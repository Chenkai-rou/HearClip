# 音频、文字与剪贴板

## 何时开始和停止

用户主动开始才建立播放采集。普通结束会停止输入、处理已接收数据，再复制最新非空文字。撤销系统授权或中断按异常处理，不自动补写。已发生的复制不会撤回。清空按钮只清空当前转写。

| 平台 | 播放输入 | 本地识别 |
| --- | --- | --- |
| [macOS](../macOS/App/AudioSession.swift) | ScreenCaptureKit，仅音频输出并排除自身 | Apple SpeechAnalyzer |
| [Windows](../Windows/src/Desktop/Loopback.cs) | WASAPI 共享模式，限制为 Render 播放端点 | sherpa-onnx CPU |
| [Android](../Android/app/src/main/java/local/hearclip/android/PlaybackInput.kt) | AudioPlaybackCapture 与 MediaProjection，媒体、游戏或未知用途 | sherpa-onnx CPU |
| [iOS](../iOS/App/PlaybackCapture.swift) | ScreenCaptureKit 音频输出，选择器隐藏麦克风与相机控制 | Apple SpeechAnalyzer，待真机确认 |

Android 的系统授权会出现“录音”和“屏幕共享”字样。代码使用播放捕获配置，未申请创建虚拟显示来接收画面。独立的旧版 [ReplayKit 诊断扩展](../iOS/ReplayKitProbe/Extension/SampleHandler.swift) 只处理应用音频、忽略其他样本，仅输出聚合计数。

## 由谁保存

程序在内存处理声音及转写结果，不保存录音或文字历史。各端可保存语言、快捷键、输出选择或通知提示偏好。Apple 设备缺少语音资源时系统可能联网安装。Windows 和 Android 客户端使用包内模型。开发时下载依赖和模型会连接清单中列出的第三方服务。

复制后，系统、其他应用和剪贴板管理工具可能保留或同步副本。iOS 指定本机剪贴板选项。Android 标记剪贴内容为敏感。请按需要关闭持续复制，避免把通知音、旁路播放或未经许可的内容带入文字。
