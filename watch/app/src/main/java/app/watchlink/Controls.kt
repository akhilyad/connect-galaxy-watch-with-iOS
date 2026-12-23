package app.watchlink

import android.app.NotificationManager
import android.content.Context
import android.media.AudioManager
import android.provider.Settings
import app.watchlink.tiles.Glance

/**
 * Quick settings the iPhone app can see and change. Each one reports its real value, read back from the watch,
 * so the iPhone never has to guess whether a change took effect.
 */
class Control(
    val key: String, val min: Int, val max: Int,
    val allowed: (Context) -> Boolean, val read: (Context) -> Int?, val write: (Context, Int) -> Unit)

object Controls {
    /** What became of a change. The numbers are part of the protocol. */
    enum class Outcome(val code: Int) { DONE(0), NOT_ALLOWED(1), UNKNOWN(2), DIFFERENT(3), ASKED(4), CHOOSE_ON_WATCH(6) }
    data class Result(val outcome: Outcome, val value: Int?)

    private fun audio(ctx: Context) = ctx.getSystemService(AudioManager::class.java)
    private fun notifications(ctx: Context) = ctx.getSystemService(NotificationManager::class.java)
    private fun canSecure(ctx: Context) = ctx.checkSelfPermission("android.permission.WRITE_SECURE_SETTINGS") == android.content.pm.PackageManager.PERMISSION_GRANTED

    private fun volume(ctx: Context, key: String, stream: Int) =
        Control(key, audio(ctx).getStreamMinVolume(stream), audio(ctx).getStreamMaxVolume(stream), { true },
            { audio(it).getStreamVolume(stream) }, { c, v -> audio(c).setStreamVolume(stream, v, 0) })

    /** Wear OS keeps these three with the global settings. Apps may only change them after the owner allows it over adb. */
    private fun screen(key: String, setting: String) = Control(key, 0, 1, ::canSecure,
        { Settings.Global.getInt(it.contentResolver, setting, -1).takeIf { v -> v >= 0 } },
        { c, v -> Settings.Global.putInt(c.contentResolver, setting, v) })

    fun all(ctx: Context): List<Control> = listOf(
        volume(ctx, "media", AudioManager.STREAM_MUSIC),
        volume(ctx, "ring", AudioManager.STREAM_RING),
        volume(ctx, "alert", AudioManager.STREAM_NOTIFICATION),
        Control("dnd", 0, 1, { notifications(it).isNotificationPolicyAccessGranted },
            { if (notifications(it).currentInterruptionFilter > NotificationManager.INTERRUPTION_FILTER_ALL) 1 else 0 },
            { c, v -> notifications(c).setInterruptionFilter(if (v == 1) NotificationManager.INTERRUPTION_FILTER_PRIORITY else NotificationManager.INTERRUPTION_FILTER_ALL) }),
        Control("auto", 0, 1, { Settings.System.canWrite(it) },
            { Settings.System.getInt(it.contentResolver, Settings.System.SCREEN_BRIGHTNESS_MODE, -1).takeIf { v -> v >= 0 } },
            { c, v -> Settings.System.putInt(c.contentResolver, Settings.System.SCREEN_BRIGHTNESS_MODE, v) }),
        Control("bright", 1, 255, { Settings.System.canWrite(it) },
            { Settings.System.getInt(it.contentResolver, Settings.System.SCREEN_BRIGHTNESS, -1).takeIf { v -> v >= 0 } },
            { c, v ->
                // The watch would otherwise undo the change as soon as the light around it changes.
                Settings.System.putInt(c.contentResolver, Settings.System.SCREEN_BRIGHTNESS_MODE, Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL)
                Settings.System.putInt(c.contentResolver, Settings.System.SCREEN_BRIGHTNESS, v)
            }),
        screen("always", "ambient_enabled"),
        screen("tilt", "ambient_tilt_to_wake"),
        screen("touch", "ambient_touch_to_wake"),
        Control("tile", 0, Glance.ALL, { true }, { Glance.load(it) }, { c, v -> Glance.save(c, v) }),
    )

    /** For the status answer: "c.key" to "value,min,max,allowed". A value the watch won't tell is "-". */
    fun lines(ctx: Context): List<Pair<String, String>> = face(ctx) + all(ctx).map { c ->
        val value = runCatching { c.read(ctx) }.getOrNull()
        "c.${c.key}" to "${value ?: "-"},${c.min},${c.max},${if (runCatching { c.allowed(ctx) }.getOrDefault(false)) 1 else 0}"
    }

    private fun face(ctx: Context): List<Pair<String, String>> {
        val (choice, state) = Faces.state(ctx)
        return listOf("c.face" to "${choice ?: "-"},0,${Faces.NAMES.size * Faces.COLOURS.size - 1},${if (Faces.supported(ctx)) 1 else 0}", "facestate" to state.word)
    }

    /** "key=value" to its two parts. Null when it is anything else. */
    fun parse(text: String): Pair<String, Int>? {
        val p = text.split('=')
        val value = p.getOrNull(1)?.toIntOrNull() ?: return null
        return if (p.size == 2 && p[0].isNotEmpty()) p[0] to value else null
    }

    fun set(ctx: Context, text: String): Result {
        val (key, wanted) = parse(text) ?: return Result(Outcome.UNKNOWN, null)
        if (key == "face") return Faces.choose(ctx, wanted)
        val c = all(ctx).firstOrNull { it.key == key } ?: return Result(Outcome.UNKNOWN, null)
        return apply(wanted, c.min, c.max, runCatching { c.allowed(ctx) }.getOrDefault(false), { c.read(ctx) }, { c.write(ctx, it) }).also { LinkLog.log("setting $key: ${it.outcome}") }
    }

    /** Writes, then reads back. Some settings need a moment before they show their new value. */
    fun apply(wanted: Int, min: Int, max: Int, allowed: Boolean, read: () -> Int?, write: (Int) -> Unit, pause: (Long) -> Unit = Thread::sleep): Result {
        fun now() = runCatching { read() }.getOrNull()
        if (!allowed) return Result(Outcome.NOT_ALLOWED, now())
        val value = wanted.coerceIn(min, max)
        try { write(value) } catch (e: SecurityException) { return Result(Outcome.NOT_ALLOWED, now()) }
        repeat(5) { if (now() == value) return Result(Outcome.DONE, value); pause(100) }
        return Result(Outcome.DIFFERENT, now())
    }
}
