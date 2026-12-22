import Foundation
import AVFoundation
import Speech
import ScreenCaptureKit

struct RecognitionChunk: Sendable {
    let start: Double
    let end: Double
    let text: String
}

enum HearClipError: LocalizedError {
    case message(String)
    case resources(RecognitionLanguage, Error)
    case recognizer(RecognitionLanguage, Error)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        case .resources(let language, let error):
            return "\(language.shortName)语音资源下载或安装失败。请检查网络连接和可用存储空间后重试。\n\(error.localizedDescription)"
        case .recognizer(let language, let error):
            return "\(language.shortName)语音识别初始化失败。\(error.localizedDescription)"
        }
    }

    static func startupMessage(for error: Error) -> String {
        if let capture = error as? SCStreamError {
            if capture.code == .userDeclined {
                return "未获系统音频录制权限。请在系统设置 → 隐私与安全性 → 屏幕与系统音频录制中允许“听题剪贴板”，然后重试。"
            }
            return "系统声音采集启动失败：\(capture.localizedDescription)"
        }
        return "启动失败：\(error.localizedDescription)"
    }
}

@MainActor
protocol SpeechSession: AnyObject {
    var finalizationIncomplete: Bool { get }
    var onChunk: ((RecognitionChunk) -> Void)? { get set }
    var onStatus: ((String) -> Void)? { get set }
    var onFailure: ((String) -> Void)? { get set }
    func start() async throws
    func stop(finalize: Bool) async
}

/// Consumes PCM buffers on one serial queue. No microphone or video output is registered.
final class AudioReceiver: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let continuation: AsyncStream<AnalyzerInput>.Continuation
    let targetFormat: AVAudioFormat
    let onFailure: @Sendable (String) -> Void
    private var converter: AVAudioConverter?
    private var stopped = false
    private let lock = NSLock()

    init(format: AVAudioFormat, continuation: AsyncStream<AnalyzerInput>.Continuation,
         onFailure: @escaping @Sendable (String) -> Void) {
        self.targetFormat = format
        self.continuation = continuation
        self.onFailure = onFailure
    }

    func finish() {
        lock.lock(); stopped = true; lock.unlock()
        continuation.finish()
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        lock.lock(); let ignore = stopped; stopped = true; lock.unlock()
        continuation.finish()
        if !ignore { onFailure("系统声音采集中断：\(error.localizedDescription)") }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        lock.lock(); let ignore = stopped; lock.unlock()
        guard !ignore, type == .audio, sample.isValid,
              let description = sample.formatDescription,
              let sourceFormat = AVAudioFormat(cmAudioFormatDescription: description) as AVAudioFormat? else { return }
        let frameCount = CMSampleBufferGetNumSamples(sample)
        guard frameCount > 0,
              let source = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: AVAudioFrameCount(frameCount)) else { return }
        source.frameLength = AVAudioFrameCount(frameCount)
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(frameCount), into: source.mutableAudioBufferList)
        guard status == noErr else { fail("无法读取系统音频（\(status)）。"); return }
        do {
            let converted = try convert(source)
            guard converted.frameLength > 0 else { return }
            switch continuation.yield(AnalyzerInput(buffer: converted)) {
            case .dropped: fail("音频处理跟不上采集速度，请停止后重试，或关闭占用较高的应用。")
            default: break
            }
        } catch { fail(error.localizedDescription) }
    }

    private func fail(_ message: String) {
        lock.lock(); let alreadyStopped = stopped; stopped = true; lock.unlock()
        continuation.finish()
        if !alreadyStopped { onFailure(message) }
    }

    private func convert(_ source: AVAudioPCMBuffer) throws -> AVAudioPCMBuffer {
        if source.format == targetFormat { return source }
        if converter?.inputFormat != source.format {
            converter = AVAudioConverter(from: source.format, to: targetFormat)
        }
        guard let converter else { throw HearClipError.message("系统音频格式无法转换。") }
        let capacity = AVAudioFrameCount(ceil(Double(source.frameLength) * targetFormat.sampleRate / source.format.sampleRate)) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else {
            throw HearClipError.message("无法分配音频缓冲区。")
        }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            if supplied { inputStatus.pointee = .noDataNow; return nil }
            supplied = true
            inputStatus.pointee = .haveData
            return source
        }
        if let error { throw error }
        guard status != .error else { throw HearClipError.message("音频转换失败。") }
        return output
    }
}

