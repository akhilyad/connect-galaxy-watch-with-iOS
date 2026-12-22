package app.watchlink

import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.Gravity
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity

/**
 * The call screen for a call that lives on the watch: who it is, how long it has lasted, and a big End button.
 * It opens when the watch dials (missed-call "Dial") or answers a call itself, and closes when the call ends.
 */
class InCallActivity : AppCompatActivity() {
    private val handler = Handler(Looper.getMainLooper())
    private lateinit var state: TextView
    private val opened = SystemClock.elapsedRealtime()
    private var connectedAt = 0L
    private var missing = 0

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setShowWhenLocked(true); setTurnScreenOn(true)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val who = intent.getStringExtra("who").orEmpty().ifEmpty { "Call" }

        fun label(text: String, size: Float, color: Int = Color.WHITE, bold: Boolean = false) = TextView(this).apply {
            this.text = text; textSize = size; setTextColor(color); gravity = Gravity.CENTER; maxLines = 2
            if (bold) setTypeface(typeface, android.graphics.Typeface.BOLD)
        }
        state = label("Calling…", 14f, 0xFF8E8E93.toInt())
        val end = Button(this).apply {
            text = "End"; textSize = 18f; setTextColor(Color.WHITE); isAllCaps = false
            background = GradientDrawable().apply { cornerRadius = 90f; setColor(0xFFFF453A.toInt()) }
            setOnClickListener { LinkLog.log("call: end from the watch screen"); CallControl.end(this@InCallActivity); finish() }
        }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER; setBackgroundColor(Color.BLACK); setPadding(40, 50, 40, 50)
            addView(label(who, 22f, Color.WHITE, true))
            addView(state)
            addView(end, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 130).apply { topMargin = 40 })
        })

        if (intent.getBooleanExtra("dial", false)) {
            val number = Contacts.numberFor(this, who)
            LinkLog.log("call back: number known=${number != null}")
            if (number == null || !CallControl.dial(this, number)) {
                // The watch cannot place it, so let the iPhone do it, as before.
                LinkLog.log("could not place it from the watch, using the iPhone")
                AncsClient.current?.perform(intent.getLongExtra("uid", 0), 0)
                finish(); return
            }
            LinkLog.log("call placed from the watch")
        }
        handler.post(tick)
    }

    private val tick = object : Runnable {
        override fun run() {
            val inCall = CallControl.hasCall(this@InCallActivity)
            val now = SystemClock.elapsedRealtime()
            if (inCall) {
                missing = 0
                if (connectedAt == 0L) connectedAt = now
                val s = (now - connectedAt) / 1000
                state.text = "On call  %d:%02d".format(s / 60, s % 60)
            } else if (connectedAt != 0L && ++missing >= 2) { finish(); return }
            else if (connectedAt == 0L && now - opened > 25_000) { LinkLog.log("call: never connected, closing the call screen"); finish(); return }
            handler.postDelayed(this, 1000)
        }
    }

    override fun onDestroy() { handler.removeCallbacksAndMessages(null); super.onDestroy() }
}
