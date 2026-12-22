package app.watchlink

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.IBinder

/** Keeps the Bluetooth link (file sync server + iPhone notification client) alive when the screen is off. */
class LinkService : Service() {
    companion object {
        /** Android refuses to start this kind of service without the Bluetooth permission, so check it first. */
        fun start(ctx: Context) {
            if (ctx.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED ||
                ctx.checkSelfPermission(Manifest.permission.BLUETOOTH_ADVERTISE) != PackageManager.PERMISSION_GRANTED) return
            runCatching { ctx.startForegroundService(Intent(ctx, LinkService::class.java)) }
                .onFailure { LinkLog.log("could not start the link: $it") }
        }
    }

    private var link: LinkServer? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        LinkLog.init(this)
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel("link", "Phone link", NotificationManager.IMPORTANCE_MIN))
        val n = Notification.Builder(this, "link").setContentTitle("WatchLink phone link")
            .setSmallIcon(android.R.drawable.stat_sys_data_bluetooth).setOngoing(true).build()
        startForeground(3, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        if (link == null) {
            LinkLog.log("service started")
            link = LinkServer(this, LinkLog::log).also { it.start() }
        }
        return START_STICKY
    }

    override fun onDestroy() { link?.stop(); link = null; LinkLog.log("service stopped"); super.onDestroy() }
}
