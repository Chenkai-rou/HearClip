package local.hearclip.android

import kotlin.math.*

data class Signal(val rate: Int, val frames: Long, val audible: Long, val db: Int, val low: Boolean, val high: Boolean) {
    val toneText: String get() = if (high) "440 → 880 Hz ✓" else if (low) "440 Hz ✓" else "等待双音"
    val details: String get() = "$rate Hz · $frames 帧 · 有声 $audible · $db dBFS"
}

// Accumulate 50 ms windows, not whole recordings. Require six consecutive
// high-purity windows per tone and a 440 -> 880 transition within 2.5 seconds.
class SignalMeter(private val rate: Int) {
    private val size = rate / 20
    private val c1 = 2 * cos(2 * PI * 440 / rate)
    private val c2 = 2 * cos(2 * PI * 880 / rate)
    private var power = 0.0
    private var a = 0.0
    private var b = 0.0
    private var c = 0.0
    private var d = 0.0
    private var i = 0
    private var lowCount = 0
    private var highCount = 0
    private var sinceLow = 100
    private var low = false
    private var high = false
    private var db = -96
    private var frames = 0L
    private var audible = 0L
    fun reading() = Signal(rate, frames, audible, db, low, high)
    fun push(data: FloatArray) {
        for (sample in data) {
            frames++
            val v = sample.toDouble()
            val next1 = v + c1 * a - b
            val next2 = v + c2 * c - d
            b = a; a = next1; d = c; c = next2
            power += v*v
            if (++i < size) continue
            val level = 10 * log10(max(1e-10, power / size))
            db = level.roundToInt().coerceAtLeast(-96)
            if (level > -70) audible += size
            val p = 2 * (a*a + b*b - c1*a*b)
            val q = 2 * (c*c + d*d - c2*c*d)
            lowCount = if (level > -70 && p > .72 * size * power) lowCount + 1 else 0
            if (lowCount >= 6) { low = true; sinceLow = 0 }
            else if (sinceLow < 100) sinceLow++
            highCount = if (sinceLow <= 50 && level > -70 && q > .72 * size * power) highCount + 1 else 0
            if (highCount >= 6) high = true
            i = 0; power = 0.0; a = 0.0; b = 0.0; c = 0.0; d = 0.0
        }
    }
}
