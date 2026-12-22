package app.watchlink

import android.content.Context
import android.util.Log
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Every link event goes to logcat and to files/link.log, so history survives a dropped debugging connection. */
object LinkLog {
    private var file: File? = null
    private val recent = ArrayDeque<String>()
    private val fmt = SimpleDateFormat("HH:mm:ss.SSS", Locale.US)
    @Volatile var onLine: ((String) -> Unit)? = null

    @Synchronized fun init(ctx: Context) {
        if (file != null) return
        file = File(ctx.filesDir, "link.log").also { if (it.length() > 500_000) it.renameTo(File(ctx.filesDir, "link.old.log")) }
    }

    @Synchronized fun log(text: String) {
        val line = "${fmt.format(Date())} $text"
        Log.i("WatchLink", text)
        runCatching { file?.appendText(line + "\n") }
        recent.addLast(line); while (recent.size > 14) recent.removeFirst()
        onLine?.invoke(line)
    }

    @Synchronized fun tail(): List<String> = recent.toList()
}
