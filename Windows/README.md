# 听题剪贴板 · Windows 0.1.0（2）

[安装包](https://github.com/Chenkai-rou/HearClip/releases/tag/windows-v0.1.0-preview.2) 为未签名的 Windows x64 测试版。建议先在 Windows 11 x64 测试机核验 SHA-256。按当前用户安装至 %LOCALAPPDATA%\Programs\HearClip，包含 .NET 10 运行库和两套模型。支持系统“已安装的应用”卸载，设置保存在 %LOCALAPPDATA%\HearClip\settings.json。安装或卸载前请从托盘退出。

1. 选择目标应用实际使用的播放设备。会议常有独立的通信端点。先点“检测声音”，用其他程序播放 [双音](QA/probe.wav)，看帧数和 440 → 880 Hz。另测目标应用，静音或提示音均不能证明可捕获会议人声。
2. 选普通话或美国英语，点开始。默认全局数字 1 开始、2 结束，启用后会占用输入。可关闭，或点改键后按 Ctrl、Alt 组合键，Esc 取消。冲突时尝试恢复旧键，恢复失败关闭。
3. 结束会收尾并复制，未出字不写。持续复制默认关闭。关闭窗口收入托盘。耳机插拔或默认输出变更时，检查中断提示、刷新设备后重新开始。显式选中的输出只监听该端点。
4. 安装 GitHub 预览包后可用 PowerShell 执行 `.\QA\Test-Install.ps1` 核对安装文件。另开 PowerShell 执行 `.\QA\Hold-TestHotkey.ps1` 可占用 Ctrl+Alt+F8 90 秒，尝试将结束键改成该组合检查回滚。两个脚本均待 Windows 实测。

## 从源码构建

需要 .NET SDK 10、Python 3.9+、NSIS 3 Unicode，makensis 在 PATH 或设置 MAKENSIS。打开 HearClip.slnx，或在本目录执行以下命令。首次还原 NuGet 包需要网络。

```sh
python3 tools/assets.py
python3 tools/assets.py --check
dotnet run --project tests -- QA
python3 tools/build.py
```

缺少权重时用 `python3 tools/assets.py` 按锁定来源下载。额外英文、中文文件测试用 `dotnet run --project tests -- QA <样音目录>`。可在 Mac 上用 `python3 QA/make_samples.py <新目录>` 生成。构建输出在 dist，Git 仓库仅保留模型下载清单和 [许可](Licenses/Models-and-runtime.txt)。依赖 [WASAPI Loopback](https://learn.microsoft.com/en-us/windows/win32/coreaudio/loopback-recording) 和 [RegisterHotKey](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-registerhotkey)。参见 [测试报告](QA/测试报告.md)、[验收矩阵](QA/验收矩阵.csv)、[更新日志](CHANGELOG.md)。

### 验证自行构建的版本

构建脚本把安装程序、SHA256SUMS.txt、payload.sha256 和 Test-Install.ps1 放在同一个 dist 目录。安装自己构建的 EXE 后，请在 Windows 工程目录用 PowerShell 执行 `.\dist\Test-Install.ps1`，它会使用该次构建的文件清单。

QA 目录中的清单固定对应公开的预览安装包。Git 克隆构建时 .NET 可能把当前提交号写入程序版本，生成的二进制摘要可能不同。发布新版本时，请在验证安装包后更新对应的 QA 清单和报告。
