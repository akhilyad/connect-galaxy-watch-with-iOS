package app.watchlink

import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.Gravity
import android.view.WindowManager
import android.widget.ImageButton
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity

/** Music: what is playing on the iPhone, with transport and volume controls. */
class MusicActivity : AppCompatActivity() {
    private lateinit var title: TextView
    private lateinit var artist: TextView
    private lateinit var time: TextView
    private lateinit var bar: ProgressBar
    private lateinit var toggle: ImageButton
    private val handler = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        fun label(size: Float, color: Int, bold: Boolean = false, lines: Int = 1) = TextView(this).apply {
            textSize = size; setTextColor(color); gravity = Gravity.CENTER; maxLines = lines
            ellipsize = android.text.TextUtils.TruncateAt.END
            if (bold) setTypeface(typeface, android.graphics.Typeface.BOLD)
        }
        fun round(icon: Int, size: Int, onClick: () -> Unit) = ImageButton(this).apply {
            setImageResource(icon); setColorFilter(Color.WHITE)
            background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(0xFF2C2C2E.toInt()) }
            layoutParams = LinearLayout.LayoutParams(size, size).apply { setMargins(10, 6, 10, 6) }
            setOnClickListener { onClick() }
        }
        title = label(18f, Color.WHITE, true, 2)
        artist = label(13f, 0xFF8E8E93.toInt())
        time = label(11f, 0xFF8E8E93.toInt())
        bar = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            max = 1000; progressTintList = android.content.res.ColorStateList.valueOf(0xFF30D158.toInt())
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 12).apply { setMargins(30, 14, 30, 4) }
        }
        toggle = round(R.drawable.ic_play, 150) { AncsClient.current?.mediaCommand(AncsClient.CMD_TOGGLE) }
        val transport = LinearLayout(this).apply {
            gravity = Gravity.CENTER
            addView(round(R.drawable.ic_prev, 110) { AncsClient.current?.mediaCommand(AncsClient.CMD_PREVIOUS) })
            addView(toggle)
            addView(round(R.drawable.ic_next, 110) { AncsClient.current?.mediaCommand(AncsClient.CMD_NEXT) })
        }
        val volume = LinearLayout(this).apply {
            gravity = Gravity.CENTER
            addView(round(R.drawable.ic_vol_down, 84) { AncsClient.current?.mediaCommand(AncsClient.CMD_VOLUME_DOWN) })
            addView(round(R.drawable.ic_vol_up, 84) { AncsClient.current?.mediaCommand(AncsClient.CMD_VOLUME_UP) })
        }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER; setBackgroundColor(Color.BLACK); setPadding(56, 40, 56, 40)
            addView(title); addView(artist); addView(bar); addView(time); addView(transport); addView(volume)
        })
    }

    private fun fmt(ms: Long): String { val s = (ms / 1000).coerceAtLeast(0); return "%d:%02d".format(s / 60, s % 60) }

    private fun refresh() {
        val np = NowPlaying
        title.text = np.title.ifEmpty { if (np.connected) "Nothing playing" else "iPhone not linked" }
        artist.text = np.artist.ifEmpty { if (np.connected) "Start music on your iPhone" else "Open WatchLink on the watch" }
        toggle.setImageResource(if (np.playing) R.drawable.ic_pause else R.drawable.ic_play)
        val pos = np.positionMs + if (np.playing) ((SystemClock.elapsedRealtime() - np.stamp) * np.rate).toLong() else 0L
        val dur = np.durationMs
        bar.progress = if (dur > 0) ((pos.coerceIn(0, dur) * 1000) / dur).toInt() else 0
        time.text = if (dur > 0) "${fmt(pos)} / ${fmt(dur)}" else ""
        handler.postDelayed(::refresh, 500)
    }

    override fun onResume() { super.onResume(); refresh() }
    override fun onPause() { handler.removeCallbacksAndMessages(null); super.onPause() }
}
