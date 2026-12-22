import Foundation
import ScreenCaptureKit

/// The chooser is retained for one authorization only. Late callbacks never install
/// a filter into the next session. An existing stream cannot be silently retargeted.
@MainActor private final class CapturePicker: NSObject, SCContentSharingPickerObserver {
    private var waiting: CheckedContinuation<SCContentFilter, Error>?
    private var active = false
    func choose(currentOnly: Bool) async throws -> SCContentFilter {
        try Task.checkCancellation()
        let picker = SCContentSharingPicker.shared
        guard picker.isAvailable else { throw CaptureProblem("当前设备或系统策略不允许使用屏幕共享。") }
        #if os(iOS)
        var configuration = SCContentSharingPickerConfiguration()
        configuration.showsMicrophoneControl = false
        configuration.showsCameraControl = false
        picker.defaultConfiguration = configuration
        #endif
        picker.add(self)
        picker.isActive = true
        active = true
        return try await withCheckedThrowingContinuation { continuation in
            waiting = continuation
            #if os(iOS)
            if currentOnly { picker.presentForCurrentApplication() } else { picker.present() }
            #else
            // Mac builds are for non-interactive QA only.
            resolve(.failure(CaptureProblem("请在 iOS 真机检查系统选择器。")))
            #endif
        }
    }
    private func resolve(_ result: Result<SCContentFilter, Error>) {
        let waiter = waiting
        waiting = nil
        waiter?.resume(with: result)
    }
    func close() {
        guard active else { return }
        active = false
        let picker = SCContentSharingPicker.shared
        picker.remove(self)
        picker.isActive = false
        resolve(.failure(CancellationError()))
    }
    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker,
                                          didCancelFor stream: SCStream?) {
        guard stream == nil else { return }
        Task { @MainActor [weak self] in self?.resolve(.failure(CancellationError())) }
    }
    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker,
                                          didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        guard stream == nil else { return }
        Task { @MainActor [weak self] in self?.resolve(.success(filter)) }
    }
    nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
        let problem = PlaybackCapture.problem(error, stage: "系统选择器启动失败")
        Task { @MainActor [weak self] in self?.resolve(.failure(problem)) }
    }
}

@MainActor final class PlaybackCapture: PlaybackSession {
    var onResult: ((RecognitionChunk) -> Void)?
    var onSignal: ((Signal) -> Void)?
    var onStatus: ((String) -> Void)?
    var onFailure: ((String) -> Void)?
    private let language: RecognitionLanguage
    private let mode: Mode
    private let picker = CapturePicker()
    private var stream: SCStream?
    private var receiver: AudioReceiver?
    private var speech: SpeechPipeline?
    private var stopped = false
    private var lastReading: Signal?
    private var noFrames: Task<Void, Never>?

    init(language: RecognitionLanguage, mode: Mode) {
        self.language = language
        self.mode = mode
    }
    nonisolated static func problem(_ error: Error, stage: String) -> CaptureProblem {
        if let capture = error as? SCStreamError, capture.code == .userDeclined {
            return CaptureProblem("系统未授权采集。请重新开始并在系统选择器中允许共享。")
        }
        return CaptureProblem("\(stage)（\((error as NSError).code)），请检查系统共享状态。")
    }
    private func checkActive() throws {
        try Task.checkCancellation()
        if stopped { throw CancellationError() }
    }
    func start() async throws {
        try checkActive()
        if mode == .listen {
            let engine = try await SpeechPipeline.prepare(language, allowInstall: true) { [weak self] line in
                self?.onStatus?(line)
            }
            try checkActive()
            speech = engine
            engine.onResult = { [weak self] chunk in self?.onResult?(chunk) }
            engine.onFailure = { [weak self] line in self?.onFailure?(line) }
        }
        onStatus?(mode == .currentAppProbe ? "请确认仅共享此应用" : "请在系统选择器中确认全屏共享")
        let filter = try await picker.choose(currentOnly: mode == .currentAppProbe)
        try checkActive()
        guard !filter.isMicrophoneEnabled else {
            throw CaptureProblem("检测到麦克风已开启，未开始采集。请关闭后重试。")
        }
        #if os(iOS)
        guard !filter.isCameraEnabled else {
            throw CaptureProblem("检测到相机已开启，未开始采集。请关闭后重试。")
        }
        #endif
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48_000
        config.channelCount = 1
        // captureMicrophone is unavailable on iOS. The chooser disallows the control,
        // we reject enabled filters, and only an audio output is registered.
        let output = AudioReceiver(format: speech?.format, writer: speech?.writer, signal: { [weak self] reading in
            Task { @MainActor in
                guard let self, !self.stopped else { return }
                self.lastReading = reading
                self.onSignal?(reading)
            }
        }, firstAudio: { [weak self] in
            Task { @MainActor in
                guard let self, !self.stopped else { return }
                self.onStatus?("已检测到播放声，正在本机转写…")
                self.speech?.begin()
            }
        }, failure: { [weak self] line in
            Task { @MainActor in self?.onFailure?(line) }
        })
        receiver = output
        let stream = SCStream(filter: filter, configuration: config, delegate: output)
        self.stream = stream
        onStatus?("正在启动系统声音采集…")
        do {
            try stream.addStreamOutput(output, type: .audio, sampleHandlerQueue: output.queue)
            try await stream.startCapture()
        } catch {
            try checkActive()
            throw Self.problem(error, stage: "系统声音采集启动失败")
        }
        if stopped || Task.isCancelled {
            try? await stream.stopCapture()
            throw CancellationError()
        }
        noFrames = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            guard let self, !self.stopped else { return }
            if (self.lastReading?.frames ?? 0) == 0 {
                self.onStatus?("未收到音频帧，请确认共享范围并尝试其他播放器。")
            } else if self.lastReading?.audible == 0 {
                self.onStatus?("目前只有静音帧，请确认播放状态和音源限制。")
            }
        }
    }
    func stop(finalize: Bool) async -> Bool {
        guard !stopped else { return false }
        stopped = true
        noFrames?.cancel()
        var intact = true
        if let stream {
            do { try await stream.stopCapture() }
            catch { intact = false }
        }
        picker.close()
        if let receiver {
            let summary = await receiver.drain()
            onSignal?(summary.reading)
            if !summary.intact {
                onFailure?("采集或音频处理已中断。现有文字可手动复制。")
                speech?.cancel()
                intact = false
            } else if let speech, finalize {
                let done = await speech.finish(hasAudio: summary.hasAudio)
                intact = intact && done
            } else { speech?.cancel() }
        } else { speech?.cancel() }
        self.stream = nil
        self.receiver = nil
        self.speech = nil
        return intact
    }
    func abort() {
        stopped = true
        noFrames?.cancel()
        picker.close()
        receiver?.cancel()
        speech?.cancel()
        if let stream { Task { try? await stream.stopCapture() } }
        stream = nil
        receiver = nil
        speech = nil
    }
}
