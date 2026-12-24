<p align="center">
  <img src="iOS/App/Assets.xcassets/AppIcon.appiconset/AppIcon.png" alt="HearClip" width="88">
</p>

<h1 align="center">听题剪贴板 · HearClip</h1>

<p align="center">把设备正在播放的声音实时转成文字，结束时复制到剪贴板。</p>

<p align="center">
  <a href="https://github.com/Chenkai-rou/HearClip/releases">下载</a> ·
  <a href="docs/TESTING.md">兼容性与测试</a> ·
  <a href="CONTRIBUTING.md">参与开发</a> ·
  <a href="README.en.md">English</a> ·
  <a href="LICENSE">MIT</a>
</p>

选择普通话或美国英语，开始监听，播放一段获得授权的内容。结束后，等末句识别完成，就可以在笔记、文档或其他输入框里粘贴。粘贴和发送都由你决定。

## 选择平台

| 平台 | 下载与版本 | 当前验证范围 |
| --- | --- | --- |
| [macOS](macOS) | [1.1.1 · 构建 3](https://github.com/Chenkai-rou/HearClip/releases/tag/macos-v1.1.1) | Apple Silicon，macOS 26+。原版，临时签名，未公证 |
| [Windows](Windows) | [0.1.0 · x64 预览安装包](https://github.com/Chenkai-rou/HearClip/releases/tag/windows-v0.1.0-preview.2) | 未签名。已交叉编译、核对安装文件，待 Windows 实机验证 |
| [Android](Android) | [0.1.0 · 测试 APK](https://github.com/Chenkai-rou/HearClip/releases/tag/android-v0.1.0-preview.1) | Android 10+，arm64 / x86_64。Android 15 模拟器已通过跨应用播放和离线中英文转写 |
| [iOS / iPadOS](iOS) | [0.1.0 · 未签名 IPA](https://github.com/Chenkai-rou/HearClip/releases/download/ios-v0.1.0-preview.2/HearClip-iOS-0.1.0-preview.2-unsigned.ipa) · [说明](https://github.com/Chenkai-rou/HearClip/releases/tag/ios-v0.1.0-preview.2) | iOS / iPadOS 27+，arm64 真机包，尚未真机试装 |

各平台独立发布。下载时请在对应版本的 **Assets** 中选应用文件，下载后可对照 [SHA-256 校验值](docs/SHA256SUMS.txt) 确认文件完整。Windows 和 Android 安装包包含两套本地模型。Apple 平台使用系统语音资源，首次可能需要联网下载。

> [!IMPORTANT]
> 不同应用允许采集的音频范围不同。请先用目标来源测试。浏览器或播放器有声，不能证明会议远端人声可用。Windows、Android、iOS 的腾讯会议远端语音均待实测。遇到静音，应用不会改用麦克风。

## 使用

1. **确认声音。** 在 Windows、Android 或 iOS 预览版点“检测声音”，切到目标应用播放内容，观察有声帧。可用[四秒测试音](Android/QA/probe.wav)检查先低后高的两段音调。
2. **开始监听。** 每次选择一种语言。上次页面文字会清空，原剪贴板保持不变。桌面版默认全局数字键 **1** 开始、**2** 结束，占用数字输入时可关闭或改键。
3. **结束并复制。** 正常停止会等待末句，最多保留最近 3000 个字符。没有识别结果时不改剪贴板。手机在后台停止后请回到应用确认，必要时点“复制文字”。

如需边听边粘贴，可以打开持续更新，约每 250 毫秒写入一次最新内容。默认关闭，移动端仅在前台生效。

<p align="center">
  <img src="Android/QA/evidence/dual-result.png" width="26%" alt="双音检测，先 440 后 880 Hz">
  &nbsp;
  <img src="Android/QA/evidence/offline-zh.png" width="26%" alt="普通话离线转写结果">
  &nbsp;
  <img src="Android/QA/evidence/offline-en.png" width="26%" alt="美国英语离线转写结果">
</p>
<p align="center"><sub>Android 15 模拟器实测 · 双音检测、普通话和美国英语。截图仅含合成样本。</sub></p>

## 隐私与边界

- 只处理用户主动开启、系统允许的播放声。没有麦克风回退、音频文件存档、转写历史或自动上传。
- Android 播放捕获需要系统录音权限和一次性共享授权，主应用不申请网络权限。Windows 监听所选播放端点，其他同时播放的声音也可能进入转写。
- 剪贴板历史、系统同步和第三方工具可能保留文字。请确保有权处理这些内容，并在粘贴前核对识别结果。详见[隐私说明](docs/PRIVACY.md)。

## 从源码开始

```sh
git clone https://github.com/Chenkai-rou/HearClip.git
cd HearClip
python3 scripts/check.py
```

上面的检查只用 Python 标准库，不采集音频。按平台继续阅读 [macOS](macOS/README.md)、[Windows](Windows/README.md)、[Android](Android/README.md) 或 [iOS](iOS/README.md) 的构建说明。Windows 和 Android 的权重及 Android 识别库由各自的 `tools/assets.py` 按锁定版本下载并校验，不随 Git 克隆。

[开发与测试](docs/TESTING.md) · [78 项验收记录](docs/acceptance.csv) · [更新日志](CHANGELOG.md) · [报告问题](https://github.com/Chenkai-rou/HearClip/issues/new/choose) · [安全反馈](SECURITY.md)

项目原创代码采用 [MIT](LICENSE) 许可。模型、运行库和构建工具沿用各自的[第三方许可](THIRD_PARTY_NOTICES.md)。
