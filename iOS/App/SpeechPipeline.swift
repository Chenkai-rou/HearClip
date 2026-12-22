import Foundation
import AVFoundation
import Speech

/// The system asset check happens before prompting for capture. A decoder is started
/// only when AudioReceiver has measured non-silent playback in this session.
@MainActor final class SpeechPipeline {
    let format: AVAudioFormat
    let writer: AsyncStream<AnalyzerInput>.Continuation
    private let reader: AsyncStream<AnalyzerInput>
    private let module: SpeechTranscriber
    private let language: RecognitionLanguage
    var onResult: ((RecognitionChunk) -> Void)?
    var onFailure: ((String) -> Void)?
    private var analyzer: SpeechAnalyzer?
    private var starting: Task<Bool, Never>?
    private var results: Task<Bool, Never>?
    private var cancelled = false

    private init(_ language: RecognitionLanguage, _ module: SpeechTranscriber, _ format: AVAudioFormat) {
        self.language = language
        self.module = module
        self.format = format
        (reader, writer) = AsyncStream.makeStream(bufferingPolicy: .bufferingOldest(256))
    }
    static func prepare(_ language: RecognitionLanguage, allowInstall: Bool,
                        status: @escaping (String) -> Void) async throws -> SpeechPipeline {
        status("正在检查\(language.shortName)本地资源…")
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: language.localeIdentifier))
        else { throw CaptureProblem("当前设备不支持\(language.shortName)本地识别。仍可单独检测声音。") }
        try Task.checkCancellation()
        let module = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        // System-wide assets can be ready even when the app has no private
        // reservation. In that case status may be .supported and request nil.
        let installed = await SpeechTranscriber.installedLocales.contains(locale)
        var usable = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module])
        if !installed || usable == nil {
            guard allowInstall else { throw CaptureProblem("\(language.shortName)资源未安装。") }
            do {
                try Task.checkCancellation()
                if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                    try Task.checkCancellation()
                    status("系统正在下载\(language.shortName)语音资源，请保持联网…")
                    try await request.downloadAndInstall()
                }
                try Task.checkCancellation()
                usable = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module])
                guard usable != nil else { throw CaptureProblem("语言资源尚不可用。") }
            } catch where !(error is CancellationError) {
                throw CaptureProblem("\(language.shortName)语音资源安装失败，请检查网络和可用空间后重试。")
            }
        }
        try Task.checkCancellation()
        guard let format = usable, format.commonFormat == .pcmFormatInt16, format.channelCount == 1 else {
            throw CaptureProblem("此设备没有可用的\(language.shortName)识别格式。")
        }
        return SpeechPipeline(language, module, format)
    }
    func begin() {
        guard !cancelled, starting == nil else { return }
        let module = module, inputs = reader
        let analyzer = SpeechAnalyzer(modules: [module])
        self.analyzer = analyzer
        results = Task { [weak self] in
            do {
                for try await result in module.results {
                    guard !Task.isCancelled, let self, !self.cancelled else { return false }
                    self.onResult?(RecognitionChunk(start: result.range.start.seconds,
                        end: CMTimeRangeGetEnd(result.range).seconds, text: String(result.text.characters)))
                }
                return true
            } catch {
                if !Task.isCancelled { self?.onFailure?("本地语音识别中断，请重新开始。") }
                return false
            }
        }
        let audioFormat = format
        starting = Task { [weak self] in
            do {
                try Task.checkCancellation()
                try await analyzer.prepareToAnalyze(in: audioFormat)
                try Task.checkCancellation()
                try await analyzer.start(inputSequence: inputs)
                return true
            } catch {
                if !Task.isCancelled { self?.onFailure?("本地识别引擎初始化失败，请检查设备资源后重试。") }
                return false
            }
        }
    }
    func finish(hasAudio: Bool) async -> Bool {
        writer.finish()
        guard !cancelled else { return false }
        guard hasAudio else { cancel(); return true }
        begin() // A short session can drain before the first-signal callback reaches the main actor.
        guard let analyzer, await starting?.value == true, !cancelled else { cancel(); return false }
        do {
            try await analyzer.finalizeAndFinishThroughEndOfInput()
            let complete = await results?.value == true
            self.analyzer = nil
            return complete && !cancelled
        } catch {
            cancel()
            return false
        }
    }
    func cancel() {
        guard !cancelled else { return }
        cancelled = true
        onResult = nil
        onFailure = nil
        writer.finish()
        results?.cancel()
        starting?.cancel()
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
    }
}
