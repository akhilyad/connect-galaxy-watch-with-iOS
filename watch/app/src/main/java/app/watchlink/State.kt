package app.watchlink

import android.content.Context

/** What the iPhone is playing, as reported over the Apple Media Service. */
object NowPlaying {
    @Volatile var title = ""
    @Volatile var artist = ""
    @Volatile var playing = false
    @Volatile var connected = false
    @Volatile var notifications = false   // false when Share System Notifications is off on the iPhone
    @Volatile var positionMs = 0L
    @Volatile var durationMs = 0L
    @Volatile var rate = 1f
    @Volatile var stamp = 0L   // SystemClock.elapsedRealtime() when positionMs was reported
}

/** When the iPhone last finished downloading from this watch, as reported by the iPhone. */
object LastSync {
    fun save(ctx: Context, epochSeconds: Long) { ctx.getSharedPreferences("watchlink", Context.MODE_PRIVATE).edit().putLong("lastSync", epochSeconds).apply() }
    fun load(ctx: Context): Long = ctx.getSharedPreferences("watchlink", Context.MODE_PRIVATE).getLong("lastSync", 0L)

    fun describe(ctx: Context): String {
        val t = load(ctx)
        if (t == 0L) return "Not synced yet"
        val minutes = (System.currentTimeMillis() / 1000 - t) / 60
        return "Synced " + when {
            minutes < 1 -> "just now"
            minutes < 60 -> "$minutes min ago"
            minutes < 24 * 60 -> "${minutes / 60} h ago"
            else -> "${minutes / (24 * 60)} d ago"
        }
    }
}

/** Name to phone number list sent from the iPhone app (with the person's permission), so the watch can place a call by name. */
object Contacts {
    private val buffer = StringBuilder()

    /** Chunks arrive in order: flag bit 0 starts a new list, bit 1 ends it. */
    fun receive(ctx: Context, flag: Int, text: String) {
        if (flag and 1 != 0) buffer.setLength(0)
        buffer.append(text)
        if (flag and 2 != 0) ctx.getSharedPreferences("watchlink", Context.MODE_PRIVATE).edit().putString("contacts", buffer.toString()).apply()
    }

    private fun norm(s: String) = s.trim().lowercase().replace(Regex("\\s+"), " ")

    /** The number for a caller shown as a name or as a number itself; null when unknown. */
    fun numberFor(ctx: Context, who: String): String? {
        val digits = who.filter { it.isDigit() || it == '+' }
        if (digits.count { it.isDigit() } >= 6 && who.all { it.isDigit() || it in "+ -()" }) return digits
        val want = norm(who)
        val all = ctx.getSharedPreferences("watchlink", Context.MODE_PRIVATE).getString("contacts", null) ?: return null
        return all.lineSequence().map { it.split('\t') }.firstOrNull { it.size == 2 && norm(it[0]) == want }?.get(1)
    }
}
