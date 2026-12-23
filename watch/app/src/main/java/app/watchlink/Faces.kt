package app.watchlink

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.ParcelFileDescriptor
import androidx.wear.watchfacepush.WatchFacePushManager
import androidx.wear.watchfacepush.WatchFacePushManagerFactory
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull
import java.io.File

/**
 * Onyx's own watch faces, built from watch/faces and carried inside this app. Wear OS 6 gives an app one place among the
 * watch's faces. A new choice replaces the one in it, so once an Onyx face is showing, changing it needs no tap here.
 */
object Faces {
    // The order is part of the protocol: a choice travels as face * colours + colour.
    val NAMES = listOf("clear", "stack", "classic", "photo")
    val COLOURS = listOf("mint", "sky", "coral", "gold", "lilac")
    const val PERMISSION = "com.google.wear.permission.SET_PUSHED_WATCH_FACE_AS_ACTIVE"

    enum class State(val word: String) { NONE("none"), SHOWING("showing"), INSTALLED("installed"), ASKING("asking") }

    fun file(choice: Int): String? = if (choice in 0 until NAMES.size * COLOURS.size) "${NAMES[choice / COLOURS.size]}-${COLOURS[choice % COLOURS.size]}" else null

    private fun prefs(ctx: Context) = ctx.getSharedPreferences("faces", Context.MODE_PRIVATE)
    private var manager: WatchFacePushManager? = null

    @Synchronized private fun manager(ctx: Context): WatchFacePushManager? {
        if (Build.VERSION.SDK_INT < 36) return null
        manager?.let { return it }
        return runCatching { WatchFacePushManagerFactory.createWatchFacePushManager(ctx.applicationContext) }
            .onFailure { LinkLog.log("faces: not available: ${it.javaClass.simpleName}") }.getOrNull().also { manager = it }
    }

    fun supported(ctx: Context) = manager(ctx) != null

    private suspend fun installed(m: WatchFacePushManager) = m.listWatchFaces().installedWatchFaceDetails.firstOrNull()
    private suspend fun showing(m: WatchFacePushManager) = installed(m)?.let { runCatching { m.isWatchFaceActive(it.packageName) }.getOrDefault(false) } ?: false

    /** The face in Onyx's place, and whether the watch shows it. */
    fun state(ctx: Context): Pair<Int?, State> {
        val m = manager(ctx) ?: return null to State.NONE
        return runBlocking { withTimeoutOrNull(3_000) { runCatching {
            if (installed(m) == null) null to State.NONE
            else prefs(ctx).getInt("choice", -1).takeIf { it >= 0 } to
                if (showing(m)) State.SHOWING else if (canAsk(ctx)) State.ASKING else State.INSTALLED
        }.getOrNull() } } ?: (null to State.NONE)
    }

    /** Android lets an app put its face on show once. After that, or after a no, only the wearer can. */
    fun canAsk(ctx: Context) = !prefs(ctx).getBoolean("used", false) && !prefs(ctx).getBoolean("denied", false)
    private fun permitted(ctx: Context) = ctx.checkSelfPermission(PERMISSION) == PackageManager.PERMISSION_GRANTED
    fun denied(ctx: Context) = prefs(ctx).edit().putBoolean("denied", true).apply()

    fun choose(ctx: Context, choice: Int): Controls.Result {
        val name = file(choice) ?: return Controls.Result(Controls.Outcome.UNKNOWN, null)
        val m = manager(ctx) ?: return Controls.Result(Controls.Outcome.NOT_ALLOWED, null)
        return try {
            runBlocking { withTimeout(30_000) {
                val token = ctx.assets.open("faces/$name.txt").use { it.readBytes().decodeToString().trim() }
                val apk = File(ctx.cacheDir, "face.apk")
                ctx.assets.open("faces/$name.apk").use { from -> apk.outputStream().use { from.copyTo(it) } }
                // Asked before the change: just after one the watch may give a wrong answer.
                val was = showing(m)
                val slot = installed(m)
                ParcelFileDescriptor.open(apk, ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
                    if (slot == null) m.addWatchFace(fd, token) else m.updateWatchFace(slot.slotId, fd, token)
                }
                prefs(ctx).edit().putInt("choice", choice).apply()
                LinkLog.log("faces: $name is in place, was showing: $was")
                val outcome = when {
                    was -> Controls.Outcome.DONE
                    !canAsk(ctx) -> Controls.Outcome.CHOOSE_ON_WATCH
                    permitted(ctx) -> if (show(ctx)) Controls.Outcome.DONE else Controls.Outcome.CHOOSE_ON_WATCH
                    else -> { ask(ctx); Controls.Outcome.ASKED }
                }
                Controls.Result(outcome, choice)
            } }
        } catch (e: Exception) {
            LinkLog.log("faces: $name failed: ${e.javaClass.simpleName} ${e.message}")
            Controls.Result(Controls.Outcome.DIFFERENT, state(ctx).first)
        }
    }

    /** Puts the face on show, with the permission given. */
    suspend fun show(ctx: Context): Boolean {
        val m = manager(ctx) ?: return false
        val slot = installed(m) ?: return false
        return runCatching { m.setWatchFaceAsActive(slot.slotId) }
            .onSuccess { prefs(ctx).edit().putBoolean("used", true).apply() }
            .onFailure { LinkLog.log("faces: could not be shown: ${it.javaClass.simpleName} ${it.message}"); prefs(ctx).edit().putBoolean("used", true).apply() }
            .isSuccess
    }

    /** Only a screen may ask for the permission, and only the wearer may open one. */
    private fun ask(ctx: Context) {
        val nm = ctx.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel("face", "Watch face from the iPhone", NotificationManager.IMPORTANCE_HIGH))
        nm.notify("face", 1, Notification.Builder(ctx, "face").setSmallIcon(R.drawable.ic_launcher)
            .setContentTitle("New watch face").setContentText("Tap to show it, then tap Allow").setAutoCancel(true)
            .setContentIntent(PendingIntent.getActivity(ctx, 78, Intent(ctx, FaceActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)).build())
    }
}
