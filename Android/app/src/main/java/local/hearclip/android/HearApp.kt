package local.hearclip.android

import android.app.Application
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.os.*

class HearApp : Application() {
    val main = Handler(Looper.getMainLooper())
    private val clock = object : Clock {
        override fun now() = SystemClock.elapsedRealtime()
        override fun after(ms: Long, task: () -> Unit): Timer {
            val callback = Runnable(task)
            main.postDelayed(callback, ms)
            return Timer { main.removeCallbacks(callback) }
        }
    }
    var foreground = false
    val session = Session(clock, ::copyToDevice)
    var service: PlaybackService? = null
    val preferences by lazy { getSharedPreferences("settings", MODE_PRIVATE) }
    var english: Boolean
        get() = preferences.getBoolean("english", false)
        set(value) {
            if (session.phase == Phase.IDLE) preferences.edit().putBoolean("english", value).apply()
        }
    fun stopFromUi() {
        val id = session.id
        val owner = service
        if (owner != null && owner.owns(id)) owner.stop(id)
        else if (session.stop(id) != null) session.complete(id)
    }

    private fun copyToDevice(text: String): CopyState {
        if (!foreground) return CopyState.PENDING
        return try {
            val clip = ClipData.newPlainText("听题剪贴板", text)
            clip.description.extras = PersistableBundle().apply {
                val key = if (Build.VERSION.SDK_INT >= 33) ClipDescription.EXTRA_IS_SENSITIVE
                          else "android.content.extra.IS_SENSITIVE"
                putBoolean(key, true)
            }
            getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
            CopyState.COPIED
        } catch (_: RuntimeException) { CopyState.FAILED }
    }
}
