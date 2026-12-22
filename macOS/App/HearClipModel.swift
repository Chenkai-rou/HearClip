import Combine
import AppKit

@MainActor
final class HearClipModel: ObservableObject {
    enum Phase { case idle, preparing, listening, stopping }
    @Published var phase: Phase = .idle
    @Published var text = ""
    @Published var status = "就绪。开始监听后，只识别电脑播放的声音。"
    @Published var isError = false
    @Published var continuousCopy = false {
        didSet {
            if continuousCopy { scheduleCopy() }
            else { cancelScheduledCopy() }
        }
    }
    @Published private(set) var recognitionLanguage: RecognitionLanguage
    @Published private(set) var startShortcut: Shortcut
    @Published private(set) var stopShortcut: Shortcut
    @Published var shortcutTarget: Int?
    @Published private(set) var shortcutsEnabled = false
    @Published private(set) var shortcutWarning: String?
    @Published var copiedAt: Date?
    private var transcript = TranscriptBuffer()
    private var latestTime = 0.0
    private let defaults: UserDefaults
    private let pasteboard: NSPasteboard
    private let makeSession: @MainActor (RecognitionLanguage) -> any SpeechSession
    private var session: (any SpeechSession)?
    private var startTask: Task<Void, Never>?
    private var copyTask: Task<Void, Never>?
    private var nextCopyTime: ContinuousClock.Instant?
    private var lastLiveText: String?
    private let hotkeys = GlobalHotkeys()
    private var keyMonitor: Any?

    init(defaults: UserDefaults = .standard, pasteboard: NSPasteboard = .general,
         makeSession: @escaping @MainActor (RecognitionLanguage) -> any SpeechSession = { SystemSpeechSession(language: $0) }) {
        self.defaults = defaults
        self.pasteboard = pasteboard
        self.makeSession = makeSession
        recognitionLanguage = RecognitionLanguage(rawValue: defaults.string(forKey: "recognitionLanguage") ?? "") ?? .chineseMandarin
        startShortcut = Shortcut.load("startShortcut", fallback: .startDefault, defaults: defaults)
        stopShortcut = Shortcut.load("stopShortcut", fallback: .stopDefault, defaults: defaults)
        hotkeys.onStart = { [weak self] in
            guard let self, self.shortcutTarget == nil else { return }
            self.start()
        }
        hotkeys.onStop = { [weak self] in
            guard let self, self.shortcutTarget == nil else { return }
            self.stop()
        }
        if defaults.object(forKey: "shortcutsEnabled") as? Bool ?? true {
            applyHotkeys(enabled: true, start: startShortcut, stop: stopShortcut)
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let consume = MainActor.assumeIsolated { () -> Bool in
                guard let self, let target = self.shortcutTarget else { return false }
                if event.keyCode == 53 { self.shortcutTarget = nil; return true }
                guard !event.isARepeat, let candidate = Shortcut.from(event: event) else { return true }
                self.saveShortcuts(start: target == 1 ? candidate : self.startShortcut,
                                   stop: target == 2 ? candidate : self.stopShortcut)
                return true
            }
            return consume ? nil : event
        }
    }

    // A failed rebind may have restored the previous pair. Only Carbon's actual
    // registration state should drive the window, menu and saved switch.
    @discardableResult
    private func applyHotkeys(enabled: Bool, start: Shortcut, stop: Shortcut) -> Bool {
        defer {
            shortcutsEnabled = hotkeys.isRegistered
            defaults.set(shortcutsEnabled, forKey: "shortcutsEnabled")
        }
        do {
            if enabled { try hotkeys.configure(start: start, stop: stop) }
            else { hotkeys.disable() }
            shortcutWarning = nil
            return true
        } catch {
            shortcutWarning = error.localizedDescription + (hotkeys.isRegistered
                ? "原快捷键仍有效。" : "全局快捷键已关闭，解决冲突后请重新启用。")
            return false
        }
    }

    func saveShortcuts(start: Shortcut, stop: Shortcut) {
        shortcutTarget = nil
        guard start.keyCode != stop.keyCode || start.modifiers != stop.modifiers else {
            shortcutWarning = "开始和结束不能使用同一个快捷键。"
            return
        }
        guard applyHotkeys(enabled: shortcutsEnabled, start: start, stop: stop) else { return }
        startShortcut = start
        stopShortcut = stop
        start.save("startShortcut", defaults: defaults)
        stop.save("stopShortcut", defaults: defaults)
        status = shortcutsEnabled ? "快捷键已保存，在其他应用前台也能使用。" : "快捷键已保存。开启全局快捷键后生效。"
        isError = false
    }

