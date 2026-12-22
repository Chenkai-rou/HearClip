import Foundation

/// Speech recognizers revise earlier ranges; replace those ranges instead of appending duplicate partials.
public struct TranscriptBuffer {
    private struct Segment {
        let start: Double
        let end: Double
        let text: String
    }
    private var segments: [Segment] = []
    private var clearedThrough = -Double.infinity
    private let maxAge: Double?
    public init(maxAge: Double? = nil) { self.maxAge = maxAge }

    public mutating func update(start: Double, end: Double, text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard start.isFinite, end.isFinite, start >= 0, end >= start,
              start >= clearedThrough, !clean.isEmpty else { return }
        segments.removeAll { abs($0.start - start) < 0.001 || ($0.start < end && $0.end > start) }
        segments.append(Segment(start: start, end: end, text: String(clean.suffix(3000))))
        segments.sort { $0.start < $1.start }
        if let maxAge { segments.removeAll { $0.end < end - maxAge } }
        while segments.count > 1 && segments.reduce(0, { $0 + $1.text.count }) > 6000 { segments.removeFirst() }
    }

    public func snapshot(at time: Double) -> String {
        let text = segments.filter { maxAge == nil || $0.end >= time - maxAge! }.map(\.text).joined(separator: "\n")
        return String(text.suffix(3000))
    }

    public mutating func clear(through time: Double) {
        guard time.isFinite else { return }
        segments.removeAll()
        clearedThrough = time
    }
}
