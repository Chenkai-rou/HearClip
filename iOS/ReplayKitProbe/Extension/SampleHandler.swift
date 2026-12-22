import ReplayKit
import AVFoundation
import OSLog

/// ReplayKit serializes its handler calls. Never retain a CMSampleBuffer.
final class SampleHandler: RPBroadcastSampleHandler {
    private let log = Logger(subsystem: "local.hearclip.probe", category: "audioApp")
    private var probe = AudioProbe()
    private var accepting = false
    private var next = 1
    private var sourceRate = 0
    private var sourceChannels = 0
    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        accepting = true
        probe = AudioProbe()
        next = 1
        sourceRate = 0
        sourceChannels = 0
        report("start")
    }
    override func broadcastPaused() { accepting = false; report("pause") }
    override func broadcastResumed() { accepting = true; report("resume") }
    override func broadcastFinished() {
        accepting = false
        do { try probe.finish() } catch { report("conversion-error") }
        report("finish")
    }
    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with type: RPSampleBufferType) {
        guard accepting, type == .audioApp else { return }
        do {
            guard let pcm = try PCMConverter.read(sampleBuffer) else { return }
            sourceRate = Int(pcm.format.sampleRate)
            sourceChannels = Int(pcm.format.channelCount)
            try probe.consume(pcm, timestamp: sampleBuffer.presentationTimeStamp.seconds)
            if probe.reading.frames >= next {
                next = probe.reading.frames + probe.reading.rate
                report("sample")
            }
        } catch {
            accepting = false
            report("read-error")
            finishBroadcastWithError(NSError(domain: "local.hearclip.probe", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "系统播放音频格式无法读取。"]))
        }
    }
    private func report(_ event: String) {
        let s = probe.reading
        let line = "\(event) input=\(sourceRate)Hz/\(sourceChannels)ch mono16k=\(s.frames) audible=\(s.audible) dBFS=\(s.db) low=\(s.low) high=\(s.high) gaps=\(s.gaps)"
        log.notice("\(line, privacy: .public)")
    }
}
