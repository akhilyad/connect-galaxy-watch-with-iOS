package app.watchlink

import android.content.Context
import java.time.LocalTime

/** Alert choices made in the iPhone app and applied here, so they keep working when that app is closed. */
data class Rules(val muted: Set<String> = emptySet(), val quietFrom: Int? = null, val quietTo: Int? = null) {
    /** [minute] counts from midnight. A range may cross midnight, such as 22:00 to 07:00. */
    fun isQuiet(minute: Int): Boolean {
        val from = quietFrom ?: return false
        val to = quietTo ?: return false
        return if (from <= to) minute in from until to else minute >= from || minute < to
    }

    companion object {
        /** Lines: "mute<TAB>bundle id" and "quiet<TAB>from<TAB>to", in minutes from midnight. Anything else is skipped. */
        fun parse(text: String): Rules {
            val rows = text.lines().map { it.split('\t') }
            val quiet = rows.firstOrNull { it.size == 3 && it[0] == "quiet" }?.drop(1)?.mapNotNull { m -> m.toIntOrNull()?.takeIf { it in 0 until 1440 } }?.takeIf { it.size == 2 }
            return Rules(rows.filter { it.size == 2 && it[0] == "mute" && it[1].isNotEmpty() }.map { it[1] }.toSet(), quiet?.get(0), quiet?.get(1))
        }

        private fun prefs(ctx: Context) = ctx.getSharedPreferences("settings", Context.MODE_PRIVATE)
        fun load(ctx: Context) = parse(prefs(ctx).getString("rules", "").orEmpty())

        /** Lets the iPhone see whether the watch really has the newest rules. */
        fun checksum(text: String) = java.util.zip.CRC32().apply { update(text.toByteArray()) }.value
        fun checksum(ctx: Context) = checksum(prefs(ctx).getString("rules", "").orEmpty())

        private val pending = StringBuilder()
        /** Ordered pieces: flag bit 0 starts a list, bit 1 ends it. */
        fun receive(ctx: Context, flag: Int, text: String) {
            if (flag and 1 != 0) pending.setLength(0)
            pending.append(text)
            if (flag and 2 != 0) { prefs(ctx).edit().putString("rules", pending.toString()).apply(); LinkLog.log("alert rules updated by the iPhone") }
        }

        fun quietNow(ctx: Context) = LocalTime.now().let { load(ctx).isQuiet(it.hour * 60 + it.minute) }
    }
}

/** Apps that have sent something, so the iPhone app can offer a switch for each. iOS gives apps no such list. */
object SeenApps {
    private fun prefs(ctx: Context) = ctx.getSharedPreferences("seen-apps", Context.MODE_PRIVATE)
    fun add(ctx: Context, bundle: String, name: String) {
        if (bundle.isNotEmpty() && prefs(ctx).getString(bundle, null) != name) prefs(ctx).edit().putString(bundle, name).apply()
    }
    fun lines(ctx: Context): String = prefs(ctx).all.entries.sortedBy { it.value.toString().lowercase() }
        .joinToString("") { "${it.key}\t${it.value.toString().replace(Regex("[\\t\\n]"), " ")}\n" }
}
