import Foundation
import AVFoundation
import Speech
import ScreenCaptureKit

/// ScreenCaptureKit delivers only .audio on queue. Converter, meter and gate are
/// confined to this serial queue. The final queue barrier precedes Speech finalization.
final class AudioReceiver: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "local.hearclip.playback", qos: .userInitiated)
    private let probe = AudioProbe()
    private let converter: PCMConverter?
    private let writer: AsyncStream<AnalyzerInput>.Continuation?
    private let signal: @Sendable (Signal) -> Void
    private let firstAudio: @Sendable () -> Void
    private let failure: @Sendable (String) -> Void
    private var nextReading = 1
    private var closed = false
    private var failed = false
    private var opened = false
    private var preRoll = [AVAudioPCMBuffer]()
    private var preRollFrames = 0
    private var inputFormat: AVAudioFormat?
    init(format: AVAudioFormat?, writer: AsyncStream<AnalyzerInput>.Continuation?,
         signal: @escaping @Sendable (Signal) -> Void, firstAudio: @escaping @Sendable () -> Void,
         failure: @escaping @Sendable (String) -> Void) {
        self.converter = format.map(PCMConverter.init)
        self.writer = writer
        self.signal = signal
        self.firstAudio = firstAudio
        self.failure = failure
    }
    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, !closed else { return }
        do {
            if let buffer = try PCMConverter.read(sample) {
                try receive(buffer, at: sample.presentationTimeStamp.seconds)
            }
        } catch { fail(error.localizedDescription) }
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        let message = (error as? SCStreamError)?.code == .userStopped
            ? "已从系统结束共享。现有文字可手动复制。"
            : "系统声音采集中断（\((error as NSError).code)），请重新开始。"
        queue.async { self.fail(message) }
    }
    func receive(_ buffer: AVAudioPCMBuffer, at time: Double?) throws {
        dispatchPrecondition(condition: .onQueue(queue))
        guard !closed else { return }
        if let inputFormat, buffer.format != inputFormat, let tail = try converter?.flush() {
            try feed(tail)
        }
        inputFormat = buffer.format
        try probe.consume(buffer, timestamp: time)
        let reading = probe.reading
        if reading.frames >= nextReading {
            nextReading = reading.frames + reading.rate / 4
            signal(reading)
        }
        guard let converted = try converter?.convert(buffer) else { return }
        try feed(converted)
    }
    private func feed(_ converted: AVAudioPCMBuffer) throws {
        if opened { try send(converted); return }
        preRoll.append(converted)
        preRollFrames += Int(converted.frameLength)
        let limit = Int(converted.format.sampleRate * 0.30)
        while preRoll.count > 1 && (preRollFrames > limit || preRoll.count > 64) {
            preRollFrames -= Int(preRoll.removeFirst().frameLength)
        }
        openIfAudible()
        if opened { try drainPreRoll() }
    }
    private func openIfAudible() {
        guard !opened, writer != nil, probe.reading.audible > 0 else { return }
        opened = true
        firstAudio()
    }
    private func drainPreRoll() throws {
        defer { preRoll.removeAll(); preRollFrames = 0 }
        for audio in preRoll { try send(audio) }
    }
    private func send(_ buffer: AVAudioPCMBuffer) throws {
        guard let writer else { return }
        // AnalyzerInput preconditions on Int16 data. Fail gracefully on a future format change.
        guard buffer.format.commonFormat == .pcmFormatInt16, buffer.format.channelCount == 1,
              buffer.frameLength > 0, buffer.int16ChannelData != nil else {
            throw CaptureProblem("本地识别需要单声道 Int16 音频。")
        }
        switch writer.yield(AnalyzerInput(buffer: buffer)) {
        case .enqueued: break
        case .dropped: throw CaptureProblem("音频处理积压，已停止。请关闭高负载应用后重试。")
        case .terminated: throw CaptureProblem("本地识别输入已中断。")
        @unknown default: throw CaptureProblem("本地识别输入异常。")
        }
    }
    private func fail(_ message: String) {
        guard !closed else { return }
        failed = true
        closed = true
        preRoll.removeAll()
        writer?.finish()
        failure(message)
    }
    struct Summary: Sendable {
        let reading: Signal
        let hasAudio: Bool
        let intact: Bool
    }
    func drain() async -> Summary {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                if !closed {
                    do {
                        try probe.finish()
                        if let tail = try converter?.flush() { try feed(tail) }
                        openIfAudible()
                        if opened { try drainPreRoll() }
                    } catch { fail(error.localizedDescription) }
                }
                closed = true
                preRoll.removeAll()
                writer?.finish()
                continuation.resume(returning: Summary(reading: probe.reading, hasAudio: opened, intact: !failed))
            }
        }
    }
    func cancel() {
        queue.async {
            self.closed = true
            self.preRoll.removeAll()
            self.writer?.finish()
        }
    }
}
