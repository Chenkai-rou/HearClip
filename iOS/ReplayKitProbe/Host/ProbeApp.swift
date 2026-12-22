import SwiftUI
import ReplayKit

private struct SystemPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let view = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 56, height: 56))
        view.preferredExtension = (Bundle.main.bundleIdentifier ?? "local.hearclip.replayprobe") + ".meter"
        view.showsMicrophoneButton = false
        return view
    }
    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}

@main struct ProbeApp: App {
    var body: some Scene {
        WindowGroup {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Label("播放声音检测", systemImage: "waveform").font(.title.bold())
                    Text("ReplayKit 兼容性测试").foregroundStyle(.secondary)
                    Text("1. 用 Mac 的“控制台”连接本机，按子系统 local.hearclip.probe 筛选日志。")
                    Text("2. 请保持麦克风关闭。点下方系统广播按钮，仅选择“听题播放声音检测”。")
                    HStack {
                        Spacer()
                        SystemPicker().frame(width: 56, height: 56)
                            .background(.white, in: Circle()).environment(\.colorScheme, .light)
                        Spacer()
                    }
                    Text("3. 切到其他应用播放双音样本。使用系统广播控件结束，再核对帧数和两段音调。")
                    Text("仅统计应用播放音频。立即忽略视频和麦克风数据，不存储或上传音画，不转写。此测试不代表支持该音源。")
                        .font(.footnote).foregroundStyle(.secondary)
                }.padding(24)
            }
        }
    }
}
