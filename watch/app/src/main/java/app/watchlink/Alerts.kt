package app.watchlink

import android.content.Context

/** Whether an iPhone notification makes the watch buzz. */
object Alerts {
    private const val SILENT = 1             // ANCS event flag bit 0
    private const val CATEGORY_SOCIAL = 4    // messages, including WhatsApp and Messages

    /** The iPhone marks messages as silent in many everyday cases, so by default they buzz here anyway. */
    fun buzz(flags: Int, category: Int, allMessages: Boolean) = flags and SILENT == 0 || (allMessages && category == CATEGORY_SOCIAL)

    private fun prefs(ctx: Context) = ctx.getSharedPreferences("settings", Context.MODE_PRIVATE)
    fun allMessages(ctx: Context) = prefs(ctx).getBoolean("buzz for all messages", true)
    fun setAllMessages(ctx: Context, on: Boolean) = prefs(ctx).edit().putBoolean("buzz for all messages", on).apply()
}
