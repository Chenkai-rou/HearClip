import AppKit
import Carbon
import ScreenCaptureKit

@MainActor
private final class TestSession: SpeechSession {
    var finalizationIncomplete = false
    var onChunk: ((RecognitionChunk) -> Void)?
    var onStatus: ((String) -> Void)?
    var onFailure: ((String) -> Void)?
    var failure: Error?
    var finalText: String?

    func start() async throws {
        if let failure { throw failure }
    }
    func stop(finalize: Bool) async {
        if finalize, let finalText { emit(finalText) }
    }
    func emit(_ text: String) {
        onChunk?(RecognitionChunk(start: 0, end: 1, text: text))
    }
}

@main @MainActor
private struct AppChecks {
    static var checks = 0
    static var failures = 0
    static func check(_ passed: Bool, _ name: String, line: UInt = #line) {
        checks += 1
        if !passed {
            failures += 1
            print("FAIL \(line): \(name)")
        }
    }

    static func waitFor(_ condition: () -> Bool) async {
        let limit = ContinuousClock.now.advanced(by: .seconds(2))
        while !condition(), ContinuousClock.now < limit {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    static func hotkeys(_ defaults: UserDefaults, _ board: NSPasteboard) throws {
        // Use uncommon chords and release them before the async tests.
        let mods = UInt32(controlKey | optionKey | shiftKey | cmdKey)
        let a = Shortcut(keyCode: 0, modifiers: mods, keyLabel: "A")
        let b = Shortcut(keyCode: 11, modifiers: mods, keyLabel: "B")
        let c = Shortcut(keyCode: 8, modifiers: mods, keyLabel: "C")
        let d = Shortcut(keyCode: 2, modifiers: mods, keyLabel: "D")
        a.save("startShortcut", defaults: defaults)
        b.save("stopShortcut", defaults: defaults)

        if CommandLine.arguments.contains("--check-conflict") {
            let child = HearClipModel(defaults: defaults, pasteboard: board)
            check(!child.shortcutsEnabled && child.shortcutWarning?.contains(b.label) == true,
                  "another process already owns the stop key")
            return
        }
        let owner = GlobalHotkeys()
        defer { owner.disable() }
        try owner.configure(start: c, stop: b)
        let otherProcess = Process()
        otherProcess.executableURL = Bundle.main.executableURL
        otherProcess.arguments = ["--check-conflict"]
        try otherProcess.run()
        otherProcess.waitUntilExit()
        check(otherProcess.terminationStatus == 0, "cross-process hotkey conflict")
        let model = HearClipModel(defaults: defaults, pasteboard: board)
        defer { model.setShortcutsEnabled(false) }
        check(!model.shortcutsEnabled && model.shortcutWarning != nil, "startup conflict")
        check(defaults.object(forKey: "shortcutsEnabled") as? Bool == false, "persist actual state")
        model.setRecognitionLanguage(.englishUS)
        check(model.shortcutWarning != nil, "language switch retains conflict")
        model.setShortcutsEnabled(true)
        check(!model.shortcutsEnabled, "retry while conflict still present")
        owner.disable()
        try owner.configure(start: c, stop: d)
        model.setShortcutsEnabled(true)
        check(model.shortcutsEnabled && model.shortcutWarning == nil, "retry succeeds")
        model.saveShortcuts(start: a, stop: c)
        check(model.shortcutsEnabled && model.shortcutWarning != nil, "failed rebind restores pair")
        check(model.stopShortcut == b && Shortcut.load("stopShortcut", fallback: .stopDefault, defaults: defaults) == b,
              "failed rebind preserves saved pair")
        owner.disable()
        do {
            try owner.configure(start: c, stop: b)
            check(false, "original binding should still be registered")
        } catch { check(!owner.isRegistered, "no partial registration") }
        model.setShortcutsEnabled(false)
        try owner.configure(start: a, stop: b)
        check(!model.shortcutsEnabled && model.shortcutWarning == nil, "disable releases both keys")
        model.saveShortcuts(start: c, stop: d)
        check(!model.shortcutsEnabled && model.status.contains("开启"), "saving while disabled stays disabled")
    }

    static func copying(_ defaults: UserDefaults, _ board: NSPasteboard) async throws {
        var session = TestSession()
        let model = HearClipModel(defaults: defaults, pasteboard: board) { _ in session }
        func value() -> String? { board.string(forType: .string) }
        board.clearContents()
        board.setString("保留", forType: .string)
        model.start()
        await waitFor { model.phase == .listening }
        session.emit("开头")
        check(value() == "保留", "default only copies on stop")
        model.continuousCopy = true
        check(value() == "开头", "enable flushes existing text immediately")
        let before = board.changeCount
        session.emit("开头")
        try await Task.sleep(for: .milliseconds(300))
        check(board.changeCount == before, "ignore duplicate text")
        session.emit("连续0")
        check(value() == "连续0", "first result after pause is immediate")
        var observed = Set<String>()
        for i in 1...12 {
            session.emit("连续\(i)")
            try await Task.sleep(for: .milliseconds(65))
            if let current = value() { observed.insert(current) }
        }
        check(observed.count >= 3 && observed.count < 12, "coalesce changes without waiting for silence")
        await waitFor { value() == "连续12" }
        check(value() == "连续12", "latest result is delivered")
        session.emit("切换前内容")
        session.emit("取消待复制")
        model.continuousCopy = false
        let frozen = board.changeCount
        try await Task.sleep(for: .milliseconds(320))
        check(board.changeCount == frozen, "no delayed copy after switch off")
        model.continuousCopy = true
        check(value() == "取消待复制", "re-enable immediately flushes the latest text")
        session.emit("待修订")
        session.finalText = "修订完成"
        model.stop()
        await waitFor { model.phase == .idle }
        check(value() == "修订完成", "stop copies finalized result")
        let old = session
        session = TestSession()
        model.start()
        await waitFor { model.phase == .listening }
        old.emit("过期")
        check(model.text.isEmpty && value() == "修订完成", "late callback from old session")
        session.emit("新会话")
        check(value() == "新会话", "new session first result immediate")
        session.emit("中断前的变化")
        session.onFailure?("模拟中断")
        try await Task.sleep(for: .milliseconds(320))
        check(model.isError && value() == "新会话", "failure cancels pending write")
        model.copy()
        check(value() == "中断前的变化", "manual copy after failure")
        session = TestSession()
        model.start()
        await waitFor { model.phase == .listening }
        model.stop()
        await waitFor { model.phase == .idle }
        check(value() == "中断前的变化", "empty session preserves clipboard")
        model.continuousCopy = false
        session = TestSession()
        model.start()
        await waitFor { model.phase == .listening }
        session.emit("普通模式")
        try await Task.sleep(for: .milliseconds(320))
        check(value() == "中断前的变化", "normal mode does not overwrite clipboard while listening")
        model.stop()
        await waitFor { model.phase == .idle }
        check(value() == "普通模式", "normal mode copies at stop")
    }

    static func errors(_ defaults: UserDefaults, _ board: NSPasteboard) async {
        let offline = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet,
                              userInfo: [NSLocalizedDescriptionKey: "测试网络中断"])
        let cases: [(Error, String, Bool)] = [
            (HearClipError.resources(.englishUS, offline), "英文语音资源", false),
            (HearClipError.recognizer(.chineseMandarin, offline), "中文语音识别初始化", false),
            (HearClipError.message("未找到显示器"), "未找到显示器", false),
            (NSError(domain: SCStreamErrorDomain, code: SCStreamError.Code.userDeclined.rawValue), "系统设置", true),
            (NSError(domain: SCStreamErrorDomain, code: SCStreamError.Code.failedToStart.rawValue), "系统声音采集", false),
            (NSError(domain: "Other", code: SCStreamError.Code.userDeclined.rawValue), "启动失败", false)
        ]
        for (error, expected, permission) in cases {
            let session = TestSession()
            session.failure = error
            let model = HearClipModel(defaults: defaults, pasteboard: board) { _ in session }
            model.start()
            await waitFor { model.phase == .idle }
            check(model.isError && model.status.contains(expected), "specific reason: \(expected)")
            check(model.status.contains("屏幕与系统音频录制") == permission, "permission hint: \(expected)")
        }
        let session = TestSession()
        session.failure = CancellationError()
        let model = HearClipModel(defaults: defaults, pasteboard: board) { _ in session }
        model.start()
        await waitFor { model.phase == .idle }
        check(!model.isError && model.status.contains("已取消"), "cancellation is not a permission error")
    }

    static func run() async throws {
        _ = NSApplication.shared
        let name = "local.hearclip.checks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        let board = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            defaults.removePersistentDomain(forName: name)
        }
        try hotkeys(defaults, board)
        if CommandLine.arguments.contains("--check-conflict") { return }
        try await copying(defaults, board)
        await errors(defaults, board)
    }

    static func main() async {
        do { try await run() }
        catch { print("FAIL: \(error.localizedDescription)"); exit(1) }
        print(failures == 0 ? "PASS: \(checks) app checks" : "FAILED: \(failures)/\(checks) checks")
        if failures != 0 { exit(1) }
    }
}
