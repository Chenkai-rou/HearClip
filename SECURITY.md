# 安全与隐私问题

如发现麦克风被意外启用、音频或文字外传、未经授权的共享、签名密钥暴露或安装包被篡改，请使用 [GitHub 私密漏洞报告](https://github.com/Chenkai-rou/HearClip/security/advisories/new) 联系维护者。请勿在公开 Issue 中提交敏感信息。

请说明平台、系统和应用版本、安装来源、最小复现步骤、影响及可能的缓解方式。可用双音或合成语音代替真实内容。请勿附上会议录音、授权令牌、真实剪贴板、设备序列号或完整系统日志。

下载文件请核对对应 Release 中的 SHA256SUMS.txt。散列值用于检测文件变化，无法取代平台签名。Windows 预览版未签名，Android APK 使用测试证书，macOS 包为临时签名且未公证。iOS 提供未签名的真机 IPA 和 Xcode 工程。

For private reports, use [GitHub Security Advisories](https://github.com/Chenkai-rou/HearClip/security/advisories/new). Include the affected build, impact and a minimal synthetic reproduction. Please omit recordings, credentials and clipboard data.

## Verify a download

下载后核对 [SHA-256 清单](docs/SHA256SUMS.txt) 中同名文件的值。仅适用于每个版本下单独上传的 EXE、APK、IPA 或 ZIP。GitHub 自动生成的源码压缩包不在清单里。若校验失败，请不要运行，先确认版本、文件名和下载是否完整。

From a trusted clone of the repository, use Python 3 to verify the file without opening or executing it. Keep its original filename. Use the actual download path and repeat `--artifact` for additional files.

```sh
python3 scripts/check.py --artifact ~/Downloads/HearClip-macOS-arm64-1.1.1.zip
```

无需克隆也可以在下载目录使用系统工具，将输出与对应版本下的 SHA256SUMS.txt 对照。A matching checksum confirms file integrity against that list. It does not establish platform signing or notarization.

| 平台 | 计算 SHA-256 的示例 |
| --- | --- |
| Windows PowerShell | `Get-FileHash .\HearClip-Windows-x64-0.1.0-preview.2-Setup.exe -Algorithm SHA256` |
| macOS | `shasum -a 256 HearClip-macOS-arm64-1.1.1.zip` |
| Linux | `sha256sum HearClip-Android-0.1.0-preview.apk` |
