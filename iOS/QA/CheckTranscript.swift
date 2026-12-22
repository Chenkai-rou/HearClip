import Foundation

// Compile together with the unmodified TranscriptBuffer.swift in Baseline/macOS.
private struct Suite: Decodable {
    let formatVersion: Int
    let cases: [Example]
}
private struct Example: Decodable {
    let id: String
    let group: String
    let maxAge: Double?
    let events: [Event]
    let at: Double
    let expected: String
}
private struct Event: Decodable {
    let op: String
    let start: Double?
    let end: Double?
    let text: String?
    let through: Double?
}
private enum InputError: Error {
    case invalidArguments, invalidSuite, invalidEvent(String), duplicateID(String)
}

@main
struct CheckTranscript {
    static func main() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        guard args.count == 1 || (args.count == 2 && args[1] == "--emit")
        else { throw InputError.invalidArguments }
        let data = try Data(contentsOf: URL(fileURLWithPath: args[0]))
        let suite = try JSONDecoder().decode(Suite.self, from: data)
        guard suite.formatVersion == 1, !suite.cases.isEmpty else { throw InputError.invalidSuite }
        var values = [String: String]()
        var failures = 0
        for sample in suite.cases {
            guard values[sample.id] == nil else { throw InputError.duplicateID(sample.id) }
            var buffer = TranscriptBuffer(maxAge: sample.maxAge)
            for event in sample.events {
                switch event.op {
                case "update":
                    guard let start = event.start, let end = event.end, let text = event.text
                    else { throw InputError.invalidEvent(sample.id) }
                    buffer.update(start: start, end: end, text: text)
                case "clear":
                    guard let t = event.through else { throw InputError.invalidEvent(sample.id) }
                    buffer.clear(through: t)
                default:
                    throw InputError.invalidEvent(sample.id)
                }
            }
            let actual = buffer.snapshot(at: sample.at)
            values[sample.id] = actual
            if !actual.utf8.elementsEqual(sample.expected.utf8) {
                failures += 1
                let message = "FAIL \(sample.id) expected \(sample.expected.count) characters, got \(actual.count)\n"
                FileHandle.standardError.write(Data(message.utf8))
            }
        }
        guard failures == 0 else { exit(1) }
        if args.count == 2 {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
            FileHandle.standardOutput.write(try encoder.encode(values))
            FileHandle.standardOutput.write(Data([10]))
        } else {
            let appCount = suite.cases.filter { $0.group == "app" }.count
            print("PASS Swift TranscriptBuffer: \(values.count) (\(appCount) app, \(values.count - appCount) helper)")
        }
    }
}
