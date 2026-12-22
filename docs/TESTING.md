# 如何验证一次转写

[78 项验收矩阵](acceptance.csv) 记录 Windows、Android 和 iOS 三个移植工程，每端 26 项。首轮 24 项在单元或模拟集成层通过，54 项仍未完成。未测项不计为通过。macOS 是独立基线。

| 工程 | 可重复的检查 | 证据 |
| --- | --- | --- |
| macOS | 在该目录执行 `./check.sh`、`./build.sh`。完整回归短暂注册测试快捷键，需桌面会话。 | [原版检查](../macOS/Tests) |
| Windows | 在 Windows 目录运行 `dotnet run --project tests -- QA`。加合成样音目录参数可复测识别与停止后入队。 | [主机测试与安装包核验](../Windows/QA/测试报告.md) |
| Android | 先在 Android 目录运行 `python3 tools/assets.py`，再运行 `./gradlew :app:testDebugUnitTest :app:lintDebug`。 | [Android 15 模拟器记录](../Android/QA/测试报告.md) |
| iOS | 在 iOS 目录执行 `bash tools/check.sh`。工具链缺少 iPhoneOS SDK 时会明确跳过 iOS 构建。 | [主机验证与限制](../iOS/QA/测试报告.md) |

## 四秒探针

1. 关闭其他声源。在外部应用播放 [probe.wav](../Android/QA/probe.wav)，保持麦克风关闭。核对 440 Hz、880 Hz 两段有声信号和顺序。若只有静音，检查共享范围、播放路由和来源策略。
2. 独立记录播放器、浏览器、课程和会议。会议请由知情的远端参与者朗读测试短句，本地麦克风保持关闭。入会提示音不能计为远端人声。
3. 分别在扬声器、有线耳机和蓝牙设备上检查。记录前后台切换、断开、锁屏或撤销授权的结果。

## 末句、复制和隔离

- 普通话核对“星期三、九点、图书馆、蓝色”，美式英语核对 Wednesday、nine、library、blue。末词说完立即结束，等状态恢复后在第三个应用手动粘贴。
- 先放入合成标记，再静音监听。停止和清空后应仍能粘贴标记。后台不能写入时应显示待复制，返回后不能擅自补写。
- 三个移植工程都回放同一套 25 组 JSON。21 组覆盖产品合并逻辑，4 组检查可选的淘汰和清空工具。测试运行生成各自的 QA/results.json。模拟时钟应只在 0、250、600、720 毫秒写入。
- 用合成样本循环至少 10 分钟，记录内存、首字与收尾耗时、重复文本和切换设备情况。请勿提交用户真实音频、会议截图或剪贴板原文。

从仓库根目录运行 `python3 scripts/check.py` 可检查固定样例、引用、模型清单与验收表。完成原生测试后，执行 `python3 scripts/check.py --results Windows Android iOS` 比较实际输出。
