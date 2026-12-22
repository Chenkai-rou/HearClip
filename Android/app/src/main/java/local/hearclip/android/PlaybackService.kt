package local.hearclip.android

import android.app.*
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.projection.*
import android.os.Build
import android.os.IBinder

class PlaybackService : Service() {
    private val app get() = application as HearApp
    private val session get() = app.session
    private var owner: Long? = null
    private var projection: MediaProjection? = null
    private var callback: MediaProjection.Callback? = null
    private var input: PlaybackInput? = null
    private val notifications get() = getSystemService(NotificationManager::class.java)
    override fun onBind(intent: Intent?): IBinder? = null
    fun owns(id: Long) = owner == id

    private fun notification(id: Long, stopping: Boolean): Notification {
        val back = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP), PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getService(this, id.toInt(), Intent(this, PlaybackService::class.java)
            .setAction(STOP).putExtra(ID, id), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val label = if (session.probe) "正在检测系统播放声" else "正在监听系统播放声"
        val builder = Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_wave)
            .setContentTitle(if (stopping) "正在停止…" else label)
            .setContentText(if (session.probe) "仅检测信号，不转写" else "仅本机处理 · 停止后可返回应用复制")
            .setCategory(Notification.CATEGORY_SERVICE)
            .setOngoing(true).setOnlyAlertOnce(true).setContentIntent(back)
        if (!stopping) builder.addAction(Notification.Action.Builder(null, "停止", stop).build())
        if (Build.VERSION.SDK_INT >= 31) builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        return builder.build()
    }

    @Suppress("DEPRECATION")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val id = intent?.getLongExtra(ID, -1L) ?: -1
        if (intent?.action == STOP) {
            if (owns(id)) stop(id) else if (owner == null) stopSelf(startId)
            return START_NOT_STICKY
        }
        if (owner != null) return START_NOT_STICKY
        if (intent == null || !session.active(id) || session.phase != Phase.PREPARING) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        owner = id
        app.service = this
        session.timedOut = { if (owns(it)) release(it) }
        try {
            val channel = NotificationChannel(CHANNEL, "系统声音监听", NotificationManager.IMPORTANCE_LOW)
            notifications.createNotificationChannel(channel)
            startForeground(NOTICE, notification(id, false), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
            val grant = if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra(GRANT, Intent::class.java)
                else intent.getParcelableExtra(GRANT)
            intent.removeExtra(GRANT)
            checkNotNull(grant)
            val p = getSystemService(MediaProjectionManager::class.java).getMediaProjection(Activity.RESULT_OK, grant)
            checkNotNull(p)
            projection = p
            val cb = object : MediaProjection.Callback() {
                override fun onStop() {
                    if (owns(id)) interrupt(id, "系统已停止共享，播放采集中断。")
                }
            }
            callback = cb
            p.registerCallback(cb, app.main)
            val english = app.english
            val run = PlaybackInput(
                projection = p, makeDecoder = if (session.probe) null else { rate ->
                    LocalDecoder(assets, english, rate) { start, end, value ->
                        post(id) { session.result(id, start, end, value) }
                    }
                },
                ready = { post(id) { session.ready(id) } },
                level = { reading -> post(id) { session.level(id, reading) } },
                status = { message -> post(id) { session.status(id, message) } },
                failure = { message -> post(id) { interrupt(id, message) } },
                finished = { post(id) {
                    release(id)
                    session.complete(id)
                } }
            )
            input = run
            run.start()
        } catch (_: SecurityException) { interrupt(id, "本次共享授权不可用，请重新发起监听。") }
          catch (e: Exception) { interrupt(id, "播放采集启动失败（${e.javaClass.simpleName}）。") }
        return START_NOT_STICKY
    }

    private fun post(id: Long, action: () -> Unit) {
        app.main.post { if (owns(id) && session.active(id)) action() }
    }
    fun stop(id: Long) {
        if (!owns(id)) return
        val finalize = session.stop(id) ?: return
        if (!finalize && !session.probe || input == null) {
            release(id)
            session.complete(id)
            return
        }
        runCatching { notifications.notify(NOTICE, notification(id, true)) }
        input?.stop()
    }
    private fun interrupt(id: Long, message: String) {
        if (!owns(id)) return
        release(id)
        session.fail(id, message)
    }
    private fun release(id: Long, self: Boolean = true) {
        if (!owns(id)) return
        owner = null
        if (app.service === this) app.service = null
        session.timedOut = {}
        input?.cancel()
        input = null
        val p = projection
        projection = null
        callback?.let { cb -> runCatching { p?.unregisterCallback(cb) } }
        callback = null
        runCatching { p?.stop() }
        stopForeground(STOP_FOREGROUND_REMOVE)
        if (self) stopSelf()
    }
    override fun onDestroy() {
        owner?.let { id ->
            release(id, false)
            session.fail(id, "系统已结束监听服务。")
        }
        super.onDestroy()
    }
    companion object {
        const val GRANT = "media-consent"
        const val ID = "session"
        private const val CHANNEL = "playback"
        private const val STOP = "local.hearclip.android.STOP"
        private const val NOTICE = 111
    }
}