    func setShortcutsEnabled(_ enabled: Bool) {
        shortcutTarget = nil
        guard applyHotkeys(enabled: enabled, start: startShortcut, stop: stopShortcut) else { return }
        status = enabled ? "全局快捷键已启用。" : "全局快捷键已关闭。"
        isError = false
    }

    func setRecognitionLanguage(_ language: RecognitionLanguage) {
        guard phase == .idle else { return }
        recognitionLanguage = language
        defaults.set(language.rawValue, forKey: "recognitionLanguage")
        status = "已切换到\(language.displayName)，下次监听使用此语言。"
        isError = false
    }

    func start() {
        guard phase == .idle else { return }
        isError = false
        cancelScheduledCopy()
        transcript = TranscriptBuffer()
        latestTime = 0
        text = ""
        copiedAt = nil
        phase = .preparing
        let current = makeSession(recognitionLanguage)
        session = current
        current.onStatus = { [weak self, weak current] status in
            guard let self, let current, self.session === current, self.phase != .stopping else { return }
            self.status = status
        }
        current.onChunk = { [weak self, weak current] chunk in
            guard let self, let current, self.session === current else { return }
            self.transcript.update(start: chunk.start, end: chunk.end, text: chunk.text)
            self.latestTime = max(self.latestTime, chunk.end)
            self.text = self.transcript.snapshot(at: self.latestTime)
            self.scheduleCopy()
        }
        current.onFailure = { [weak self, weak current] message in
            guard let self, let current, self.session === current, self.phase != .stopping else { return }
            self.fail(message)
        }
        startTask = Task {
            do {
                try await current.start()
                guard self.session === current, !Task.isCancelled else { return }
                self.phase = .listening
                self.scheduleCopy()
            } catch {
                guard self.session === current, !Task.isCancelled else { return }
                if error is CancellationError { self.stop() }
                else { self.fail(HearClipError.startupMessage(for: error)) }
            }
        }
    }

    func stop() {
        guard phase == .listening || phase == .preparing, let current = session else { return }
        let wasPreparing = phase == .preparing
        phase = .stopping
        status = wasPreparing ? "正在取消…" : "正在收尾识别，随后自动复制…"
        cancelScheduledCopy()
        if wasPreparing { startTask?.cancel() }
        Task {
            await current.stop(finalize: !wasPreparing)
            guard session === current else { return }
            session = nil
            phase = .idle
            if wasPreparing { status = "已取消，剪贴板未改动。"; return }
            copy()
            if current.finalizationIncomplete {
                status += "（收尾识别未完整完成，请检查末尾文字。）"
            }
        }
    }

    private func fail(_ message: String) {
        let current = session
        session = nil
        startTask?.cancel(); cancelScheduledCopy()
        phase = .idle
        status = message
        isError = true
        Task { await current?.stop(finalize: false) }
    }

    private func cancelScheduledCopy() {
        copyTask?.cancel()
        copyTask = nil
        nextCopyTime = nil
        lastLiveText = nil
    }

    // Write the first result immediately. While speech keeps changing, one
    // pending write takes the latest text without moving its deadline.
    private func scheduleCopy() {
        guard continuousCopy, phase == .listening, !text.isEmpty,
              text != lastLiveText, copyTask == nil else { return }
        guard let deadline = nextCopyTime, deadline > .now else {
            copyLatestText()
            return
        }
        copyTask = Task { [weak self] in
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.copyTask = nil
            self.copyLatestText()
        }
    }

    private func copyLatestText() {
        guard continuousCopy, phase == .listening, text != lastLiveText else { return }
        if writeClipboard() {
            lastLiveText = text
            nextCopyTime = .now.advanced(by: .milliseconds(250))
        }
    }

    @discardableResult
    private func writeClipboard() -> Bool {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return false }
        pasteboard.clearContents()
        guard pasteboard.setString(value, forType: .string) else { return false }
        copiedAt = Date()
        return true
    }

    func copy() {
        cancelScheduledCopy()
        if writeClipboard() {
            status = "文字已复制。到 DeepSeek 输入框按 ⌘V 粘贴。"
            isError = false
        } else if text.isEmpty {
            status = "没有识别到可复制的文字，剪贴板未改动。"
        } else {
            status = "写入剪贴板失败，请点“重新复制”。"
            isError = true
        }
    }

    func clear() {
        guard phase == .idle else { return }
        transcript = TranscriptBuffer(); text = ""; latestTime = 0; copiedAt = nil
        status = "已清空文字，剪贴板未改动。"; isError = false
    }

    func quit() {
        if phase == .idle { NSApp.terminate(nil); return }
        guard phase != .stopping else { status = "正在收尾，请稍后退出。"; return }
        phase = .stopping
        startTask?.cancel(); cancelScheduledCopy()
        let current = session
        session = nil
        Task { await current?.stop(finalize: false); NSApp.terminate(nil) }
    }
}
