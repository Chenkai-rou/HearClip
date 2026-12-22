package local.hearclip.android

import com.google.gson.Gson
import com.google.gson.JsonParser
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.junit.Assert.*
import org.junit.Test

private class FakeClock : Clock {
    class Job(val at: Long, val work: () -> Unit) : Timer {
        var cancelled = false
        override fun cancel() { cancelled = true }
    }
    val jobs = mutableListOf<Job>()
    private var time = 0L
    override fun now() = time
    override fun after(ms: Long, task: () -> Unit) = Job(time+ms, task).also { jobs.add(it) }
    fun at(t: Long) {
        while (true) {
            val job = jobs.filter { !it.cancelled && it.at <= t }.minByOrNull { it.at } ?: break
            time = job.at
            job.cancel()
            job.work()
        }
        time = t
    }
}
class BehaviorTest {
    private val clock = FakeClock()
    private var policy = CopyState.COPIED
    private val writes = mutableListOf<Pair<Long, String>>()
    private val s = Session(clock) { value ->
        if (policy == CopyState.COPIED) writes.add(clock.now() to value)
        policy
    }
    private fun start(): Long = s.begin(false)!!.also { s.ready(it) }
    private fun push(t: Long, value: String) { clock.at(t); s.result(s.id, 0.0, 1.0, value) }
    @Test fun fixtures() {
        val dir = File("../QA")
        val suite = JsonParser.parseString(File(dir,"transcript-cases.json").readText()).asJsonObject
        val actual = mutableMapOf<String,String>()
        for (c in suite["cases"].asJsonArray) {
            val case = c.asJsonObject
            val buffer = TranscriptBuffer(case["maxAge"]?.asDouble)
            for (e in case["events"].asJsonArray) {
                val event = e.asJsonObject
                if (event["op"].asString == "clear") buffer.clear(event["through"].asDouble)
                else buffer.update(event["start"].asDouble,event["end"].asDouble,event["text"].asString)
            }
            val id = case["id"].asString
            val text = buffer.snapshot(case["at"].asDouble)
            assertEquals(id,case["expected"].asString,text)
            assertNull(actual.put(id,text))
        }
        assertEquals(25,actual.size)
        File(dir,"results.json").writeText(Gson().toJson(actual))
    }
    @Test fun invalidTime() {
        val b = TranscriptBuffer()
        b.update(0.0,2.0,"ok")
        b.update(0.0,Double.NaN,"error")
        b.update(Double.NaN,3.0,"error")
        b.update(0.0,Double.POSITIVE_INFINITY,"error")
        b.clear(Double.NEGATIVE_INFINITY)
        assertEquals("ok",b.snapshot(3.0))
    }
    @Test fun liveDeadlineAndIsolation() {
        assertFalse(s.live)
        s.toggle(true)
        val id = start()
        push(0,"甲"); push(50,"甲乙"); push(150,"甲乙丙"); push(240,"甲乙丙丁")
        clock.at(250); push(300,"甲乙丙丁"); push(350,"甲乙丙丁戊")
        clock.at(400); s.toggle(false); clock.at(500)
        clock.at(600); s.toggle(true); push(650,"甲乙丙丁戊己")
        val lateJob = clock.jobs.last()
        clock.at(680); assertEquals(true,s.stop(id))
        assertNull(s.stop(id)); assertNull(s.begin(false))
        push(700,"甲乙丙丁戊己庚"); clock.at(720); s.complete(id)
        val current = start()
        clock.at(900)
        lateJob.work()
        s.result(id,0.0,1.0,"late"); s.fail(id,"late")
        assertEquals(current,s.id); assertEquals("",s.text); assertEquals(Phase.LISTENING,s.phase)
        assertEquals(listOf(0L to "甲",250L to "甲乙丙丁",600L to "甲乙丙丁戊",720L to "甲乙丙丁戊己庚"),writes)
    }
    @Test fun cancelAuthorization() {
        val id = s.begin(false)!!
        assertEquals(false,s.stop(id)); s.complete(id)
        s.ready(id); s.result(id,0.0,1.0,"bad")
        assertFalse(s.active(id)); assertEquals("",s.text); assertTrue(writes.isEmpty())
    }
    @Test fun finishSameAndEmpty() {
        s.toggle(true)
        var id = start(); push(0,"one")
        s.stop(id); s.complete(id)
        assertEquals(2,writes.size)
        id = start(); s.stop(id); s.complete(id); s.clear()
        assertEquals(2,writes.size); assertEquals("",s.text)
    }
    @Test fun failureAndRetry() {
        val id = start(); push(0,"A"); s.toggle(true); push(30,"B"); s.fail(id,"stopped")
        clock.at(500)
        assertEquals(listOf(0L to "A"),writes)
        assertEquals("B",s.text)
        policy = CopyState.FAILED; s.copy()
        assertEquals(CopyState.FAILED,s.copyState)
        policy = CopyState.COPIED; s.copy(); s.clear()
        assertEquals("B",writes.last().second); assertEquals("",s.text)
    }
    @Test fun liveFailureDoesNotThrottle() {
        s.toggle(true); start()
        policy = CopyState.FAILED; push(0,"fail")
        assertNull(s.copiedAt)
        policy = CopyState.COPIED; push(30,"pass")
        assertEquals(listOf(30L to "pass"),writes)
    }
    @Test fun backgroundNeverReplays() {
        policy = CopyState.PENDING
        val id = start(); push(10,"A")
        s.stop(id); s.complete(id)
        assertEquals(CopyState.PENDING,s.copyState)
        policy = CopyState.COPIED; clock.at(5000); assertTrue(writes.isEmpty())
        s.copy(); assertEquals("A",writes.last().second)
        start(); assertEquals(CopyState.NONE,s.copyState); assertNull(s.copiedAt)
    }
    @Test fun timeout() {
        val id = start(); push(0,"A")
        var timeoutId = -1L
        s.timedOut = { timeoutId = it }
        s.stop(id)
        clock.at(7999); assertTrue(writes.isEmpty())
        clock.at(8000)
        assertEquals(id,timeoutId); assertEquals(Phase.IDLE,s.phase)
        assertTrue(s.warning.contains("末句")); assertEquals(listOf(8000L to "A"),writes)
        s.result(id,0.0,1.0,"late"); s.complete(id); assertEquals("A",s.text)
    }
    @Test fun probeCannotWriteOrClear() {
        val first = start(); push(10,"A"); s.stop(first); s.complete(first)
        val id = s.begin(true)!!; s.ready(id); s.toggle(true)
        push(100,"B"); s.stop(id); s.complete(id)
        assertEquals("A",s.text); assertEquals(1,writes.size)
    }
    @Test fun probeWav() {
        val input = File("../QA/probe.wav").readBytes()
        val data = ByteBuffer.wrap(input,44,input.size-44).order(ByteOrder.LITTLE_ENDIAN)
        val pcm = FloatArray((input.size-44)/2) { data.short/32768f }
        val meter = SignalMeter(16000)
        pcm.asList().chunked(173).forEach { meter.push(it.toFloatArray()) }
        assertTrue(meter.reading().high)
        assertEquals(64000L,meter.reading().frames)
        assertEquals(32000L,meter.reading().audible)
        val reversed = SignalMeter(16000)
        reversed.push(pcm.reversedArray()); assertFalse(reversed.reading().high)
        val silent = SignalMeter(16000); silent.push(FloatArray(16000))
        assertEquals(0L,silent.reading().audible)
    }
}
