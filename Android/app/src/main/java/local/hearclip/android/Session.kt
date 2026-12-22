package local.hearclip.android

enum class Phase { IDLE, PREPARING, LISTENING, STOPPING }
enum class CopyState { NONE, COPIED, PENDING, FAILED, EMPTY }
fun interface Timer { fun cancel() }
interface Clock {
    fun now(): Long
    fun after(ms: Long, task: () -> Unit): Timer
}

// Main-loop only. Never reuse the projection grant or write text from an old epoch.
class Session(private val clock: Clock, private val write: (String) -> CopyState) {
    var changed: () -> Unit = {}
    var timedOut: (Long) -> Unit = {}
    var id = 0L; private set
    var phase = Phase.IDLE; private set
    var probe = false; private set
    var live = false; private set
    var text = ""; private set
    var message = "准备就绪"; private set
    var warning = ""; private set
    var copyState = CopyState.NONE; private set
    var copiedAt: Long? = null; private set
    var signal: Signal? = null; private set
    private var transcript = TranscriptBuffer()
    private var writing: Timer? = null
    private var watchdog: Timer? = null
    private var token = 0L
    private var next = 0L
    private var last: String? = null
    private var finishing = false
    fun active(epoch: Long) = epoch == id && phase != Phase.IDLE
    fun begin(test: Boolean): Long? {
        if (phase != Phase.IDLE) return null
        cancelWrite()
        id++
        probe = test
        phase = Phase.PREPARING
        if (!probe) reset()
        finishing = false
        signal = null
        warning = ""
        message = "等待系统授权…"
        changed()
        return id
    }
    fun ready(epoch: Long) {
        if (!active(epoch) || phase != Phase.PREPARING) return
        phase = Phase.LISTENING
        message = if (probe) "请在其他应用播放测试音或目标声音" else "等待有效播放信号…"
        changed()
    }
    fun status(epoch: Long, value: String) {
        if (!active(epoch) || phase == Phase.STOPPING) return
        message = value
        changed()
    }
    fun level(epoch: Long, value: Signal) {
        if (!active(epoch)) return
        signal = value
        changed()
    }
    fun result(epoch: Long, start: Double, end: Double, value: String) {
        if (!active(epoch) || probe || phase != Phase.LISTENING && !finishing) return
        transcript.update(start, end, value)
        text = transcript.snapshot(end)
        schedule()
        changed()
    }
    fun stop(epoch: Long): Boolean? {
        if (!active(epoch) || phase == Phase.STOPPING) return null
        finishing = phase == Phase.LISTENING && !probe
        phase = Phase.STOPPING
        cancelWrite()
        message = if (finishing) "正在收齐末句…" else "正在停止…"
        watchdog = clock.after(8000) {
            if (active(epoch) && phase == Phase.STOPPING) {
                timedOut(epoch)
                complete(epoch, false)
            }
        }
        changed()
        return finishing
    }
    fun complete(epoch: Long, intact: Boolean = true) {
        if (!active(epoch) || phase != Phase.STOPPING) return
        watchdog?.cancel(); watchdog = null
        phase = Phase.IDLE
        if (finishing) {
            finishing = false
            message = if (text.isBlank()) "没有识别到文字，剪贴板未改动" else "本次转写已结束"
            if (!intact) warning = "收尾未完整完成，请检查末句。"
            copy()
        } else {
            message = when {
                !probe -> "已取消，剪贴板未改动"
                signal?.high == true -> "已检测到先低后高两段测试音"
                (signal?.audible ?: 0) > 0 -> "检测到播放信号，请核对实际声源"
                else -> "未检测到有效播放声，请检查播放状态和来源限制"
            }
            changed()
        }
    }
    fun fail(epoch: Long, why: String) {
        if (!active(epoch)) return
        watchdog?.cancel(); watchdog = null
        cancelWrite()
        phase = Phase.IDLE
        finishing = false
        message = if (text.isEmpty()) "已停止" else "已停止，文字可重新复制"
        warning = why
        changed()
    }
    fun clear() {
        if (phase != Phase.IDLE) return
        cancelWrite()
        reset()
        signal = null
        warning = ""
        message = "已清空文字，剪贴板未改动"
        changed()
    }
    private fun reset() {
        transcript = TranscriptBuffer()
        text = ""
        copiedAt = null
        copyState = CopyState.NONE
    }
    fun toggle(enabled: Boolean) {
        live = enabled
        if (!enabled) cancelWrite() else schedule()
        changed()
    }
    fun cancelWrite() {
        token++
        writing?.cancel(); writing = null
        last = null
        next = 0
    }
    private fun schedule() {
        if (!live || probe || phase != Phase.LISTENING || text.isBlank() || text == last || writing != null) return
        val edit = token
        val delay = next - clock.now()
        if (delay <= 0) updateBoard(true)
        else writing = clock.after(delay) {
            if (edit == token && live && phase == Phase.LISTENING) {
                writing = null
                if (text != last) updateBoard(true)
                changed()
            }
        }
    }
    private fun updateBoard(auto: Boolean) {
        val value = text.trim()
        copyState = if (value.isEmpty()) CopyState.EMPTY else write(value)
        if (copyState == CopyState.COPIED) {
            copiedAt = clock.now()
            if (auto) { last = text; next = clock.now() + 250 }
        }
    }
    fun copy() {
        cancelWrite()
        updateBoard(false)
        changed()
    }
}
