package app.watchlink.tiles

import android.content.Context
import androidx.wear.protolayout.ActionBuilders
import androidx.wear.protolayout.ColorBuilders.argb
import androidx.wear.protolayout.DimensionBuilders.dp
import androidx.wear.protolayout.DimensionBuilders.expand
import androidx.wear.protolayout.LayoutElementBuilders
import androidx.wear.protolayout.LayoutElementBuilders.Column
import androidx.wear.protolayout.LayoutElementBuilders.LayoutElement
import androidx.wear.protolayout.LayoutElementBuilders.Spacer
import androidx.wear.protolayout.ModifiersBuilders
import androidx.wear.protolayout.ResourceBuilders
import androidx.wear.protolayout.TimelineBuilders
import androidx.wear.protolayout.material.Text
import androidx.wear.protolayout.material.Typography
import androidx.wear.tiles.EventBuilders
import androidx.wear.tiles.RequestBuilders
import androidx.wear.tiles.TileBuilders
import androidx.wear.tiles.TileService
import app.watchlink.Health
import app.watchlink.NowPlaying
import app.watchlink.Status
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture

/** What the Onyx tile shows, chosen on the iPhone. A choice travels as one number, a bit for each line. */
object Glance {
    enum class Line(val label: String, val color: Int) {
        STEPS("steps today", 0xFF7FE3B5.toInt()), HEART("heart rate", 0xFFFF9385.toInt()), BATTERY("watch battery", 0xFFF5C75F.toInt()),
        MUSIC("on the iPhone", 0xFFC7ADFF.toInt()), LINK("iPhone", 0xFF86C5FF.toInt())
    }
    const val ALL = 31
    /** Three lines fit the round screen in a size that is easy to read. */
    const val MOST = 3
    const val FIRST = 7

    fun lines(choice: Int) = Line.entries.filter { choice and (1 shl it.ordinal) != 0 }.take(MOST)

    private fun prefs(ctx: Context) = ctx.getSharedPreferences("settings", Context.MODE_PRIVATE)
    fun load(ctx: Context) = prefs(ctx).getInt("glance", FIRST)
    fun save(ctx: Context, choice: Int) { prefs(ctx).edit().putInt("glance", choice).commit(); refresh(ctx) }
    fun refresh(ctx: Context) = TileService.getUpdater(ctx).requestUpdate(GlanceTileService::class.java)

    fun isAdded(ctx: Context) = prefs(ctx).getBoolean("glance added", false)
    fun setAdded(ctx: Context, on: Boolean) = prefs(ctx).edit().putBoolean("glance added", on).apply()

    fun value(ctx: Context, line: Line): String = when (line) {
        Line.STEPS -> Health.store(ctx).stepsToday()?.let { "%,d".format(it) } ?: "–"
        Line.HEART -> Health.store(ctx).lastHeart()?.toString() ?: "–"
        Line.BATTERY -> "${Status.battery(ctx)}%"
        Line.MUSIC -> NowPlaying.title.ifEmpty { "No music" }
        Line.LINK -> if (NowPlaying.notifications) "Linked" else "Not linked"
    }
}

class GlanceTileService : TileService() {
    override fun onTileAddEvent(e: EventBuilders.TileAddEvent) = Glance.setAdded(this, true)
    override fun onTileRemoveEvent(e: EventBuilders.TileRemoveEvent) = Glance.setAdded(this, false)

    override fun onTileRequest(request: RequestBuilders.TileRequest): ListenableFuture<TileBuilders.Tile> = Futures.immediateFuture(TileBuilders.Tile.Builder()
        .setResourcesVersion("1").setFreshnessIntervalMillis(5 * 60_000)
        .setTileTimeline(TimelineBuilders.Timeline.fromLayoutElement(layout())).build())

    override fun onTileResourcesRequest(request: RequestBuilders.ResourcesRequest): ListenableFuture<ResourceBuilders.Resources> =
        Futures.immediateFuture(ResourceBuilders.Resources.Builder().setVersion("1").build())

    private fun layout(): LayoutElement {
        val column = Column.Builder().setHorizontalAlignment(LayoutElementBuilders.HORIZONTAL_ALIGN_CENTER)
        Glance.lines(Glance.load(this)).ifEmpty { Glance.lines(Glance.FIRST) }.forEachIndexed { i, line ->
            if (i > 0) column.addContent(Spacer.Builder().setHeight(dp(6f)).build())
            val words = line == Glance.Line.MUSIC || line == Glance.Line.LINK
            column.addContent(Text.Builder(this, Glance.value(this, line)).setTypography(if (words) Typography.TYPOGRAPHY_TITLE3 else Typography.TYPOGRAPHY_TITLE1)
                .setMaxLines(1).setOverflow(LayoutElementBuilders.TEXT_OVERFLOW_ELLIPSIZE_END).setColor(argb(0xFFFFFFFF.toInt())).build())
            column.addContent(Text.Builder(this, line.label).setTypography(Typography.TYPOGRAPHY_CAPTION1).setColor(argb(line.color)).build())
        }
        // A tap asks for fresh numbers.
        val tap = ModifiersBuilders.Clickable.Builder().setId("refresh").setOnClick(ActionBuilders.LoadAction.Builder().build()).build()
        return LayoutElementBuilders.Box.Builder().setWidth(expand()).setHeight(expand())
            .setModifiers(ModifiersBuilders.Modifiers.Builder().setClickable(tap)
                .setPadding(ModifiersBuilders.Padding.Builder().setStart(dp(24f)).setEnd(dp(24f)).build()).build())
            .addContent(column.build()).build()
    }
}
