package app.watchlink

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.telecom.TelecomManager

/**
 * Answers and ends calls through the watch's own phone system, which sees the iPhone's call over the Bluetooth hands-free link.
 * An answer sent that way is a hands-free answer, so iOS moves the call audio to the watch. The iPhone notification action
 * (ANCS) answers the call on the iPhone instead, which keeps the audio there; it stays as the fallback.
 */
object CallControl {
    private fun allowed(ctx: Context) = ctx.checkSelfPermission(Manifest.permission.ANSWER_PHONE_CALLS) == PackageManager.PERMISSION_GRANTED &&
        ctx.checkSelfPermission(Manifest.permission.READ_PHONE_STATE) == PackageManager.PERMISSION_GRANTED

    /**
     * True when the hands-free link for call audio is up. Only the iPhone can open it, by tapping the watch in its Bluetooth
     * settings; without it a call still rings here, but answering leaves the audio on the iPhone.
     */
    fun audioLink(ctx: Context): Boolean = runCatching {
        ctx.getSystemService(android.bluetooth.BluetoothManager::class.java).adapter
            .getProfileConnectionState(16 /* HEADSET_CLIENT, not a public constant */) == android.bluetooth.BluetoothProfile.STATE_CONNECTED
    }.getOrDefault(false)

    /** True when the watch's phone system currently has a call from the iPhone (ringing or active). */
    fun hasCall(ctx: Context): Boolean = allowed(ctx) && runCatching { ctx.getSystemService(TelecomManager::class.java).isInCall }.getOrDefault(false)

    /** Answers the ringing call on the watch. Returns false when the watch has no such call, so the caller can fall back. */
    fun answerOnWatch(ctx: Context): Boolean {
        if (!hasCall(ctx)) return false
        return runCatching { ctx.getSystemService(TelecomManager::class.java).acceptRingingCall(); true }.getOrDefault(false)
    }

    @Suppress("DEPRECATION")
    fun end(ctx: Context): Boolean {
        if (!hasCall(ctx)) return false
        return runCatching { ctx.getSystemService(TelecomManager::class.java).endCall() }.getOrDefault(false)
    }

    /** Places a call from the watch. Over the hands-free link the iPhone dials it and the call audio is on the watch. */
    fun dial(ctx: Context, number: String): Boolean {
        if (ctx.checkSelfPermission(Manifest.permission.CALL_PHONE) != PackageManager.PERMISSION_GRANTED) return false
        return runCatching {
            ctx.getSystemService(TelecomManager::class.java).placeCall(android.net.Uri.fromParts("tel", number, null), null); true
        }.getOrDefault(false)
    }
}
