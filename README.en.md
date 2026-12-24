# HearClip

[简体中文](README.md) · [Releases](https://github.com/Chenkai-rou/HearClip/releases) · [Contributing](CONTRIBUTING.md)

HearClip transcribes permitted **system playback** locally in Mandarin or US English. Start a session, play the material, then stop. HearClip waits for the last words and copies the result. You control where you paste it.

| Platform | Distribution | Validation |
| --- | --- | --- |
| [macOS](macOS) | [1.1.1 build 3](https://github.com/Chenkai-rou/HearClip/releases/tag/macos-v1.1.1) | Apple Silicon, macOS 26+. Ad hoc signature, no notarization. |
| [Windows](Windows) | [x64 preview](https://github.com/Chenkai-rou/HearClip/releases/tag/windows-v0.1.0-preview.2) | Unsigned. Cross-built and unpacked for verification. Native testing pending. |
| [Android](Android) | [Test APK](https://github.com/Chenkai-rou/HearClip/releases/tag/android-v0.1.0-preview.1) | Android 10+, ARM64 or x86-64. Offline cross-app transcription tested on an Android 15 emulator. Test signing key. |
| [iOS / iPadOS](iOS) | [Unsigned IPA](https://github.com/Chenkai-rou/HearClip/releases/download/ios-v0.1.0-preview.2/HearClip-iOS-0.1.0-preview.2-unsigned.ipa) · [Notes](https://github.com/Chenkai-rou/HearClip/releases/tag/ios-v0.1.0-preview.2) | arm64 device build for iOS / iPadOS 27+. Installation and on-device behavior are unverified. |

[SHA-256 checksums](docs/SHA256SUMS.txt) are available for the named downloads under **Assets**. See the [verification guide](SECURITY.md#verify-a-download) for commands.

## How it works

- Select one language per session. Starting clears the previous transcript. The latest 3,000 characters are retained, and empty results leave the clipboard unchanged.
- Desktop shortcuts default to **1** and **2**. These are global and can be reassigned or disabled.
- Live copying is off by default. When enabled it updates roughly every 250 ms, in the foreground on mobile. After stopping in the background, return to the app and tap Copy.
- Windows and Android packages include local speech models. Apple devices may need to download language assets on first use.
- Only use content you have permission to process. The app does not fall back to the microphone, save recordings, keep a transcript history or send text. OS clipboard history and third-party apps may retain copies.

A player test cannot establish meeting compatibility. Verify each target separately with no other playback. Some apps and protected or communications streams are excluded. Remote Tencent Meeting speech is unverified on all three ports.

## Development

Run `python3 scripts/check.py` from a fresh clone to validate the repository without hardware or model downloads. For Windows and Android, run `python3 tools/assets.py` inside the platform directory before building. The script checks SHA-256 against pinned upstream files. Each platform has its own version, test instructions and release tag.

[Validation](docs/TESTING.md) · [Security](SECURITY.md) · [Code of conduct](CODE_OF_CONDUCT.md) · [MIT license](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md)
