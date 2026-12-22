package app.watchlink

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Brings the link and health collection back after a restart of the watch or an app update. */
class RestartReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED && intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        LinkLog.init(context)
        LinkService.start(context)
        Health.register(context)
    }
}
