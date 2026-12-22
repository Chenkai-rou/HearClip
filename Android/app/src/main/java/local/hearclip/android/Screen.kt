package local.hearclip.android

import android.app.Activity
import android.app.NotificationManager
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.view.*
import android.widget.*
import kotlin.math.roundToInt

class Screen(private val activity: Activity, private val app: HearApp, private val start: (Boolean) -> Unit) {
    private val session get() = app.session
    private val jade = Color.rgb(0, 111, 101)
    private val ink = Color.rgb(21, 44, 51)
    private val dim = Color.rgb(79, 102, 110)
    private val soft = Color.rgb(227, 242, 239)
    private val white = Color.WHITE
    private val paper = Color.rgb(244, 247, 248)
    private val rust = Color.rgb(161, 61, 36)
    private fun dp(v: Int) = (v * activity.resources.displayMetrics.density).roundToInt()
    private fun fill(bg: Int, radius: Int = 14) = GradientDrawable().apply {
        setColor(bg); cornerRadius = dp(radius).toFloat()
    }
    private fun column() = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }
    private fun row() = LinearLayout(activity).apply { gravity = Gravity.CENTER_VERTICAL }
    private fun label(value: String, size: Int = 14, color: Int = ink, bold: Boolean = false) =
        TextView(activity).apply {
            text = value; textSize = size.toFloat(); setTextColor(color)
            if (bold) typeface = Typeface.DEFAULT_BOLD
            includeFontPadding = false
            setLineSpacing(dp(3).toFloat(), 1f)
        }
    private fun button(name: String, action: () -> Unit) = Button(activity).apply {
        text = name; isAllCaps = false; textSize = 15f
        setTextColor(jade); background = fill(white)
        minWidth = 0; minimumWidth = 0
        setPadding(dp(8), dp(6), dp(8), dp(6))
        setOnClickListener { action() }
        stateListAnimator = null
    }
    private fun Button.paint(active: Boolean, bg: Int, fg: Int) {
        isEnabled = active; alpha = if (active) 1f else .52f
        background = fill(bg, 12); setTextColor(fg)
    }
    private fun LinearLayout.cell(view: View, top: Int = 0, height: Int = -2) {
        addView(view, LinearLayout.LayoutParams(-1, if (height > 0) dp(height) else height)
            .apply { topMargin = dp(top) })
    }
    private fun LinearLayout.part(view: View, weight: Float = 1f, margin: Int = 0, h: Int = 48) {
        addView(view, LinearLayout.LayoutParams(0, if (h > 0) dp(h) else h, weight)
            .apply { leftMargin = dp(margin) })
    }
    val root = ScrollView(activity).apply { isFillViewport = true; setBackgroundColor(paper) }
    private val phase = label("", 13, jade, true)
    private val state = label("", 14, ink)
    private val stats = label("", 12, dim)
    private val warning = label("", 13, rust)
    private val copyInfo = label("", 13, jade)
    private val count = label("0 / 3000", 12, dim)
    private val transcript = label("", 18).apply {
        setTextIsSelectable(true); setLineSpacing(dp(6).toFloat(), 1f)
        isSaveEnabled = false
    }
    private val box = ScrollView(activity)
    private val selectorZh = button("中文（普通话）") { app.english = false; render() }
    private val selectorEn = button("English (US)") { app.english = true; render() }
    private val main = button("开始监听") {
        when (session.phase) {
            Phase.IDLE -> start(false)
            Phase.LISTENING, Phase.PREPARING -> app.stopFromUi()
            else -> Unit
        }
    }
    private val probe = button("检测声音") { start(true) }
    private val copy = button("重新复制") { session.copy() }
    private val clear = button("清空") { session.clear() }
    private val toggle = Switch(activity).apply {
        text = "持续更新剪贴板"; textSize = 15f; setTextColor(ink)
        isSaveEnabled = false; isChecked = session.live
        setOnCheckedChangeListener { _, on -> session.toggle(on) }
    }
    private val reminder = label("", 12, rust)
    private val meter = ProgressBar(activity, null, android.R.attr.progressBarStyleHorizontal).apply { max = 65 }

    init {
        @Suppress("DEPRECATION")
        if (Build.VERSION.SDK_INT >= 30) activity.window.setDecorFitsSystemWindows(false)
        root.setOnApplyWindowInsetsListener { _, insets ->
            if (Build.VERSION.SDK_INT >= 30) {
                val bars = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout())
                root.setPadding(bars.left, bars.top, bars.right, bars.bottom)
            }
            insets
        }
        val column = column().apply {
            setPadding(dp(20), dp(22), dp(20), dp(24))
            cell(row().apply {
                addView(ImageView(activity).apply {
                    setImageResource(R.drawable.ic_wave); setColorFilter(jade)
                }, dp(30), dp(30))
                part(label("听题剪贴板", 23, ink, true), margin = 10, h = -2)
                phase.setPadding(dp(12), dp(6), dp(12), dp(6)); phase.background = fill(soft, 18)
                addView(phase)
            })
            cell(row().apply {
                background = fill(Color.rgb(226, 234, 236))
                setPadding(dp(4), dp(4), dp(4), dp(4))
                part(selectorZh, h = 46); part(selectorEn, margin = 4, h = 46)
            }, 20)
            cell(row().apply {
                part(main, 1.8f, h = 54); part(probe, 1f, 10, 54)
            }, 14)
            cell(state, 16)
            cell(meter, 4, 8)
            cell(stats, 4)
            cell(warning, 6)
            cell(column().apply {
                setPadding(dp(16), dp(15), dp(16), dp(10)); background = fill(white, 18)
                cell(row().apply {
                    part(label("识别文字", 15, ink, true), h = -2); addView(count)
                })
                box.addView(transcript, ViewGroup.LayoutParams(-1, -2))
                cell(box, 14, 142)
                cell(copyInfo, 8)
                cell(row().apply { part(copy, 1.5f); part(clear, 1f, 10) }, 8)
            }, 14)
            cell(toggle, 12, 48)
            cell(label("默认结束后复制。持续更新仅在前台生效，约每 250 毫秒一次。后台停止后，请回到这里点按复制。", 13, dim))
            cell(reminder, 8)
            cell(label("系统会询问录音与共享权限。只处理允许采集的播放声，不用麦克风，不保存录音，不上传。系统剪贴板历史或同步可能保留文字。", 12, dim), 12)
        }
        root.addView(column, ViewGroup.LayoutParams(-1, -2))
    }

    private var previous: String? = null
    fun render() {
        val s = session
        val idle = s.phase == Phase.IDLE
        phase.text = when (s.phase) {
            Phase.IDLE -> "空闲"
            Phase.PREPARING -> "准备中"
            Phase.LISTENING -> if (s.probe) "检测中" else "监听中"
            Phase.STOPPING -> "收尾中"
        }
        selectorZh.paint(idle, if (!app.english) white else Color.TRANSPARENT, if (!app.english) jade else dim)
        selectorEn.paint(idle, if (app.english) white else Color.TRANSPARENT, if (app.english) jade else dim)
        main.text = when (s.phase) {
            Phase.IDLE -> "开始监听"
            Phase.PREPARING -> "取消"
            Phase.LISTENING -> if (s.probe) "结束检测" else "结束并复制"
            Phase.STOPPING -> "正在停止…"
        }
        main.paint(s.phase != Phase.STOPPING, if (idle) jade else rust, white)
        probe.paint(idle, white, jade)
        state.text = s.message
        val reading = s.signal
        meter.progress = ((reading?.db ?: -96) + 65).coerceIn(0, 65)
        meter.visibility = if (!idle) View.VISIBLE else View.GONE
        stats.text = if (reading == null) "检测声音不会识别或复制。请单独播放待测来源。"
            else reading.details + if (s.probe) "\n" + reading.toneText else ""
        warning.text = s.warning
        warning.visibility = if (s.warning.isEmpty()) View.GONE else View.VISIBLE
        if (previous != s.text) {
            previous = s.text
            transcript.text = s.text.ifEmpty { "识别内容会显示在这里。\n每次开始会清空上一段，最多保留最近 3000 字。" }
            transcript.setTextColor(if (s.text.isEmpty()) dim else ink)
            count.text = activity.getString(R.string.counter, characterCount(s.text))
            box.post { box.scrollTo(0, if (s.text.isEmpty()) 0 else transcript.height) }
        }
        copyInfo.text = when (s.copyState) {
            CopyState.NONE -> ""
            CopyState.EMPTY -> "没有可复制的文字"
            CopyState.COPIED -> "已复制到剪贴板"
            CopyState.FAILED -> "复制失败，请重新复制"
            CopyState.PENDING -> "文字已就绪，点按复制"
        }
        copyInfo.visibility = if (copyInfo.text.isEmpty()) View.GONE else View.VISIBLE
        copy.text = if (s.copyState == CopyState.PENDING) "复制文字" else "重新复制"
        copy.paint(s.text.isNotBlank() && s.phase != Phase.STOPPING, soft, jade)
        clear.paint(idle && s.text.isNotBlank(), paper, dim)
        reminder.text = if (!app.getSystemService(NotificationManager::class.java).areNotificationsEnabled())
            "开启系统通知后，可在通知栏停止。关闭通知时请返回应用操作。" else ""
        reminder.visibility = if (reminder.text.isEmpty()) View.GONE else View.VISIBLE
    }

    private fun characterCount(s: String): Int {
        val it = java.text.BreakIterator.getCharacterInstance(java.util.Locale.ROOT)
        it.setText(s)
        var n = 0
        while (it.next() != java.text.BreakIterator.DONE) n++
        return n
    }
}
