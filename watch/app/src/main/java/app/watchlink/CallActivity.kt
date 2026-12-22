package app.watchlink

import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.media.Ringtone
import android.media.RingtoneManager
import android.os.Bundle
import android.os.VibrationEffect
import android.os.Vibrator
import android.view.Gravity
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity

/**
 * Full-screen incoming call: who is calling, with big Answer and Decline buttons.
 * The iPhone offers a call two actions through ANCS (positive / negative), which is what the buttons run.
 * Answering picks the call up on the iPhone; whether the audio comes through the watch depends on Bluetooth call routing.
 */
class CallActivity : AppCompatActivity() {
    companion object {
        @Volatile var current: CallActivity? = null
        @Volatile var uid: Long = -1
    }

    private var ringtone: Ringtone? = null
    private val handler = android.os.Handler(android.os.Looper.getMainLooper())

    /** The call can end while this screen is still opening, so keep checking instead of relying on being told once. */
    private val closeWhenOver = object : Runnable {
        override fun run() {
            if (AncsClient.current?.isActive(uid) != true) { LinkLog.log("call: over, closing the call screen"); finish() }
            else handler.postDelayed(this, 500)
        }
    }

    /** A second call arriving while this screen is open. */
    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        if (intent.getLongExtra("uid", -1) != uid) { setIntent(intent); recreate() }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setShowWhenLocked(true); setTurnScreenOn(true)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        current = this
        uid = intent.getLongExtra("uid", -1)
        if (AncsClient.current?.isActive(uid) != true) { LinkLog.log("call: already over, not showing it"); finish(); return }
        handler.postDelayed(closeWhenOver, 500)
        val canAnswer = intent.getBooleanExtra("pos", false) || CallControl.hasCall(this)
        val canDecline = intent.getBooleanExtra("neg", false) || CallControl.hasCall(this)

        fun label(text: String, size: Float, color: Int = Color.WHITE, bold: Boolean = false) = TextView(this).apply {
            this.text = text; textSize = size; setTextColor(color); gravity = Gravity.CENTER; maxLines = 2
            if (bold) setTypeface(typeface, android.graphics.Typeface.BOLD)
        }
        fun answer() {
            val onWatch = CallControl.answerOnWatch(this)
            LinkLog.log("call: answer on watch=$onWatch")
            if (!onWatch) AncsClient.current?.perform(uid, 0)
            else startActivity(android.content.Intent(this, InCallActivity::class.java).putExtra("who", intent.getStringExtra("caller")))
        }
        fun decline() {
            val ended = CallControl.end(this)
            LinkLog.log("call: decline via watch=$ended")
            if (!ended) AncsClient.current?.perform(uid, 1)
        }
        fun round(symbol: String, caption: String, color: Int, enabled: Boolean, action: Int): LinearLayout {
            val b = Button(this).apply {
                text = symbol; textSize = 26f; setTextColor(Color.WHITE); isEnabled = enabled
                background = GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(if (enabled) color else 0xFF3A3A3C.toInt()) }
                layoutParams = LinearLayout.LayoutParams(150, 150)
                setOnClickListener { if (action == 0) answer() else decline(); finish() }
            }
            return LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER
                layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                addView(b); addView(label(caption, 13f, 0xFF8E8E93.toInt()))
            }
        }
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            addView(round("✕", intent.getStringExtra("negLabel") ?: "Decline", 0xFFFF453A.toInt(), canDecline, 1))
            addView(round("✆", intent.getStringExtra("posLabel") ?: "Answer", 0xFF30D158.toInt(), canAnswer, 0))
        }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER; setBackgroundColor(Color.BLACK); setPadding(40, 60, 40, 60)
            addView(label("Incoming call", 13f, 0xFF8E8E93.toInt()))
            addView(label(intent.getStringExtra("caller") ?: "Unknown", 22f, Color.WHITE, true))
            addView(label(intent.getStringExtra("detail") ?: "", 12f, 0xFF8E8E93.toInt()))
            addView(row, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = 36 })
            if (canAnswer) addView(label("Answer on iPhone", 12f, 0xFF0A84FF.toInt()).apply {
                setPadding(0, 18, 0, 0)
                setOnClickListener { LinkLog.log("call: answer on iPhone"); AncsClient.current?.perform(uid, 0); finish() }
            })
        })
        getSystemService(Vibrator::class.java)?.vibrate(VibrationEffect.createWaveform(longArrayOf(0, 600, 500), 0))
        ringtone = RingtoneManager.getRingtone(this, RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE))?.also { it.play() }
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        runCatching { ringtone?.stop() }
        getSystemService(Vibrator::class.java)?.cancel()
        if (current === this) current = null
        super.onDestroy()
    }
}
