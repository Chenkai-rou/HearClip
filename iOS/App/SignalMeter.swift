import Foundation

struct Signal: Sendable, Equatable {
    let rate: Int
    let frames: Int
    let audible: Int
    let db: Int
    let low: Bool
    let high: Bool
    let gaps: Int
    var tone: String { high ? "440 → 880 Hz ✓" : low ? "440 Hz ✓" : "等待双音" }
    var detail: String { "\(rate) Hz · \(frames) 帧 · 有声 \(audible) · \(db) dBFS" }
}

/// 50 ms Goertzel windows. The meter stores counters and filter state, never an audio history.
struct SignalMeter {
    private let rate: Int
    private let size: Int
    private let c1, c2: Double
    private var power = 0.0, a = 0.0, b = 0.0, c = 0.0, d = 0.0
    private var i = 0, lowCount = 0, highCount = 0, sinceLow = 100
    private var db = -96, frames = 0, audible = 0, gaps = 0
    private var low = false, high = false
    init(rate: Int) {
        self.rate = rate
        size = max(1, rate / 20)
        c1 = 2 * cos(2 * .pi * 440 / Double(rate))
        c2 = 2 * cos(2 * .pi * 880 / Double(rate))
    }
    var reading: Signal {
        Signal(rate: rate, frames: frames, audible: audible, db: db, low: low, high: high, gaps: gaps)
    }
    mutating func gap() { gaps += 1 }
    mutating func push(_ sample: Float) {
        frames += 1
        let v = sample.isFinite ? Double(sample) : 0
        (a,b) = (v + c1*a - b, a)
        (c,d) = (v + c2*c - d, c)
        power += v*v
        i += 1
        guard i >= size else { return }
        let level = 10 * log10(max(1e-10, power/Double(size)))
        db = max(-96,Int(level.rounded()))
        if level > -70 { audible += size }
        let threshold = 0.72 * Double(size) * power
        lowCount = level > -70 && 2*(a*a + b*b - c1*a*b) > threshold ? lowCount + 1 : 0
        if lowCount >= 6 { low = true; sinceLow = 0 }
        else if sinceLow < 100 { sinceLow += 1 }
        highCount = sinceLow <= 50 && level > -70 && 2*(c*c + d*d - c2*c*d) > threshold ? highCount + 1 : 0
        if highCount >= 6 { high = true }
        i = 0; power = 0; a = 0; b = 0; c = 0; d = 0
    }
}
