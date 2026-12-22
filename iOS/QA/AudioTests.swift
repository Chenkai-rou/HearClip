import Foundation
import AVFoundation
import Speech

/// File input is available only in this QA executable. It is absent from the app.
@main @MainActor struct AudioTests {
    static func play(_ source: URL, into receiver: AudioReceiver, chunkSize: UInt32 = 1024) throws {
        let file = try AVAudioFile(forReading: source)
        while file.framePosition < file.length {
            let pcm = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunkSize)!
            let time = Double(file.framePosition) / pcm.format.sampleRate
            try file.read(into: pcm)
            guard pcm.frameLength > 0 else { break }
            try receiver.queue.sync { try receiver.receive(pcm, at: time) }
        }
    }
    static func main() async throws {
        let arguments = CommandLine.arguments
        try PCMTests.run()
        let detector = AudioReceiver(format: nil, writer: nil, signal: { _ in },
            firstAudio: { fatalError("probe started ASR") }, failure: { fatalError($0) })
        let sample = URL(fileURLWithPath: "QA/probe.wav")
        try play(sample, into: detector, chunkSize: 487)
        let probe = await detector.drain()
        precondition(probe.intact && !probe.hasAudio && probe.reading.high && probe.reading.low)
        precondition(probe.reading.frames == 64000 && probe.reading.audible == 32000)
        print("PASS isolated tone probe", probe.reading.detail, probe.reading.tone)
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let (inputs, writer) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingOldest(4))
        let silence = AudioReceiver(format: format, writer: writer, signal: { _ in },
            firstAudio: { fatalError("silence started ASR") }, failure: { fatalError($0) })
        let zero = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 800)!
        zero.frameLength = 800
        zero.floatChannelData![0].initialize(repeating: 0, count: 800)
        for i in 0..<100 {
            try silence.queue.sync { try silence.receive(zero, at: Double(i) * 0.05 + (i > 40 ? 1 : 0)) }
        }
        let silent = await silence.drain()
        precondition(silent.intact && !silent.hasAudio && silent.reading.audible == 0 && silent.reading.gaps == 1)
        for await _ in inputs { fatalError("silence sent to ASR") }
        print("PASS zero gate, frame gaps, bounded pre-roll")
        let (unused, small) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingOldest(1))
        let analysisFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: false)!
        let overrun = AudioReceiver(format: analysisFormat, writer: small, signal: { _ in },
            firstAudio: {}, failure: { _ in })
        do {
            try play(sample, into: overrun)
            fatalError("expected overrun")
        } catch let e as CaptureProblem {
            print(e.message); precondition(e.message.contains("积压"))
            overrun.cancel()
            print("PASS back pressure, no silent drop")
        }
        withExtendedLifetime(unused) {}
        if arguments.count != 2 { return }
        for language in RecognitionLanguage.allCases {
            guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: language.localeIdentifier)),
                  await SpeechTranscriber.installedLocales.contains(locale) else {
                print("SKIP asset not installed", language.localeIdentifier)
                continue
            }
            let pipeline = try await SpeechPipeline.prepare(language, allowInstall: false, status: { print($0) })
            var text = TranscriptBuffer()
            var latest = ""
            var resultCount = 0
            var failure = ""
            pipeline.onResult = { result in
                resultCount += 1
                text.update(start: result.start, end: result.end, text: result.text)
                latest = text.snapshot(at: result.end)
            }
            pipeline.onFailure = { failure = $0 }
            let reader = AudioReceiver(format: pipeline.format, writer: pipeline.writer, signal: { _ in },
                firstAudio: { Task { @MainActor in pipeline.begin() } }, failure: { fatalError($0) })
            let folder = URL(fileURLWithPath: arguments[1])
            try play(folder.appendingPathComponent(language.localeIdentifier + ".wav"), into: reader)
            let summary = await reader.drain()
            precondition(summary.intact && summary.hasAudio)
            let success = await pipeline.finish(hasAudio: summary.hasAudio)
            let ending = language == .chineseMandarin ? "蓝色" : "blue"
            print("Apple Speech", language.localeIdentifier, pipeline.format, "results", resultCount, "intact", success)
            print("Synthetic QA output", latest)
            guard success, failure.isEmpty, resultCount > 0, latest.lowercased().contains(ending) else {
                print("FAIL check tail", failure)
                exit(1)
            }
            print("PASS synthetic final word", ending)
        }
    }
}
