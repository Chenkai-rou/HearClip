import SwiftUI
#if os(iOS)
import UIKit
import UniformTypeIdentifiers

@main @MainActor struct HearClipApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var model = SessionModel(write: { value in
        guard UIApplication.shared.applicationState == .active else { return .pending }
        let board = UIPasteboard.general
        let before = board.changeCount
        board.setItems([[UTType.utf8PlainText.identifier: value]], options: [.localOnly: true])
        // Never fetch existing contents. Be conservative when a write cannot be confirmed.
        return board.changeCount != before ? .copied : .pending
    }, make: { PlaybackCapture(language: $0, mode: $1) })

    var body: some Scene {
        WindowGroup {
            ListeningView(model: model)
                .onChange(of: scenePhase, initial: true) { _, value in
                    model.setForeground(value == .active)
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
                    model.interrupt()
                }
        }
    }
}
#endif

@MainActor struct ListeningView: View {
    @ObservedObject var model: SessionModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scene
    private var idle: Bool { model.phase == .idle }
    private var probe: Bool { model.mode != .listen && !idle }
    private var jade: Color {
        scheme == .dark ? Color(red: 0.28, green: 0.85, blue: 0.73) : Color(red: 0.0, green: 0.42, blue: 0.38)
    }
    private var action: String {
        switch model.phase {
        case .idle: "开始监听"
        case .preparing: "取消准备"
        case .listening: probe ? "结束检测" : "结束并复制"
        case .stopping: "正在结束…"
        }
    }
    private var badge: String {
        switch model.phase {
        case .idle: "空闲"
        case .preparing: "准备中"
        case .listening: probe ? "检测中" : "监听中"
        case .stopping: "收尾中"
        }
    }
    private var copyLabel: String {
        switch model.copyState {
        case .pending: "文字已就绪，点按复制"
        case .failed: "复制未完成，请点重新复制"
        case .copied: model.copiedAt.map { "已复制 · " + $0.formatted(date: .omitted, time: .standard) } ?? "已复制"
        case .empty: "没有可复制的文字"
        case .none: "正常结束后自动复制"
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 10) {
                    Image(systemName: "waveform").foregroundStyle(jade).accessibilityHidden(true)
                    Text("听题剪贴板")
                    Spacer()
                    Text(badge).font(.subheadline.bold()).foregroundStyle(jade)
                        .padding(.horizontal, 12).padding(.vertical, 6).background(jade.opacity(0.11), in: Capsule())
                }.font(.title2.bold())
                Picker("识别语言", selection: Binding(get: { model.language }, set: { model.choose($0) })) {
                    ForEach(RecognitionLanguage.allCases) { Text($0.displayName).tag($0) }
                }.pickerStyle(.segmented).disabled(!idle)
                controls
                status
                transcript
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("持续更新剪贴板", isOn: Binding(get: { model.live }, set: { model.setLive($0) }))
                        .disabled(probe || model.phase == .stopping)
                    Text("开启后仅在前台约每 250 毫秒更新。后台结束请返回这里复制。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                DisclosureGroup("如何确认音源") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("先点“检测声音”，确认全屏共享。切换到目标应用播放已知声音，再返回检查有声帧。检测不启动识别。")
                        Text("会议、受保护内容或特定应用可能无声。仅本应用的对照检测不能验证跨应用能力。")
                        Button("仅本应用对照检测") { model.start(.currentAppProbe) }
                            .disabled(!idle).buttonStyle(.bordered)
                    }.padding(.top, 8).font(.subheadline)
                }
                Text("只处理系统允许的播放声，不使用麦克风，不保存录音、画面或转写历史。首次识别可能需要系统下载语言资源。文字仅写入本机剪贴板，其他应用可能保留副本。")
                    .font(.footnote).foregroundStyle(.secondary)
            }.frame(maxWidth: 660).padding(20).frame(maxWidth: .infinity)
        }
        .background(jade.opacity(0.035).ignoresSafeArea())
        .tint(jade)
    }
    private var controls: some View {
        HStack(spacing: 12) {
            Button {
                if idle { model.start() } else { model.stop() }
            } label: {
                Label(action, systemImage: idle ? "play.fill" : "stop.fill")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .background(idle ? Color(red: 0, green: 0.42, blue: 0.38) : Color(red: 0.68, green: 0.24, blue: 0.15),
                        in: RoundedRectangle(cornerRadius: 15))
            .disabled(model.phase == .stopping)
            Button { model.start(.probe) } label: {
                Text("检测声音").font(.headline).foregroundStyle(jade)
                    .padding(.horizontal, 16).frame(minHeight: 48)
            }.buttonStyle(.plain)
                .background(jade.opacity(0.1), in: RoundedRectangle(cornerRadius: 15))
                .disabled(!idle).opacity(idle ? 1 : 0.45)
        }
    }
    private var status: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.status).font(.subheadline)
            if let s = model.signal {
                ProgressView(value: min(1, max(0, Double(s.db + 70) / 70)))
                    .accessibilityLabel("系统播放电平").accessibilityValue("\(s.db) dBFS")
                Text(s.detail).monospacedDigit().font(.caption).foregroundStyle(.secondary)
                if model.mode != .listen {
                    Text("\(s.tone) · 间断 \(s.gaps) 次").foregroundStyle(jade).font(.caption)
                }
            }
            if !model.warning.isEmpty {
                Label(model.warning, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).font(.subheadline)
            }
        }
    }
    private var transcript: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("识别文字").font(.headline)
                Spacer()
                Text("\(model.text.count) / 3000").font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading) {
                        if scene != .active {
                            Label("返回应用查看文字", systemImage: "lock").foregroundStyle(.secondary)
                        } else if model.text.isEmpty {
                            Text("识别到的内容会出现在这里").foregroundStyle(.secondary)
                        } else {
                            Text(model.text).lineSpacing(6).privacySensitive()
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: 168)
                    .onChange(of: model.text) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
                    .onChange(of: scene) { _, value in
                        if value == .active { proxy.scrollTo("bottom", anchor: .bottom) }
                    }
            }
            Text(copyLabel).font(.footnote).foregroundStyle(jade)
            HStack {
                Button { model.copy() } label: {
                    Label(model.copyState == .pending ? "复制文字" : "重新复制", systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity, minHeight: 30)
                }.disabled(model.text.isEmpty || model.phase == .stopping || probe)
                Button("清空") { model.clear() }
                    .frame(minHeight: 30).disabled(!idle || model.text.isEmpty)
            }.buttonStyle(.bordered)
        }.padding(16)
            .background(.background, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(jade.opacity(0.16)))
    }
}
