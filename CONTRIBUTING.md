# 参与 HearClip

欢迎参加开发，请先阅读[社区行为准则](CODE_OF_CONDUCT.md)。可以先用[问题模板](https://github.com/Chenkai-rou/HearClip/issues/new/choose)报告故障或兼容性，也可以直接提交范围明确的 PR。

## 本地开发

1. 从 main 创建短分支，例如 `fix/android-stop`。四个原生工程独立构建，只修改相关平台。平台说明见 [macOS](macOS)、[Windows](Windows)、[Android](Android)、[iOS](iOS)。
2. 在根目录运行 `python3 scripts/check.py`，再按[测试指南](docs/TESTING.md)运行受影响平台的原生测试。改动转写语义时，同步三份样例，解释边界行为和预期结果。
3. 提交前检查 `git diff --check` 及 `git diff --cached --stat`。不要提交个人配置、签名材料、下载的模型、构建输出、真实声音、剪贴板原文或会议截图。
4. PR 写明影响的平台、复现步骤、验证设备、实际结果和尚未测试的部分。用可独立理解的提交说明，例如 `fix(android): ignore results from a stopped projection`。

## 产品边界

- 采集必须由用户主动发起并能随时停止。只接受系统允许的播放声，不接入麦克风，不绕过目标应用的限制。
- 不在日志、通知或崩溃报告中写入原文，不自动发送、上传或持久保存转写内容。
- 一次监听只使用一种语言。必须保留末句处理、空结果保护、持续复制节流与会话隔离。
- 设备报告只使用合成样本或经授权的测试材料。遇到安全或隐私问题请走[私下反馈](SECURITY.md)。

提交项目原创代码即同意以仓库的 [MIT 许可](LICENSE) 贡献。引入第三方代码或模型时，请注明来源、固定版本、校验值和许可。
