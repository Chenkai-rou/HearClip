import Foundation
import AVFoundation
import CoreMedia

struct CaptureProblem: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Shared with the optional ReplayKit diagnostic. All calls for a source are serial.
final class PCMConverter {
    let format: AVAudioFormat
    private var converter: AVAudioConverter?
    private var previous: AVAudioFormat?
    init(_ format: AVAudioFormat) { self.format = format }

    static func read(_ sample: CMSampleBuffer) throws -> AVAudioPCMBuffer? {
        guard sample.isValid, CMSampleBufferDataIsReady(sample) else { return nil }
        let count = CMSampleBufferGetNumSamples(sample)
        guard count > 0 else { return nil }
        guard count < 1_000_000, let desc = sample.formatDescription,
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc),
              asbd.pointee.mFormatID == kAudioFormatLinearPCM,
              (1...32).contains(asbd.pointee.mChannelsPerFrame),
              (8_000...384_000).contains(asbd.pointee.mSampleRate),
              let input = AVAudioFormat(streamDescription: asbd),
              let audio = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: AVAudioFrameCount(count))
        else { throw CaptureProblem("无法解析系统播放格式。") }
        audio.frameLength = AVAudioFrameCount(count)
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0,
            frameCount: Int32(count), into: audio.mutableAudioBufferList)
        guard status == noErr else { throw CaptureProblem("无法读取播放音频（\(status)）。") }
        return audio
    }
    func convert(_ input: AVAudioPCMBuffer) throws -> AVAudioPCMBuffer? {
        if input.format == format { converter = nil; previous = nil; return input }
        if previous != input.format {
            previous = input.format
            converter = AVAudioConverter(from: input.format, to: format)
        }
        guard let converter else { throw CaptureProblem("不支持此播放音频格式。") }
        let frames = ceil(Double(input.frameLength) * format.sampleRate / input.format.sampleRate)
        guard frames.isFinite, frames >= 0, frames < 2_000_000 else { throw CaptureProblem("无效的播放帧长度。") }
        return try run(converter, input: input, capacity: AVAudioFrameCount(frames) + 128)
    }
    func flush() throws -> AVAudioPCMBuffer? {
        guard let converter else { return nil }
        defer { self.converter = nil; previous = nil }
        return try run(converter, input: nil, capacity: 4096)
    }
    private func run(_ converter: AVAudioConverter, input: AVAudioPCMBuffer?,
                     capacity: AVAudioFrameCount) throws -> AVAudioPCMBuffer? {
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity)
        else { throw CaptureProblem("播放缓冲区分配失败。") }
        var supplied = false
        var error: NSError?
        let state = converter.convert(to: out, error: &error) { _, status in
            guard let input else { status.pointee = .endOfStream; return nil }
            if supplied { status.pointee = .noDataNow; return nil }
            supplied = true
            status.pointee = .haveData
            return input
        }
        guard error == nil, state != .error else { throw CaptureProblem("转换系统音频失败。") }
        return out.frameLength > 0 ? out : nil
    }
}

final class AudioProbe {
    private var meter = SignalMeter(rate: 16000)
    private let converter = PCMConverter(AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!)
    private var lastEnd: Double?
    var reading: Signal { meter.reading }
    func consume(_ source: AVAudioPCMBuffer, timestamp: Double?) throws {
        if let timestamp, timestamp.isFinite {
            if let end = lastEnd, timestamp > end + 0.25 { meter.gap() }
            lastEnd = timestamp + Double(source.frameLength)/source.format.sampleRate
        }
        if let audio = try converter.convert(source) { try measure(audio) }
    }
    func finish() throws { if let audio = try converter.flush() { try measure(audio) } }
    private func measure(_ audio: AVAudioPCMBuffer) throws {
        guard let channel = audio.floatChannelData?[0] else { throw CaptureProblem("无法读取播放电平。") }
        for i in 0..<Int(audio.frameLength) { meter.push(channel[i]) }
    }
}
