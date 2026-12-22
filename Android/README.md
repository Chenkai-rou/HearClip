# 听题剪贴板 · Android 0.1.0（1）

[可安装测试 APK](https://github.com/Chenkai-rou/HearClip/releases/tag/android-v0.1.0-preview.1) 支持 Android 10 起的 arm64-v8a / x86_64。已在 Android 15 arm64 模拟器安装。非调试构建，使用 Android Debug 测试证书签名，仅供验证。未带私钥。新签名无法直接覆盖不同证书的同包名版本。可在设备打开 APK 安装，或使用 `adb install -r HearClip-Android-0.1.0-preview.apk`。

1. 首次先点“检测声音”，按提示允许录音和系统共享，建议允许通知。Android 要求 RECORD_AUDIO 权限才能读取播放捕获流。应用只使用播放捕获配置，不打开麦克风，不采集屏幕画面。每次监听重新授权。
2. 在单独播放器播放 [双音](QA/probe.wav)，再回应用停止。查看有声帧与 440 → 880 Hz。会议远端、网页、网课须分别检查，不要混入其他音源。系统只允许符合来源政策的媒体、游戏及未知用途，通信用途可能无声。参见 [Android 播放捕获条件](https://developer.android.com/media/platform/av-capture)。
3. 选语言并开始。切到其他应用后使用[媒体投影前台服务](https://developer.android.com/develop/background-work/services/fgs/service-types#media-projection)。回应用点“结束并复制”，或从通知停止后返回点“复制文字”。后台不自动补写。持续复制默认关闭，只在前台生效。系统中断后保留已出文字，进程结束后不恢复。

## 开发

使用 JDK 21、Android SDK 36 和内置 Gradle Wrapper，在 Android 目录运行。首次解析构建依赖需联网。缺少模型或 AAR 时可运行 `python3 tools/assets.py`。预览包含离线模型，应用无 INTERNET 权限。见 [第三方说明](app/src/main/assets/licenses/Models-and-runtime.txt)。

```sh
python3 tools/assets.py
python3 tools/assets.py --check
./gradlew :app:testDebugUnitTest :app:lintDebug :app:assemblePreview
```

输出在 app/build/outputs/apk/preview。用于测试的独立播放对照程序不在主 APK 中。执行 `sh tools/samples.sh` 准备双音，或在 macOS 上先用 `python3 QA/make_samples.py <新目录>` 生成样音，再执行 `sh tools/samples.sh <样音目录>`、`./gradlew :testplayer:assembleDebug`。对照播放器可分别选择允许、禁止、通信和循环播放。第二次系统共享按钮只用来检查已有投影被系统撤销，立即关闭新投影。测试仅用合成材料。

详见 [测试报告](QA/测试报告.md)、[验收矩阵](QA/验收矩阵.csv)、[更新日志](CHANGELOG.md)。
