import Foundation
import Combine

struct RecognitionChunk: Sendable {
    let start: Double
    let end: Double
    let text: String
}
enum Mode: Equatable { case listen, probe, currentAppProbe }
enum CopyOutcome: Equatable { case none, copied, pending, failed, empty }
enum Phase: Equatable { case idle, preparing, listening, stopping }

@MainActor protocol PlaybackSession: AnyObject {
    var onResult: ((RecognitionChunk) -> Void)? { get set }
    var onSignal: ((Signal) -> Void)? { get set }
    var onStatus: ((String) -> Void)? { get set }
    var onFailure: ((String) -> Void)? { get set }
    func start() async throws
    func stop(finalize: Bool) async -> Bool
    func abort()
}
@MainActor protocol SessionClock {
    var now: UInt64 { get }
    func after(_ ms: UInt64, _ work: @escaping @MainActor () -> Void) -> () -> Void
}
@MainActor struct DeviceClock: SessionClock {
    var now: UInt64 { DispatchTime.now().uptimeNanoseconds / 1_000_000 }
    func after(_ ms: UInt64, _ work: @escaping @MainActor () -> Void) -> () -> Void {
        let task = Task { @MainActor in
            do { try await Task.sleep(nanoseconds: ms * 1_000_000) } catch { return }
            if !Task.isCancelled { work() }
        }
        return { task.cancel() }
    }
}

@MainActor final class SessionModel: ObservableObject {
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var mode: Mode = .listen
    @Published private(set) var language: RecognitionLanguage
    @Published private(set) var live = false
    @Published private(set) var text = ""
    @Published private(set) var status = "准备就绪"
    @Published private(set) var warning = ""
    @Published private(set) var signal: Signal?
    @Published private(set) var copiedAt: Date?
    @Published private(set) var copyState: CopyOutcome = .none
    private var clock: any SessionClock
    private let defaults: UserDefaults
    private let write: (String) -> CopyOutcome
    private let make: (RecognitionLanguage, Mode) -> any PlaybackSession
    private var current: (any PlaybackSession)?
    private var starter: Task<Void, Never>?
    private var timer: (() -> Void)?
    private var watchdog: (() -> Void)?
    private var epoch: UInt64 = 0
    private var edit: UInt64 = 0
    private var due: UInt64 = 0
    private var lastLive: String?
    private var buffer = TranscriptBuffer()
    private var finalizing = false
    private var foreground = true

    init(defaults: UserDefaults = .standard, clock: (any SessionClock)? = nil,
         write: @escaping (String) -> CopyOutcome,
         make: @escaping (RecognitionLanguage, Mode) -> any PlaybackSession) {
        self.defaults = defaults
        self.clock = clock ?? DeviceClock()
        self.write = write
        self.make = make
        self.language = RecognitionLanguage(rawValue: defaults.string(forKey: "language") ?? "") ?? .chineseMandarin
    }

