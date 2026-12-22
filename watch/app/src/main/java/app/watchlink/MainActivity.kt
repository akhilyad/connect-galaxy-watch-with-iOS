package app.watchlink

import android.Manifest
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AlertDialog
import androidx.appcompat.app.AppCompatActivity

/** Watch home screen: is the iPhone connected, when did health data last reach it, and the few things to do about it. */
class MainActivity : AppCompatActivity() {
    private lateinit var status: TextView
    private lateinit var detail: TextView
    private lateinit var allow: Button
    private lateinit var pair: Button
    private lateinit var log: TextView
    private val handler = Handler(Looper.getMainLooper())

    private val permissions = arrayOf(
        Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_ADVERTISE, Manifest.permission.POST_NOTIFICATIONS,
        Manifest.permission.ANSWER_PHONE_CALLS, Manifest.permission.READ_PHONE_STATE, Manifest.permission.CALL_PHONE,
        Manifest.permission.READ_CALL_LOG, Manifest.permission.WRITE_CALL_LOG,
        Manifest.permission.BODY_SENSORS, Manifest.permission.ACTIVITY_RECOGNITION)

    private val askBackground = registerForActivityResult(ActivityResultContracts.RequestPermission()) { begin() }
    private val ask = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        // Android only lets an app ask for background sensor access after the foreground one was granted.
        if (granted(Manifest.permission.BODY_SENSORS) && !granted(Manifest.permission.BODY_SENSORS_BACKGROUND))
            askBackground.launch(Manifest.permission.BODY_SENSORS_BACKGROUND)
        begin()
    }

    private fun granted(p: String) = checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED
    private fun missing() = permissions.filterNot(::granted)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        LinkLog.init(this)
        fun text(size: Float, color: Int, bold: Boolean = false) = TextView(this).apply {
            textSize = size; setTextColor(color); gravity = Gravity.CENTER; setPadding(0, 6, 0, 6)
            if (bold) setTypeface(typeface, Typeface.BOLD)
        }
        fun pill(label: String, onClick: () -> Unit) = Button(this).apply {
            text = label; setTextColor(Color.WHITE); textSize = 16f; isAllCaps = false
            background = GradientDrawable().apply { cornerRadius = 80f; setColor(0xFF2C2C2E.toInt()) }
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 110).apply { setMargins(0, 8, 0, 8) }
            setOnClickListener { onClick() }
        }
        status = text(20f, Color.WHITE, true)
        detail = text(14f, GREY)
        allow = pill("Allow access") { ask.launch(missing().toTypedArray()) }
        pair = pill("Pair iPhone") { togglePairing() }
        log = text(9f, GREY).apply { gravity = Gravity.START; visibility = View.GONE }
        setContentView(ScrollView(this).apply {
            setBackgroundColor(Color.BLACK)
            addView(LinearLayout(this@MainActivity).apply {
                orientation = LinearLayout.VERTICAL; setPadding(50, 80, 50, 100)
                addView(status); addView(detail); addView(allow); addView(pair)
                addView(pill("Messages") { startActivity(Intent(this@MainActivity, RecentActivity::class.java)) })
                addView(pill("Music") { startActivity(Intent(this@MainActivity, MusicActivity::class.java)) })
                fun buzzLabel() = "Buzz for all messages: " + if (Alerts.allMessages(this@MainActivity)) "on" else "off"
                lateinit var buzz: Button
                buzz = pill(buzzLabel()) { Alerts.setAllMessages(this@MainActivity, !Alerts.allMessages(this@MainActivity)); buzz.text = buzzLabel() }
                buzz.textSize = 13f
                addView(buzz)
                addView(pill("Unpair iPhone") { confirmForget() })
                addView(pill("Details") { log.visibility = if (log.visibility == View.GONE) View.VISIBLE else View.GONE })
                addView(log)
            })
        })
        if (missing().isNotEmpty()) ask.launch(missing().toTypedArray()) else begin()
    }

    private fun begin() { LinkService.start(this); Health.register(this) }

    private fun togglePairing() {
        val link = LinkServer.current
        when {
            link == null -> { Pairing.error = "Turn on the watch's Bluetooth, then try again."; LinkService.start(this) }
            Pairing.active -> link.stopPairing()
            else -> link.startPairing()
        }
    }

    private fun confirmForget() {
        AlertDialog.Builder(this).setMessage("Unpair the iPhone? You will need to pair again.")
            .setPositiveButton("Unpair") { _, _ -> forget() }.setNegativeButton("Keep", null).show()
    }

    /** Clears the watch's side of the pairing. Android has no public call for this, so it may be refused. */
    private fun forget() {
        val saved = Phone.address(this)
        val phones = runCatching {
            getSystemService(BluetoothManager::class.java).adapter.bondedDevices.filter { it.address == saved || it.name.orEmpty().contains("iPhone", ignoreCase = true) }
        }.getOrDefault(emptyList())
        val failed = phones.filterNot { d -> runCatching { BluetoothDevice::class.java.getMethod("removeBond").invoke(d) as Boolean }.getOrDefault(false) }
        if (failed.isEmpty()) { Phone.forget(this); Recent.clear(this) }
        AlertDialog.Builder(this).setMessage(when {
            phones.isEmpty() -> "No iPhone is paired. Check the watch's Bluetooth settings."
            failed.isEmpty() -> "Unpaired. Also forget the watch in the iPhone's Bluetooth settings."
            else -> "The watch refused. Unpair it in the watch's Bluetooth settings."
        }).setPositiveButton("OK", null).show()
    }

    private fun refresh() {
        val blocked = !granted(Manifest.permission.BLUETOOTH_CONNECT) || !granted(Manifest.permission.BLUETOOTH_ADVERTISE)
        allow.visibility = if (missing().isEmpty()) View.GONE else View.VISIBLE
        val known = Phone.address(this) != null
        pair.visibility = if (blocked || NowPlaying.connected) View.GONE else View.VISIBLE
        pair.text = if (Pairing.active) "Stop pairing" else "Pair iPhone"
        status.text = when {
            blocked -> "Needs access"
            NowPlaying.connected -> "iPhone connected"
            Pairing.active -> "Ready to pair"
            known -> "Looking for iPhone"
            else -> "No iPhone yet"
        }
        status.setTextColor(if (NowPlaying.connected) 0xFF30D158.toInt() else Color.WHITE)
        detail.text = when {
            blocked -> "Allow Bluetooth so the watch can find the iPhone"
            NowPlaying.connected && !NowPlaying.notifications -> "Notifications are off. On the iPhone: Settings, Bluetooth, (i), Share System Notifications"
            Pairing.active -> "On the iPhone, open Settings, Bluetooth and tap ${Pairing.name}"
            Pairing.error != null && !NowPlaying.connected -> Pairing.error
            NowPlaying.connected && !CallControl.audioLink(this) -> "To talk on calls here: on the iPhone, open Settings, Bluetooth and tap this watch"
            NowPlaying.connected -> if (LastSync.load(this) == 0L) "Notifications are on" else "Health: ${LastSync.describe(this)}"
            known -> "It connects by itself when the iPhone is near"
            else -> "First turn off Bluetooth on any other phone paired with this watch"
        }
        log.text = LinkLog.tail().takeLast(8).joinToString("\n")
        handler.postDelayed(::refresh, 1000)
    }

    override fun onResume() { super.onResume(); refresh() }
    override fun onPause() { handler.removeCallbacksAndMessages(null); super.onPause() }

    private companion object { const val GREY = 0xFF9E9EA3.toInt() }
}
