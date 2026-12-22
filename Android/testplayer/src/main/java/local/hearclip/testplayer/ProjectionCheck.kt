package local.hearclip.testplayer

import android.app.*
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.IBinder

/**
 * QA only. The user explicitly approves a second, empty projection, so Android
 * ends the first one. No virtual display, audio source, recording, or network.
 */
class ProjectionCheck : Service() {
    override fun onBind(intent: Intent?): IBinder? = null
    @Suppress("DEPRECATION")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel("qa", "系统撤销测试", NotificationManager.IMPORTANCE_LOW))
        val n = Notification.Builder(this, "qa")
            .setSmallIcon(android.R.drawable.ic_media_pause)
            .setContentTitle("对照测试 · 建立后立即停止")
            .build()
        try {
            startForeground(201, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
            val data: Intent? = if (Build.VERSION.SDK_INT >= 33) intent?.getParcelableExtra("approval", Intent::class.java)
                else intent?.getParcelableExtra("approval")
            if (data != null) getSystemService(MediaProjectionManager::class.java)
                .getMediaProjection(Activity.RESULT_OK, data)?.stop()
        } finally {
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf(startId)
        }
        return START_NOT_STICKY
    }
}