    func choose(_ language: RecognitionLanguage) {
        guard phase == .idle else { return }
        self.language = language
        defaults.set(language.rawValue, forKey: "language")
    }
    func setLive(_ enabled: Bool) {
        guard live != enabled else { return }
        live = enabled
        if enabled { schedule() } else { cancelWrite() }
    }
    func setForeground(_ value: Bool) {
        foreground = value
        if !value {
            cancelWrite()
            if phase == .listening && live && !text.isEmpty && mode == .listen { copyState = .pending }
        }
        // Do not replay a missed background write on activation.
    }
    private func owns(_ id: UInt64) -> Bool { epoch == id && current != nil }
    private func resetText() {
        buffer = TranscriptBuffer()
        text = ""
        copiedAt = nil
        copyState = .none
    }
    func clear() {
        guard phase == .idle else { return }
        cancelWrite()
        resetText()
        warning = ""
        signal = nil
        status = "已清空文字，剪贴板未改动"
    }
    func start(_ mode: Mode = .listen) {
        guard phase == .idle else { return }
        epoch &+= 1
        let id = epoch
        cancelWrite()
        self.mode = mode
        if mode == .listen { resetText() }
        finalizing = false
        signal = nil
        warning = ""
        phase = .preparing
        status = "准备系统声音采集…"
        let session = make(language, mode)
        current = session
        session.onStatus = { [weak self] message in
            guard let self, self.owns(id), self.phase != .stopping else { return }
            self.status = message
        }
        session.onResult = { [weak self] chunk in
            guard let self, self.owns(id), self.mode == .listen,
                  self.phase == .listening || self.finalizing else { return }
            self.buffer.update(start: chunk.start, end: chunk.end, text: chunk.text)
            self.text = self.buffer.snapshot(at: chunk.end)
            self.schedule()
        }
        session.onSignal = { [weak self] value in
            guard let self, self.owns(id) else { return }
            self.signal = value
        }
        session.onFailure = { [weak self] message in self?.fail(id, message) }
        starter = Task { [weak self] in
            do {
                try await session.start()
                guard let self, self.owns(id), self.phase == .preparing, !Task.isCancelled else { return }
                self.phase = .listening
                self.status = mode == .listen ? "正在监听，请播放要转写的内容" :
                    (mode == .probe ? "请切到目标应用并播放测试音" : "本应用范围对照，不能证明可捕获其他应用")
            } catch is CancellationError {
                guard let self, self.owns(id), self.phase == .preparing else { return }
                self.stop()
            } catch { self?.fail(id, error.localizedDescription) }
        }
    }
    func stop() {
        guard phase == .preparing || phase == .listening, let session = current else { return }
        let id = epoch
        let wasPreparing = phase == .preparing
        let flush = !wasPreparing && mode == .listen
        finalizing = flush
        phase = .stopping
        status = flush ? "正在收齐末句…" : "正在停止…"
        cancelWrite()
        if wasPreparing { starter?.cancel() }
        watchdog = clock.after(8000) { [weak self, weak session] in
            guard let self, self.owns(id), self.phase == .stopping else { return }
            session?.abort()
            self.complete(id, intact: false, cancelled: wasPreparing)
        }
        Task { [weak self] in
            let intact = await session.stop(finalize: flush)
            self?.complete(id, intact: intact, cancelled: wasPreparing)
        }
    }
    private func complete(_ id: UInt64, intact: Bool, cancelled: Bool) {
        guard owns(id), phase == .stopping else { return }
        detach()
        if cancelled { status = "已取消，剪贴板未改动"; return }
        if mode != .listen {
            if mode == .currentAppProbe { status = "本应用范围对照已结束" }
            else if signal?.high == true { status = "收到先低后高的两段测试音" }
            else { status = (signal?.audible ?? 0) > 0 ? "收到播放信号，请核对来源" : "未检测到有效播放声，请检查来源及播放状态" }
            if !intact { warning = "检测结束不完整，请检查系统共享状态。" }
            return
        }
        if !intact { warning = "收尾未完整完成，请检查末句。" }
        status = text.isEmpty ? "没有识别到文字，剪贴板未改动" : "本次转写已结束"
        copy()
    }
    private func detach() {
        watchdog?(); watchdog = nil
        starter?.cancel(); starter = nil
        current?.onResult = nil; current?.onStatus = nil; current?.onFailure = nil; current?.onSignal = nil
        current = nil
        finalizing = false
        phase = .idle
    }
    private func fail(_ id: UInt64, _ message: String) {
        guard owns(id) else { return }
        let session = current
        cancelWrite()
        detach()
        session?.abort()
        warning = message
        status = text.isEmpty ? "已停止" : "已停止，现有文字可重新复制"
    }
    func interrupt() {
        if current != nil { fail(epoch, "监听已中断，剪贴板未补写。") }
    }
    private func cancelWrite() {
        edit &+= 1
        timer?(); timer = nil
        due = 0; lastLive = nil
    }
    private func schedule() {
        guard live, mode == .listen, phase == .listening, !text.isEmpty,
              text != lastLive, timer == nil else { return }
        guard foreground else { copyState = .pending; return }
        let now = clock.now
        if due <= now { put(live: true); return }
        let token = edit, id = epoch
        timer = clock.after(due - now) { [weak self] in
            guard let self, self.epoch == id, self.edit == token,
                  self.phase == .listening, self.live else { return }
            self.timer = nil
            if self.text != self.lastLive { self.put(live: true) }
        }
    }
    private func put(live: Bool) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { copyState = .empty; return }
        guard foreground else { copyState = .pending; return }
        copyState = write(value)
        if copyState == .copied {
            copiedAt = Date()
            if live { lastLive = text; due = clock.now + 250 }
        }
    }
    func copy() { cancelWrite(); put(live: false) }
}
