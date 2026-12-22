package app.watchlink

import android.Manifest
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.provider.CallLog
import android.telephony.TelephonyManager

/** Works out what kind of call it was from the phone states Android reports. No Android classes, so it can be tested. */
class CallTracker {
    enum class Kind { INCOMING, OUTGOING, MISSED }
    data class Call(val kind: Kind, val number: String, val start: Long, val seconds: Long)

    private var start = 0L; private var answered = 0L; private var rang = false; private var number = ""

    /** Android reports each state twice, once without the number, so repeats are expected. Returns the call once it is over. */
    fun onState(state: String?, withNumber: String?, now: Long): Call? {
        if (!withNumber.isNullOrEmpty() && number.isEmpty()) number = withNumber
        when (state) {
            "RINGING" -> { if (start == 0L) { start = now; rang = true } }
            "OFFHOOK" -> { if (start == 0L) start = now; if (answered == 0L) answered = now }
            "IDLE" -> {
                val call = if (start == 0L) null else Call(
                    when { !rang -> Kind.OUTGOING; answered != 0L -> Kind.INCOMING; else -> Kind.MISSED },
                    number, start, if (answered == 0L) 0 else (now - answered) / 1000)
                start = 0; answered = 0; rang = false; number = ""
                return call
            }
        }
        return null
    }
}

/**
 * Saves the iPhone's calls in the watch's own call history. The watch doesn't do that for calls over the hands-free link.
 * A declined call counts as missed, because Android's states don't tell the two apart.
 */
class CallHistory : BroadcastReceiver() {
    companion object { @Volatile var callerName = "" }   // from the iPhone's notification, for a nicer entry

    private val tracker = CallTracker()
    private var fromIphone = false

    override fun onReceive(ctx: Context, i: Intent) {
        if (i.action != TelephonyManager.ACTION_PHONE_STATE_CHANGED) return
        val state = i.getStringExtra(TelephonyManager.EXTRA_STATE)
        if (state != TelephonyManager.EXTRA_STATE_IDLE && CallControl.audioLink(ctx)) fromIphone = true
        @Suppress("DEPRECATION")
        val call = tracker.onState(state, i.getStringExtra(TelephonyManager.EXTRA_INCOMING_NUMBER), System.currentTimeMillis()) ?: return
        val save = fromIphone
        val name = if (call.kind == CallTracker.Kind.OUTGOING) "" else callerName
        fromIphone = false; callerName = ""
        if (!save || ctx.checkSelfPermission(Manifest.permission.WRITE_CALL_LOG) != PackageManager.PERMISSION_GRANTED) return
        runCatching {
            ctx.contentResolver.insert(CallLog.Calls.CONTENT_URI, ContentValues().apply {
                put(CallLog.Calls.NUMBER, call.number)
                put(CallLog.Calls.NUMBER_PRESENTATION, if (call.number.isEmpty()) CallLog.Calls.PRESENTATION_UNKNOWN else CallLog.Calls.PRESENTATION_ALLOWED)
                if (name.isNotEmpty()) put(CallLog.Calls.CACHED_NAME, name)
                put(CallLog.Calls.DATE, call.start)
                put(CallLog.Calls.DURATION, call.seconds)
                put(CallLog.Calls.NEW, if (call.kind == CallTracker.Kind.MISSED) 1 else 0)
                put(CallLog.Calls.TYPE, when (call.kind) {
                    CallTracker.Kind.INCOMING -> CallLog.Calls.INCOMING_TYPE
                    CallTracker.Kind.OUTGOING -> CallLog.Calls.OUTGOING_TYPE
                    CallTracker.Kind.MISSED -> CallLog.Calls.MISSED_TYPE
                })
            })
        }.onSuccess { LinkLog.log("call history: saved ${call.kind}, ${call.seconds}s, number known=${call.number.isNotEmpty()}") }
            .onFailure { LinkLog.log("call history: could not save: ${it.javaClass.simpleName}") }
    }
}
