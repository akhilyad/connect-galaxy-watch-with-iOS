package app.watchlink

import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.os.Bundle
import android.text.format.DateUtils
import android.view.Gravity
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** The iPhone's latest messages and other alerts, kept in this app's private storage on the watch only. */
object Recent {
    data class Item(val time: Long, val app: String, val title: String, val text: String)
    const val MAX = 50

    fun encode(items: List<Item>): String = JSONArray().apply {
        items.forEach { put(JSONObject().put("time", it.time).put("app", it.app).put("title", it.title).put("text", it.text)) }
    }.toString()

    fun decode(json: String): List<Item> = JSONArray(json).let { a ->
        (0 until a.length()).map { i -> a.getJSONObject(i).let { Item(it.getLong("time"), it.getString("app"), it.getString("title"), it.getString("text")) } }
    }

    private fun file(ctx: Context) = File(ctx.filesDir, "messages.json")
    @Synchronized fun load(ctx: Context): List<Item> = runCatching { decode(file(ctx).readText()) }.getOrDefault(emptyList())
    /** [replace] is for one the iPhone sends again after reconnecting, which is probably in the list already. */
    fun merge(items: List<Item>, item: Item, replace: Boolean): List<Item> =
        (listOf(item) + items.filterNot { replace && it.app == item.app && it.title == item.title && it.text == item.text })
            .sortedByDescending { it.time }.take(MAX)

    @Synchronized fun add(ctx: Context, item: Item, replace: Boolean) {
        File(ctx.filesDir, "recent.json").delete()   // from version 0.1.7, with wrong times
        runCatching { file(ctx).writeText(encode(merge(load(ctx), item, replace))) }
    }
    @Synchronized fun clear(ctx: Context) { file(ctx).delete() }
}

/** Lists what [Recent] holds, newest first. */
class RecentActivity : AppCompatActivity() {
    override fun onCreate(savedInstanceState: Bundle?) { super.onCreate(savedInstanceState); show() }
    override fun onResume() { super.onResume(); show() }

    private fun show() {
        fun text(s: String, size: Float, color: Int, bold: Boolean = false) = TextView(this).apply {
            text = s; textSize = size; setTextColor(color); if (bold) setTypeface(typeface, Typeface.BOLD)
        }
        val grey = 0xFF9E9EA3.toInt()
        val list = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(50, 70, 50, 110) }
        list.addView(text("From the iPhone", 17f, Color.WHITE, true).apply { gravity = Gravity.CENTER })
        val items = Recent.load(this)
        if (items.isEmpty()) list.addView(text("New messages will show here", 14f, grey).apply { gravity = Gravity.CENTER; setPadding(0, 20, 0, 0) })
        items.forEach {
            list.addView(text("${it.app} · ${DateUtils.getRelativeTimeSpanString(it.time, System.currentTimeMillis(), DateUtils.MINUTE_IN_MILLIS)}", 11f, grey).apply { setPadding(0, 24, 0, 0) })
            list.addView(text(it.title, 15f, Color.WHITE, true))
            if (it.text.isNotEmpty()) list.addView(text(it.text, 14f, 0xFFD1D1D6.toInt()))
        }
        setContentView(ScrollView(this).apply { setBackgroundColor(Color.BLACK); addView(list) })
    }
}
