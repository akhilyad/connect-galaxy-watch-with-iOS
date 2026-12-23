package app.watchlink

import android.Manifest
import android.app.NotificationManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.BatteryManager
import java.io.File
import java.util.TimeZone
import java.util.concurrent.ConcurrentHashMap

/** When something last really came through, which says more about the link than "connected" does. */
object Seen {
    private val last = ConcurrentHashMap<String, Long>()
    private fun prefs(ctx: Context) = ctx.getSharedPreferences("seen", Context.MODE_PRIVATE)
    fun mark(ctx: Context, what: String) {
        val now = System.currentTimeMillis()
        val before = last.put(what, now)
        if (before == null || now - before > 60_000) prefs(ctx).edit().putLong(what, now).apply()   // music reports often, so spare the storage
    }
    fun at(ctx: Context, what: String): Long = last[what] ?: prefs(ctx).getLong(what, 0L)
}

/**
 * What happened to each alert and call: type and outcome only, never who or what it said.
 * Lines go to the day's events.csv ("ms,kind,outcome") and reach the iPhone with the health files.
 */
object Events {
    fun record(ctx: Context, kind: String, outcome: String) {
        runCatching { Health.store(ctx).addEvent(System.currentTimeMillis(), kind, outcome) }.onFailure { LinkLog.log("could not note an event: $it") }
    }

    /** ANCS categories: 1 incoming call, 2 missed call, 4 social (messages). */
    fun kind(category: Int) = when (category) { 1 -> "call"; 2 -> "missed"; 4 -> "message"; else -> "alert" }

    private var audio: Boolean? = null
    private var batteryAt = 0L

    /** Called every few minutes. */
    @Synchronized fun tick(ctx: Context) {
        val now = CallControl.audioLink(ctx)
        if (audio != null && audio != now) record(ctx, "audio", if (now) "up" else "down")
        audio = now
        if (System.currentTimeMillis() - batteryAt > 3_600_000) { batteryAt = System.currentTimeMillis(); record(ctx, "battery", Status.battery(ctx).toString()) }
    }
}

/** The answer to the iPhone's status question: "key=value" lines. Times are milliseconds, 0 means never. */
object Status {
    fun battery(ctx: Context) = ctx.getSystemService(BatteryManager::class.java).getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)

    private fun granted(ctx: Context, p: String) = if (ctx.checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED) 1 else 0
    /** The files go once the iPhone has them, so the time of the last reading is also kept on its own. */
    private fun newest(ctx: Context, name: String) =
        maxOf(Seen.at(ctx, name), File(ctx.filesDir, "rec").listFiles().orEmpty().maxOfOrNull { File(it, name).lastModified() } ?: 0L)

    fun text(ctx: Context): String {
        val now = System.currentTimeMillis()
        return listOf(
            "app" to ctx.packageManager.getPackageInfo(ctx.packageName, 0).versionName,
            "model" to android.os.Build.MODEL,
            "time" to now, "utcoffset" to TimeZone.getDefault().getOffset(now) / 1000,
            "battery" to battery(ctx), "charging" to if (ctx.getSystemService(BatteryManager::class.java).isCharging) 1 else 0,
            "alerts" to if (NowPlaying.notifications) 1 else 0,
            "shown" to if (ctx.getSystemService(NotificationManager::class.java).areNotificationsEnabled()) 1 else 0,
            "audio" to if (CallControl.audioLink(ctx)) 1 else 0,
            "media" to if (NowPlaying.connected) 1 else 0,
            "lastalert" to Seen.at(ctx, "alert"), "lastcall" to Seen.at(ctx, "call"), "lastmedia" to Seen.at(ctx, "media"), "lastreply" to Seen.at(ctx, "reply"),
            "heartok" to granted(ctx, Manifest.permission.BODY_SENSORS), "stepsok" to granted(ctx, Manifest.permission.ACTIVITY_RECOGNITION),
            "lastheart" to newest(ctx, "hr.csv"), "laststeps" to newest(ctx, "steps.csv"),
            "rulesum" to Rules.checksum(ctx), "photosum" to Photo.checksum(ctx), "tileadded" to if (app.watchlink.tiles.Glance.isAdded(ctx)) 1 else 0,
        ).plus(Controls.lines(ctx)).joinToString("") { "${it.first}=${it.second}\n" }
    }
}

/** Buzzes and rings so the watch can be found. Stops by itself. */
object FindWatch {
    private const val MS = 20_000L
    private val main = android.os.Handler(android.os.Looper.getMainLooper())
    private var tone: android.media.Ringtone? = null

    fun set(ctx: Context, on: Boolean) { main.post {
        main.removeCallbacksAndMessages(null)
        val vibrator = ctx.getSystemService(android.os.VibratorManager::class.java).defaultVibrator
        vibrator.cancel(); tone?.stop(); tone = null
        if (!on) return@post
        LinkLog.log("find: the iPhone is looking for this watch")
        vibrator.vibrate(android.os.VibrationEffect.createWaveform(longArrayOf(0, 600, 400), 0))
        tone = android.media.RingtoneManager.getRingtone(ctx, android.media.RingtoneManager.getDefaultUri(android.media.RingtoneManager.TYPE_ALARM))?.apply {
            audioAttributes = android.media.AudioAttributes.Builder().setUsage(android.media.AudioAttributes.USAGE_ALARM).build(); play()
        }
        main.postDelayed({ set(ctx, false) }, MS)
    } }
}