@MainActor
final class SystemSpeechSession: SpeechSession {
    private let language: RecognitionLanguage
    private var stream: SCStream?
    private var receiver: AudioReceiver?
    private var analyzer: SpeechAnalyzer?
    private var resultsTask: Task<Void, Never>?
    private var analysisTask: Task<Void, Never>?
    private let audioQueue = DispatchQueue(label: "local.hearclip.system-audio", qos: .userInitiated)
    private var stopped = false
    private var finishing = false
    private(set) var finalizationIncomplete = false
    var onChunk: ((RecognitionChunk) -> Void)?
    var onStatus: ((String) -> Void)?
    var onFailure: ((String) -> Void)?

    init(language: RecognitionLanguage) {
        self.language = language
    }

    func start() async throws {
        stopped = false
        finishing = false
        finalizationIncomplete = false
        onStatus?("正在检查\(language.shortName)语音识别资源…")
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: language.localeIdentifier)) else {
            throw HearClipError.message("此系统暂不支持\(language.shortName)语音识别。")
        }
        let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        let state = await AssetInventory.status(forModules: [transcriber])
        try Task.checkCancellation()
        if state != .installed {
            do {
                if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                    try Task.checkCancellation()
                    onStatus?("正在下载 macOS \(language.shortName)语音资源，请保持联网…")
                    try await request.downloadAndInstall()
                }
            } catch where !(error is CancellationError) {
                throw HearClipError.resources(language, error)
            }
        }
        try Task.checkCancellation()
        guard !stopped else { throw CancellationError() }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw HearClipError.message("找不到可用的\(language.shortName)识别音频格式。")
        }
        try Task.checkCancellation()
        onStatus?("正在检查系统声音采集权限…")
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        guard !stopped else { throw CancellationError() }
        guard let display = content.displays.first else { throw HearClipError.message("未找到可采集声音的显示器。") }
        let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.width = 2
        configuration.height = 2
        configuration.minimumFrameInterval = CMTime(seconds: 1, preferredTimescale: 1)
        configuration.capturesAudio = true
        configuration.captureMicrophone = false
        configuration.excludesCurrentProcessAudio = true
        configuration.sampleRate = 48000
        configuration.channelCount = 1
        let (inputs, continuation) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingOldest(256))
        let receiver = AudioReceiver(format: format, continuation: continuation) { [weak self] message in
            Task { @MainActor in self?.onFailure?(message) }
        }
        self.receiver = receiver
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.analyzer = analyzer
        resultsTask = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    guard let self, !self.stopped else { break }
                    let start = CMTimeGetSeconds(result.range.start)
                    let end = CMTimeGetSeconds(CMTimeRangeGetEnd(result.range))
                    self.onChunk?(RecognitionChunk(start: start, end: end, text: String(result.text.characters)))
                }
            } catch {
                if !Task.isCancelled, self?.finishing == false { self?.onFailure?("\(self?.language.shortName ?? "语音")识别中断：\(error.localizedDescription)") }
            }
        }
        onStatus?("正在准备\(language.shortName)语音识别…")
        do {
            try await analyzer.prepareToAnalyze(in: format)
        } catch where !(error is CancellationError) {
            throw HearClipError.recognizer(language, error)
        }
        try Task.checkCancellation()
        guard !stopped else { throw CancellationError() }
        analysisTask = Task { [weak self] in
            do { try await analyzer.start(inputSequence: inputs) }
            catch { if !Task.isCancelled, self?.finishing == false { self?.onFailure?("语音分析失败：\(error.localizedDescription)") } }
        }
        let stream = SCStream(filter: filter, configuration: configuration, delegate: receiver)
        self.stream = stream
        onStatus?("正在启动系统声音采集…")
        try stream.addStreamOutput(receiver, type: .audio, sampleHandlerQueue: audioQueue)
        try await stream.startCapture()
        if stopped || Task.isCancelled { try? await stream.stopCapture(); throw CancellationError() }
        onStatus?("正在监听系统声音（\(language.displayName)）；结束后会自动复制文字。")
    }

    func stop(finalize: Bool = true) async {
        // Keep accepting final recognition results until the analyzer has flushed its input.
        finishing = true
        if let receiver { receiver.finish() }
        if let stream { try? await stream.stopCapture() }
        self.stream = nil
        if let analyzer {
            if finalize {
                let deadline = Task {
                    do { try await Task.sleep(for: .seconds(8)) } catch { return }
                    self.finalizationIncomplete = true
                    await analyzer.cancelAndFinishNow()
                }
                defer { deadline.cancel() }
                do { try await analyzer.finalizeAndFinishThroughEndOfInput() }
                catch {
                    finalizationIncomplete = true
                    await analyzer.cancelAndFinishNow()
                }
            } else { await analyzer.cancelAndFinishNow() }
        }
        if finalize { await resultsTask?.value }
        stopped = true
        resultsTask?.cancel(); analysisTask?.cancel()
        resultsTask = nil; analysisTask = nil
        receiver = nil; analyzer = nil
    }
}
