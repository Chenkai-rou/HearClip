package local.hearclip.android

import java.text.BreakIterator
import java.util.Locale
import kotlin.math.abs

/** Android's character iterator uses ICU. JVM tests require JDK 21's extended grapheme clusters. */
class TranscriptBuffer(private val maxAge: Double? = null) {
    private data class Piece(val start: Double, val end: Double, val text: String, val count: Int)
    private val parts = mutableListOf<Piece>()
    private var watermark = Double.NEGATIVE_INFINITY
    private val boundaries = BreakIterator.getCharacterInstance(Locale.ROOT)
    private fun tail(s: String): Pair<String, Int> {
        boundaries.setText(s)
        var i = boundaries.last()
        var count = 0
        while (count < 3000 && i > 0) {
            i = boundaries.previous()
            if (i == BreakIterator.DONE) break
            count++
        }
        boundaries.setText("")
        return s.substring(i.coerceAtLeast(0)) to count
    }
    fun update(start: Double, end: Double, text: String) {
        val clean = text.trim()
        if (!start.isFinite() || !end.isFinite() || start < 0 || end < start ||
            start < watermark || clean.isEmpty()) return
        parts.removeAll { abs(it.start - start) < 0.001 || it.start < end && it.end > start }
        val (value, count) = tail(clean)
        val item = Piece(start, end, value, count)
        val i = parts.indexOfFirst { it.start > start }
        if (i < 0) parts.add(item) else parts.add(i, item)
        maxAge?.let { age -> parts.removeAll { it.end < end - age } }
        var total = parts.sumOf { it.count }
        while (parts.size > 1 && total > 6000) total -= parts.removeAt(0).count
    }
    fun snapshot(at: Double): String {
        val s = parts.asSequence().filter { maxAge == null || it.end >= at - maxAge }
            .joinToString("\n") { it.text }
        return if (s.length > 3000) tail(s).first else s
    }
    fun clear(through: Double) {
        if (!through.isFinite()) return
        parts.clear()
        watermark = through
    }
}
