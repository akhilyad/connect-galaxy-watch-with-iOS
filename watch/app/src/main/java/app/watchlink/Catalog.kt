package app.watchlink

import android.app.NotificationManager
import android.app.PendingIntent
import android.app.WallpaperManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ResolveInfo

/** What is installed on the watch: apps, tiles and watch faces. The iPhone app shows these lists. */
object Catalog {
    private const val FACE = "com.google.android.wearable.watchface.category.WATCH_FACE"
    private const val TILE = "androidx.wear.tiles.action.BIND_TILE_PROVIDER"

    data class Item(val kind: String, val id: String, val name: String)

    /** One line per item: "kind<TAB>id<TAB>name", sorted by name. */
    fun lines(items: List<Item>): String = items.map { it.copy(name = it.name.replace(Regex("\\s+"), " ").trim()) }
        .filter { it.name.isNotEmpty() && it.id.isNotEmpty() }.distinct()
        .sortedWith(compareBy({ it.kind }, { it.name.lowercase() }))
        .joinToString("") { "${it.kind}\t${it.id}\t${it.name}\n" }

    fun text(ctx: Context): String {
        val pm = ctx.packageManager
        fun items(kind: String, found: List<ResolveInfo>) = found.mapNotNull { r ->
            val c = r.activityInfo ?: r.serviceInfo ?: return@mapNotNull null
            Item(kind, ComponentName(c.packageName, c.name).flattenToShortString(), r.loadLabel(pm).toString())
        }
        val current = runCatching { WallpaperManager.getInstance(ctx).wallpaperInfo }.getOrNull()
        return lines(
            items("app", pm.queryIntentActivities(launcher(), PackageManager.ResolveInfoFlags.of(0))) +
            items("tile", pm.queryIntentServices(Intent(TILE), PackageManager.ResolveInfoFlags.of(0))) +
            items("face", pm.queryIntentServices(Intent("android.service.wallpaper.WallpaperService").addCategory(FACE), PackageManager.ResolveInfoFlags.of(0))) +
            listOfNotNull(current?.let { Item("current", it.component.flattenToShortString(), it.loadLabel(pm).toString()) }))
    }

    private fun launcher() = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)

    enum class Opened(val code: Int) { OPENED(0), ASKED(4), MISSING(2) }

    /**
     * Opens an app from the launcher list. Android keeps apps in the background from opening others,
     * so unless this app may draw over them, the watch shows a notification to tap instead.
     */
    fun open(ctx: Context, id: String): Opened {
        val c = ComponentName.unflattenFromString(id) ?: return Opened.MISSING
        val pm = ctx.packageManager
        val app = pm.queryIntentActivities(launcher(), PackageManager.ResolveInfoFlags.of(0)).firstOrNull { it.activityInfo.packageName == c.packageName && it.activityInfo.name == c.className } ?: return Opened.MISSING
        val intent = launcher().setComponent(c).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
        if (android.provider.Settings.canDrawOverlays(ctx)) return runCatching { ctx.startActivity(intent) }.fold({ Opened.OPENED }, { Opened.MISSING })
        val nm = ctx.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(android.app.NotificationChannel("open", "Apps opened from the iPhone", NotificationManager.IMPORTANCE_HIGH))
        nm.notify("open", 1, android.app.Notification.Builder(ctx, "open").setSmallIcon(R.drawable.ic_launcher)
            .setContentTitle("Open ${app.loadLabel(pm)}").setContentText("Tap to open").setAutoCancel(true).setTimeoutAfter(60_000)
            .setContentIntent(PendingIntent.getActivity(ctx, 77, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)).build())
        return Opened.ASKED
    }
}
