import Foundation
import AVFoundation
import CoreMedia

/// Exercise the same CMSampleBuffer -> AVAudioPCMBuffer boundary as both Apple receivers.
enum PCMTests {
    static func sample(_ buffer: AVAudioPCMBuffer, ts: CMTime) throws -> CMSampleBuffer {
        var d: CMAudioFormatDescription?
        guard CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: buffer.format.streamDescription,
            layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil,
            formatDescriptionOut: &d) == noErr, let d else { throw CaptureProblem("QA format") }
        var sb: CMSampleBuffer?
        guard CMAudioSampleBufferCreateWithPacketDescriptions(allocator: kCFAllocatorDefault, dataBuffer: nil,
            dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: d,
            sampleCount: Int(buffer.frameLength), presentationTimeStamp: ts,
            packetDescriptions: nil, sampleBufferOut: &sb) == noErr, let sb else { throw CaptureProblem("QA sample") }
        guard CMSampleBufferSetDataBufferFromAudioBufferList(sb, blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil, flags: 0, bufferList: buffer.audioBufferList) == noErr,
            CMSampleBufferSetDataReady(sb) == noErr else { throw CaptureProblem("QA data") }
        return sb
    }
    static func run() throws {
        for rate in [44_100,48_000,96_000] {
            let format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 2)!
            let probe = AudioProbe()
            let count = rate / 100
            let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: UInt32(count))!
            input.frameLength = UInt32(count)
            for j in 0..<200 {
                let f = j < 100 ? 440.0 : 880.0
                for n in 0..<count {
                    let val = Float(sin(2 * Double.pi * f * Double(j * count + n) / Double(rate))) * 0.6
                    input.floatChannelData![0][n] = val
                    input.floatChannelData![1][n] = val * 0.5
                }
                let sb = try sample(input, ts: CMTime(value: Int64(j), timescale: 100))
                guard let buffer = try PCMConverter.read(sb) else { throw CaptureProblem("QA read") }
                precondition(buffer.frameLength == input.frameLength && buffer.format.channelCount == 2)
                try probe.consume(buffer, timestamp: sb.presentationTimeStamp.seconds)
            }
            try probe.finish()
            let r = probe.reading
            print("CMSampleBuffer stereo", rate, "->", r.detail, r.tone)
            guard r.low, r.high, r.gaps == 0, abs(r.frames - 32_000) <= 64 else {
                throw CaptureProblem("QA conversion \(rate)")
            }
        }
    }
}
