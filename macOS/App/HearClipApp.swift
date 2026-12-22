import SwiftUI
import AppKit

struct MainView: View {
    @ObservedObject var model: HearClipModel
    private var previewHint: String {
        let instructions = model.shortcutsEnabled
            ? "让 DeepSeek 或腾讯会议保持在前台，用全局快捷键控制即可。"
            : "可用窗口或菜单栏控制监听。要在其他应用中按键控制，请先启用全局快捷键。"
        return "识别文字会出现在这里。\n\n" + instructions
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                Image(systemName: "waveform").font(.system(size: 30, weight: .medium)).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 5) {
                    Text("听题剪贴板").font(.title2.bold())
                    Text("系统声音 → 中/英文文字 → 剪贴板").foregroundStyle(.secondary)
                }
                Spacer()
                if model.phase == .preparing || model.phase == .stopping { ProgressView().controlSize(.small) }
            }
            HStack(spacing: 10) {
                Button { model.start() } label: { Label("开始监听", systemImage: "record.circle") }
                    .buttonStyle(.borderedProminent).disabled(model.phase != .idle)
                Button { model.stop() } label: { Label("结束并复制", systemImage: "stop.fill") }
                    .disabled(model.phase != .listening && model.phase != .preparing)
                Spacer()
                Button("重新复制") { model.copy() }.disabled(model.text.isEmpty)
                Button("清空") { model.clear() }.disabled(model.phase != .idle || model.text.isEmpty)
            }
            HStack {
                Text("识别语言")
                Picker("识别语言", selection: Binding(
                    get: { model.recognitionLanguage },
                    set: { model.setRecognitionLanguage($0) }
                )) {
                    ForEach(RecognitionLanguage.allCases) { language in
                        Text(language.displayName).tag(language)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 300)
                .disabled(model.phase != .idle)
                Spacer()
                Text("开始前选择").font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: model.isError ? "exclamationmark.triangle.fill" : model.phase == .listening ? "waveform.circle.fill" : "info.circle")
                    .foregroundStyle(model.isError ? Color.orange : model.phase == .listening ? Color.green : Color.secondary)
                Text(model.status).font(.callout).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            ScrollView {
                Text(model.text.isEmpty ? previewHint : model.text)
                    .font(.system(size: 17)).lineSpacing(7).foregroundStyle(model.text.isEmpty ? .secondary : .primary)
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .topLeading).padding(14)
            }
            .frame(minHeight: 180).background(.background, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(.quaternary))
            GroupBox("全局快捷键 · 后台也生效") {
                Toggle("启用全局快捷键", isOn: Binding(get: { model.shortcutsEnabled }, set: { model.setShortcutsEnabled($0) })).padding(.top, 5)
                HStack {
                    Text("开始")
                    Button(model.shortcutTarget == 1 ? "请按新快捷键…" : model.startShortcut.label) { model.shortcutTarget = 1 }.frame(minWidth: 100).disabled(model.phase != .idle)
                    Spacer()
                    Text("结束并复制")
                    Button(model.shortcutTarget == 2 ? "请按新快捷键…" : model.stopShortcut.label) { model.shortcutTarget = 2 }.frame(minWidth: 100).disabled(model.phase != .idle)
                }.padding(8)
                Text("点击按键修改；支持单独的 1 / 2，其他键需配合 ⌃、⌥ 或 ⌘；Esc 取消。")
                    .font(.caption).foregroundStyle(.secondary).padding(.bottom, 5)
                if let warning = model.shortcutWarning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 5)
                } else {
                    Text("启用单独 1 / 2 时会占用数字输入；用完请关闭此开关，或改成组合键。")
                        .font(.caption).foregroundStyle(.orange).padding(.bottom, 5)
                }
            }
            Toggle("监听过程中也持续更新剪贴板", isOn: $model.continuousCopy).font(.callout)
                .help("首次识别到文字时立即复制。连续出字时约每 0.25 秒更新一次，结束时复制最终结果。")
            Text("默认结束后才复制；每次开始都会清空上一段文字，最多保留最近 3000 字。中文和英文需在开始前选择主语言。仅采集系统音频，不使用麦克风、不保存录音、不自动发送。关闭窗口后仍可从菜单栏控制。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(24).frame(minWidth: 620, minHeight: 600)
    }
}

@main
struct HearClipApp: App {
    @StateObject private var model = HearClipModel()
    @Environment(\.openWindow) private var openWindow
    var body: some Scene {
        Window("听题剪贴板", id: "main") { MainView(model: model) }
            .defaultSize(width: 660, height: 650)
            .commands { CommandGroup(replacing: .appTermination) { Button("退出听题剪贴板") { model.quit() }.keyboardShortcut("q") } }
        MenuBarExtra {
            Button("显示窗口") { openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) }
            Divider()
            Button(model.shortcutsEnabled ? "开始监听  \(model.startShortcut.label)" : "开始监听") { model.start() }
                .disabled(model.phase != .idle)
            Button(model.shortcutsEnabled ? "结束并复制  \(model.stopShortcut.label)" : "结束并复制") { model.stop() }
                .disabled(model.phase != .listening && model.phase != .preparing)
            Button("重新复制") { model.copy() }.disabled(model.text.isEmpty)
            Toggle("启用全局快捷键", isOn: Binding(get: { model.shortcutsEnabled }, set: { model.setShortcutsEnabled($0) }))
            if let warning = model.shortcutWarning { Text(warning) }
            Divider()
            Text(model.status)
            Button("退出") { model.quit() }
        } label: { Image(systemName: model.phase == .listening ? "record.circle.fill" : "waveform") }
    }
}
