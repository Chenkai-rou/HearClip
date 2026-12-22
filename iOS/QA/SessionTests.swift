import Foundation
import ScreenCaptureKit

@MainActor private final class FakeClock: SessionClock {
    struct Event {
        let at: UInt64
        let run: @MainActor () -> Void
    }
    var now: UInt64 = 0
    var queue = [Int: Event]()
    private var ticket = 0
    func after(_ ms: UInt64, _ work: @escaping @MainActor () -> Void) -> () -> Void {
        ticket += 1
        let id = ticket
        queue[id] = Event(at: now + ms, run: work)
        return { [weak self] in self?.queue[id] = nil }
    }
    func go(_ t: UInt64) {
        precondition(now <= t)
        while let event = queue.min(by: { $0.value.at < $1.value.at }), event.value.at <= t {
            now = event.value.at
            queue[event.key] = nil
            event.value.run()
        }
        now = t
    }
}
@MainActor private final class FakeSource: PlaybackSession {
    var onResult: ((RecognitionChunk) -> Void)?
    var onSignal: ((Signal) -> Void)?
    var onStatus: ((String) -> Void)?
    var onFailure: ((String) -> Void)?
    var waitsForGrant = false
    var waitsForTail = false
    var grant: CheckedContinuation<Void, Never>?
    var finish: CheckedContinuation<Bool, Never>?
    var stopArguments = [Bool]()
    var aborted = false
    var problem: CaptureProblem?
    func start() async throws {
        if waitsForGrant { await withCheckedContinuation { grant = $0 } }
        if let problem { throw problem }
    }
    func stop(finalize: Bool) async -> Bool {
        stopArguments.append(finalize)
        if waitsForTail { return await withCheckedContinuation { finish = $0 } }
        return true
    }
    func abort() { aborted = true }
    func send(_ text: String) { onResult?(RecognitionChunk(start: 0, end: 3, text: text)) }
}
@main @MainActor struct SessionTests {
    private static var passed = 0
    private static func check(_ value: @autoclosure () -> Bool, _ title: String) {
        guard value() else { print("FAIL", title); exit(1) }
        passed += 1
        print("PASS", title)
    }
    private static func until(_ condition: () -> Bool, line: Int = #line) async {
        for _ in 0..<2000 {
            if condition() { return }
            await Task.yield()
        }
        print("FAIL timeout, SessionTests.swift line", line); exit(1)
    }
    static func main() async {
        let suite = "local.hearclip.qa.\(UUID().uuidString)"
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let clock = FakeClock()
        var writes = [(UInt64, String)]()
        var writeSucceeds = true
        var source = FakeSource()
        var built = 0
        let model = SessionModel(defaults: prefs, clock: clock, write: { value in
            if !writeSucceeds { return .failed }
            writes.append((clock.now, value))
            return .copied
        }, make: { _, _ in built += 1; return source })
        check(!model.live && model.language == .chineseMandarin, "first launch defaults")
        model.start()
        model.start()
        model.choose(.englishUS)
        await until { model.phase == .listening }
        check(built == 1 && model.language == .chineseMandarin, "one start, no active language change")
        source.waitsForTail = true
        model.setLive(true)
        source.send("甲")
        clock.go(50); source.send("甲乙")
        clock.go(150); source.send("甲乙丙")
        clock.go(240); source.send("甲乙丙丁")
        check(clock.queue.count == 1 && writes.count == 1, "one outstanding write, fixed deadline")
        clock.go(250)
        clock.go(300); source.send("甲乙丙丁")
        clock.go(350); source.send("甲乙丙丁戊")
        let cancelled = clock.queue.values.first!.run
        clock.go(400); model.setLive(false)
        clock.go(500); cancelled()
        check(writes.count == 2, "C14 disabled timer ignored")
        clock.go(600); model.setLive(true)
        clock.go(650); source.send("甲乙丙丁戊己")
        let staleTimer = clock.queue.values.first!.run
        let staleResult = source.onResult!, staleError = source.onFailure!
        clock.go(680); model.stop(); model.start(); model.stop()
        await until { source.finish != nil }
        clock.go(700); source.send("甲乙丙丁戊己庚")
        check(writes.count == 3 && model.phase == .stopping && source.stopArguments == [true],
              "C12 drain accepts late text, no early copy")
        clock.go(720); source.finish?.resume(returning: true)
        await until { model.phase == .idle }
        check(writes.map(\.0) == [0,250,600,720] && writes.map(\.1) == ["甲","甲乙丙丁","甲乙丙丁戊","甲乙丙丁戊己庚"],
              "C13 exact four writes including final at 720 ms")
        source = FakeSource(); model.start()
        await until { model.phase == .listening }
        clock.go(900); staleTimer(); staleResult(RecognitionChunk(start: 1, end: 4, text: "旧"))
        staleError("旧来源报错")
        check(model.text.isEmpty && model.warning.isEmpty && model.copiedAt == nil && model.phase == .listening &&
              writes.count == 4, "C12 stale callbacks cannot affect next session")
        source.send("   \n"); model.stop()
        await until { model.phase == .idle }
        check(writes.count == 4 && model.copyState == .empty, "C08 blank stop leaves clipboard")
        source = FakeSource(); source.waitsForGrant = true
        model.start()
        await until { source.grant != nil }
        let late = source.onResult!, old = source
        model.stop()
        await until { model.phase == .idle }
        source = FakeSource(); model.start()
        await until { model.phase == .listening }
        old.grant?.resume()
        await Task.yield()
        late(RecognitionChunk(start: 0, end: 1, text: "迟到"))
        check(old.stopArguments == [false] && model.text.isEmpty && writes.count == 4 && model.phase == .listening,
              "C09 cancelled authorization cannot resume")
        source.send("新")
        source.send("更新")
        let lateWrite = clock.queue.values.first!.run
        source.onFailure?("系统撤销")
        clock.go(1300); lateWrite()
        check(source.aborted && model.phase == .idle && model.warning == "系统撤销" &&
              writes.count == 5 && model.text == "更新", "C16 interrupted, partial retained, no late copy")
        model.copy(); model.clear()
        check(model.text.isEmpty && writes.last?.1 == "更新" && model.copiedAt == nil, "manual copy then clear")
        source = FakeSource(); source.waitsForTail = true
        model.setLive(false); model.start()
        await until { model.phase == .listening }
        source.send("保留")
        model.stop()
        await until { source.finish != nil }
        clock.go(9299)
        check(model.phase == .stopping, "watchdog not triggered early")
        clock.go(9300)
        check(source.aborted && !model.warning.isEmpty && model.phase == .idle && writes.last?.1 == "保留",
              "C15 eight-second watchdog releases UI with warning")
        source.finish?.resume(returning: true)
        await Task.yield()
        check(writes.count == 7, "late finalization ignored")
        source = FakeSource(); model.start()
        await until { model.phase == .listening }
        writeSucceeds = false
        source.send("  测试 \n")
        model.stop()
        await until { model.phase == .idle }
        check(model.copyState == .failed && model.copiedAt == nil && model.text == "测试" && writes.count == 7,
              "C18 no false copy success")
        writeSucceeds = true; model.copy(); model.clear()
        check(writes.count == 8 && writes.last?.1 == "测试" && model.text.isEmpty, "C18 retry and clear")
        source = FakeSource(); model.start()
        await until { model.phase == .listening }
        model.setLive(true); writeSucceeds = false; source.send("重试")
        writeSucceeds = true; source.send("重试")
        check(writes.count == 9, "failed live write does not advance deadline")
        source.send("第二条")
        model.copy(); clock.go(9550)
        check(writes.count == 10 && writes.last?.1 == "第二条", "manual copy cancels pending write")
        model.stop()
        await until { model.phase == .idle }
        check(writes.count == 11 && writes.last?.1 == "第二条", "final copy even without change")
        source = FakeSource(); model.start()
        await until { model.phase == .listening }
        model.setForeground(false); source.send("后台")
        model.stop()
        await until { model.phase == .idle }
        check(model.copyState == .pending && writes.count == 11, "background stop defers copy")
        model.setForeground(true); clock.go(10000)
        check(writes.count == 11, "return to foreground never replays")
        model.copy()
        check(writes.count == 12 && writes.last?.1 == "后台", "foreground one-tap copy")
        source = FakeSource(); model.start(.probe)
        await until { model.phase == .listening }
        source.send("检测不可转写")
        source.onSignal?(Signal(rate: 16000, frames: 64000, audible: 32000, db: -96, low: true, high: true, gaps: 0))
        model.stop()
        await until { model.phase == .idle }
        check(model.status.contains("两段") && model.text == "后台" && writes.count == 12 && source.stopArguments == [false],
              "probe never transcribes or overwrites")
        source = FakeSource(); source.problem = CaptureProblem("资源不可用")
        model.start()
        await until { model.phase == .idle }
        check(model.warning == "资源不可用" && source.aborted && writes.count == 12, "resource failure isolated")
        source = FakeSource(); model.start()
        await until { model.phase == .listening }
        model.setLive(false); source.send("中断"); model.interrupt()
        check(model.phase == .idle && model.text == "中断" && source.aborted && writes.count == 12, "forced exit skips final copy")
        model.choose(.englishUS); model.setLive(true)
        let fresh = SessionModel(defaults: prefs, clock: clock, write: { _ in .failed }, make: { _, _ in FakeSource() })
        check(fresh.language == .englishUS && !fresh.live && fresh.text.isEmpty, "only language persists")
        var buffer = TranscriptBuffer()
        buffer.update(start: 0, end: 2, text: "保留")
        for bad in [Double.nan, Double.infinity, -Double.infinity] {
            buffer.update(start: bad, end: 3, text: "无效")
            buffer.update(start: 1, end: bad, text: "无效")
            buffer.clear(through: bad)
        }
        check(buffer.snapshot(at: 4) == "保留", "non-finite ranges ignored")
        let declined = SCStreamError(.userDeclined)
        let other = SCStreamError(.failedToStart)
        check(PlaybackCapture.problem(declined, stage: "启动").message.contains("未授权") &&
              !PlaybackCapture.problem(other, stage: "启动").message.contains("未授权"), "explicit denial only")
        print("PASS", passed, "session and state checks")
    }
}
