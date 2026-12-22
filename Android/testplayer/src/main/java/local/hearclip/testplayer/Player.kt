package local.hearclip.testplayer

import android.app.Activity
import android.content.Intent
import android.media.projection.MediaProjectionManager
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Bundle
import android.view.Gravity
import android.widget.*

/** An external source, distributed separately for QA. It never records or reads the clipboard. */
class Player : Activity() {
    private var player: MediaPlayer? = null
    private lateinit var state: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(40, 140, 40, 120)
        }
        state = TextView(this).apply { text = "仅播放合成样音"; textSize = 21f }
        column.addView(state)
        val actions = listOf(
            "probe" to "双音 · 允许", "blocked" to "双音 · 禁止采集",
            "voice" to "双音 · 通信用途", "zh" to "普通话", "en" to "English (US)",
            "longzh" to "循环中文", "longen" to "循环英语", "stop" to "停止"
        )
        actions.forEach { (key, label) ->
            column.addView(Button(this).apply {
                text = label
                isAllCaps = false
                setOnClickListener { play(key) }
            }, -1, -2)
        }
        column.addView(Button(this).apply {
            text = "申请第二次共享以触发系统撤销"
            setOnClickListener {
                @Suppress("DEPRECATION")
                startActivityForResult(getSystemService(MediaProjectionManager::class.java).createScreenCaptureIntent(), 222)
            }
        }, -1, -2)
        setContentView(ScrollView(this).apply { addView(column) })
        if (savedInstanceState == null && intent.getStringExtra("play") in actions.map { it.first })
            play(intent.getStringExtra("play")!!)
    }

    @Deprecated("System projection authorization")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 222 && resultCode == RESULT_OK && data != null) {
            startForegroundService(Intent(this, ProjectionCheck::class.java).putExtra("approval", data))
            state.text = "已请求空投影，请核对系统状态"
        }
    }
    private fun play(key: String) {
        player?.release()
        player = null
        if (key == "stop") { state.text = "已停止"; return }
        val file = when (key) {
            "zh", "longzh" -> "zh-CN.wav"
            "en", "longen" -> "en-US.wav"
            else -> "probe.wav"
        }
        val attrs = AudioAttributes.Builder()
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .setUsage(if (key == "voice") AudioAttributes.USAGE_VOICE_COMMUNICATION else AudioAttributes.USAGE_MEDIA)
            .setAllowedCapturePolicy(if (key == "blocked") AudioAttributes.ALLOW_CAPTURE_BY_NONE else AudioAttributes.ALLOW_CAPTURE_BY_ALL)
            .build()
        val p = MediaPlayer()
        player = p
        try {
            p.setAudioAttributes(attrs)
            assets.openFd(file).use { p.setDataSource(it.fileDescriptor, it.startOffset, it.length) }
            p.isLooping = key.startsWith("long")
            p.setOnCompletionListener { state.text = "已播放完 · $key" }
            p.setOnErrorListener { _, what, extra -> state.text = "播放失败 $what / $extra"; true }
            p.prepare()
            state.text = "播放中 · $key · ${p.duration} ms"
            p.start()
        } catch (_: Exception) {
            p.release()
            player = null
            state.text = "样音缺失或无法播放"
        }
    }
    override fun onDestroy() { player?.release(); player = null; super.onDestroy() }
}
