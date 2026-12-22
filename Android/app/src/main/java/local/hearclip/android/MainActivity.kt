package local.hearclip.android

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Bundle
import android.view.WindowManager

class MainActivity : Activity() {
    private val app get() = application as HearApp
    private val session get() = app.session
    private lateinit var screen: Screen
    private var pendingId = -1L
    private var requestKey = -1

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!BuildConfig.DEBUG) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        pendingId = savedInstanceState?.getLong("pending", -1) ?: -1
        requestKey = savedInstanceState?.getInt("request", -1) ?: -1
        screen = Screen(this, app, ::start)
        setContentView(screen.root)
    }
    override fun onSaveInstanceState(outState: Bundle) {
        outState.putLong("pending", pendingId)
        outState.putInt("request", requestKey)
        super.onSaveInstanceState(outState)
    }
    override fun onStart() {
        super.onStart()
        session.changed = screen::render
        screen.render()
    }
    override fun onResume() {
        super.onResume()
        app.foreground = true
        screen.render()
    }
    override fun onPause() { app.foreground = false; super.onPause() }
    override fun onStop() { session.changed = {}; super.onStop() }
    override fun onDestroy() {
        if (isFinishing && valid() && app.service == null) app.stopFromUi()
        super.onDestroy()
    }
    private fun valid() = session.active(pendingId) && session.phase == Phase.PREPARING
    private fun start(probe: Boolean) {
        pendingId = session.begin(probe) ?: return
        requestKey = (pendingId % 30000).toInt() + 101
        val permissions = mutableListOf<String>()
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED)
            permissions.add(Manifest.permission.RECORD_AUDIO)
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED &&
            !app.preferences.getBoolean("askedNotifications", false)) {
            permissions.add(Manifest.permission.POST_NOTIFICATIONS)
            app.preferences.edit().putBoolean("askedNotifications", true).apply()
        }
        if (permissions.isEmpty()) requestProjection()
        else requestPermissions(permissions.toTypedArray(), requestKey)
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != requestKey || !valid()) return
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED)
            session.fail(pendingId, "未获录音权限。系统播放采集需要此权限，可在应用设置中允许。")
        else requestProjection()
    }
    @Suppress("DEPRECATION")
    private fun requestProjection() {
        if (!valid()) return
        try {
            val manager = getSystemService(MediaProjectionManager::class.java)
            startActivityForResult(manager.createScreenCaptureIntent(), requestKey)
        } catch (_: RuntimeException) { session.fail(pendingId, "此设备无法发起系统共享。") }
    }
    @Deprecated("Platform permission result")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != requestKey || !valid()) return
        val id = pendingId
        pendingId = -1
        if (resultCode != RESULT_OK || data == null) {
            session.fail(id, "已取消本次共享授权，剪贴板未改动。")
            return
        }
        try {
            startForegroundService(Intent(this, PlaybackService::class.java)
                .putExtra(PlaybackService.ID, id).putExtra(PlaybackService.GRANT, data))
        } catch (_: RuntimeException) { session.fail(id, "无法启动前台服务，请回到应用重新授权。") }
    }
}
