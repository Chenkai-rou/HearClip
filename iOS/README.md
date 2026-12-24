# 听题剪贴板 · iOS 0.1.0（2）

[下载未签名 IPA](https://github.com/Chenkai-rou/HearClip/releases/download/ios-v0.1.0-preview.2/HearClip.ipa) · [发布说明与校验值](https://github.com/Chenkai-rou/HearClip/releases/tag/ios-v0.1.0-preview.2)

适用于 iOS / iPadOS 27.0 及以上的 arm64 设备。安装前要自行签名。尚未验证真机安装、跨应用播放声和后台行为。

主工程为 [HearClip.xcodeproj](HearClip.xcodeproj)。它使用 SwiftUI、ScreenCaptureKit 和 Apple 本机 SpeechTranscriber。当前为开发验证版，最低 iOS / iPadOS 27。旧系统的 [ReplayKitProbe](ReplayKitProbe/ReplayKitProbe.xcodeproj) 仅用于音源检测。两个工程互相独立，主应用不嵌入广播扩展。

## 传到手机或 iPad

如需导入签名工具，请在“文件”中选择 HearClip.ipa。如果隔空投送触发了安装提示或只出现主屏幕图标，请改传 [HearClip-Transfer.zip](https://github.com/Chenkai-rou/HearClip/releases/download/ios-v0.1.0-preview.2/HearClip-Transfer.zip)，在“文件”中轻点 ZIP 一次即可取出唯一的 HearClip.ipa。保留 IPA 扩展名，无需继续解压。[校验值](https://github.com/Chenkai-rou/HearClip/releases/download/ios-v0.1.0-preview.2/HearClip-SHA256.txt) 同时列出这两个文件。

## 用 Xcode 在真机安装

1. 在 Mac 上安装支持 iOS 27 SDK 的完整 Xcode 27 或更新版。主工程已生成，打开时无需 XcodeGen、CocoaPods 或其他依赖。先完整解压源码，保留同级目录。
2. 在 Xcode 的 Settings → Accounts 中添加自己的 Apple 账户。打开主工程，选择目标 HearClip，在 Signing & Capabilities 保持自动签名并选择自己的 Team。若默认标识 `local.hearclip.ios` 不可用，改为可注册的唯一标识。工程不含证书、Team ID 或私钥。
3. 用数据线连接 iOS 27 或更新系统的设备，信任这台 Mac，按设备提示开启开发者模式。在 Xcode 顶部选择 HearClip 和这台设备，点 Run。若系统提示信任开发者，按真机提示完成。个人签名的有效期和能力以 Xcode 结果为准。
4. 先打开“检测声音”，允许全屏共享。切到另一个播放器播放 [probe.wav](QA/probe.wav)，回应用结束检测。记录帧数、有声帧和 440 → 880 Hz 顺序。另做仅本应用对照、取消授权和系统停止。检测不加载识别器。
5. 确认目标来源确有声音后，选中文或 English (US)，点“开始监听”。首次缺少语言资源时系统可能联网下载。切到播放器，播放知情授权的内容，回到应用点“结束并复制”，到备忘录手动粘贴。空结果不写入。系统中断会保留已出现的文字，回前台点“重新复制”。
6. 若只有静音帧或没有回调，先换普通播放器确认。腾讯会议须用独立的远端朗读样本再测。不要打开麦克风。系统停止共享按中断处理，不承诺完成末句。系统终止进程后不会恢复文字。

[Apple 的 iOS 采集示例](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-on-ios)使用 27 代系统和真机。工程只声明 `screen-capture` 后台模式，使用全屏选择器 `present()`。仅应用对照走 `presentForCurrentApplication()`。关闭选择器的麦克风和相机选项，并拒绝启用它们的过滤器。只注册 `.audio` 输出，不建立视频、录音、网络或麦克风通道。本机 SDK 将 `SCStreamConfiguration.captureMicrophone` 标为 iOS 不可用，iOS 代码使用系统选择器的控制项。

识别前检查设备、语言、已安装资源与输入格式。输入按实际格式转换。首次有声前只保留约 300 毫秒的内存前置缓冲，识别输入上限 256 项，跟不上时显式报错。正常结束先停采集，排空已收到的帧和转换器余量，再等待识别末句。8 秒超时会标出收尾不完整。仅持久化语言偏好。剪贴板写入指定 [localOnly](https://developer.apple.com/documentation/uikit/uipasteboard/optionskey/localonly)，前台无法确认更新时允许再点复制，不回读剪贴板内容。

## 较早系统的独立对照

[应用内录制](https://developer.apple.com/documentation/replaykit/rpscreenrecorder)的范围不能证明能听到其他应用。iOS 16–26 可单独打开 ReplayKitProbe 工程。设置项目层的 `PROBE_BUNDLE_ID` 为独有标识，为两个目标选同一 Team，保留扩展的 `.meter` 后缀。运行主目标 ReplayKitProbe。在 Mac “控制台”选中手机并筛选子系统 `local.hearclip.probe`。按系统广播按钮，保持麦克风关闭，选择听题播放声音检测，切到播放器播放双音并从系统停止。

[广播处理扩展](https://developer.apple.com/documentation/replaykit/rpbroadcastsamplehandler)仅处理 `.audioApp`。系统送来的其他类型立即忽略。系统日志只记录开始、暂停、结束、格式、电平和计数。没有写文件、上传、转写、剪贴板或跨进程保存文字的代码。需在真机检查前后台、系统暂停、耗时和内存，旧系统未列为主应用支持范围。

## 构建未签名 IPA

在完整 Xcode 27 的环境中，从 iOS 目录运行 `bash tools/ipa.sh`。脚本使用 Release 配置构建设备目标，核对平台与架构后输出到 dist。也可以手动运行仓库的 Build unsigned iOS IPA。另一个脚本 `bash tools/check-ipad.sh` 只验证应用能否在 iPad 模拟器启动。两者产物分开，模拟器不能代替设备上的音源测试。

## 开发检查

- 在 macOS 27 的 Swift 6.4 工具链执行 `bash tools/check.sh`，检查 Xcode 工程引用、签名以外的配置、Swift 语法、转写、会话和 PCM 测试。加合成 WAV 目录参数可跑已安装语言的 Apple Speech 文件测试，缺少语言时跳过。生成样音可执行 `python3 QA/make_samples.py /tmp/hearclip-samples`，目标目录需尚不存在。
- 有完整 Xcode 时检查脚本还会执行 `bash tools/build-ios.sh`，对两个工程执行未签名的通用真机构建。这里不生成已签名 IPA。没有设备时不能用主机或模拟器结果代替跨应用真机验证。
- 如需重建工程，使用 XcodeGen 2.49.1，在 iOS 和 ReplayKitProbe 目录各自执行 `xcodegen generate`。版本号在各自的 project.yml 中独立调整，重新生成前把本地签名配置另存。
- 详见 [测试报告](QA/测试报告.md)、[验收矩阵](QA/验收矩阵.csv) 和 [更新日志](CHANGELOG.md)。
