package app.watchlink

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.Manifest
import android.bluetooth.BluetoothAdapter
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

    /** Turning Bluetooth off silently ends the link, so start it over when Bluetooth is back. */
    private val bluetoothSwitch = object : android.content.BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            when (i.getIntExtra(BluetoothAdapter.EXTRA_STATE, -1)) {
                BluetoothAdapter.STATE_OFF -> { link?.stop(); link = null; LinkLog.log("Bluetooth is off") }
                BluetoothAdapter.STATE_ON -> if (link == null) link = LinkServer(c, LinkLog::log).also { it.start() }
            }
        }
    }

    private val callHistory = CallHistory()

    override fun onCreate() {
        super.onCreate()
        registerReceiver(bluetoothSwitch, android.content.IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED), Context.RECEIVER_EXPORTED)
        registerReceiver(callHistory, android.content.IntentFilter(android.telephony.TelephonyManager.ACTION_PHONE_STATE_CHANGED), Context.RECEIVER_EXPORTED)
    }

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

    override fun onDestroy() { unregisterReceiver(bluetoothSwitch); unregisterReceiver(callHistory); link?.stop(); link = null; LinkLog.log("service stopped"); super.onDestroy() }
}
