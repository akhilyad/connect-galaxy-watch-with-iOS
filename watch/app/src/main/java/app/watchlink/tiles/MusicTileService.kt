package app.watchlink.tiles

import android.content.Context
import androidx.wear.protolayout.ActionBuilders
import androidx.wear.protolayout.ColorBuilders.argb
import androidx.wear.protolayout.DeviceParametersBuilders
import androidx.wear.protolayout.LayoutElementBuilders
import androidx.wear.protolayout.ModifiersBuilders
import androidx.wear.protolayout.ResourceBuilders
import androidx.wear.protolayout.TimelineBuilders
import androidx.wear.protolayout.material.Button
import androidx.wear.protolayout.material.ButtonColors
import androidx.wear.protolayout.material.Colors
import androidx.wear.protolayout.material.Text
import androidx.wear.protolayout.material.Typography
import androidx.wear.protolayout.material.layouts.MultiButtonLayout
import androidx.wear.protolayout.material.layouts.PrimaryLayout
import androidx.wear.tiles.RequestBuilders
import androidx.wear.tiles.TileBuilders
import androidx.wear.tiles.TileService
import app.watchlink.AncsClient
import app.watchlink.NowPlaying
import app.watchlink.R
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture

/** Music controls for whatever is playing on the iPhone: previous, play/pause, next, plus volume. */
class MusicTileService : TileService() {
    companion object {
        private const val VERSION = "1"
        fun refresh(ctx: Context) { getUpdater(ctx).requestUpdate(MusicTileService::class.java) }
    }

    override fun onTileRequest(request: RequestBuilders.TileRequest): ListenableFuture<TileBuilders.Tile> {
        // A tap on a button reloads the tile with that button's id; run the command, then redraw.
        when (request.currentState.lastClickableId) {
            "prev" -> AncsClient.current?.mediaCommand(AncsClient.CMD_PREVIOUS)
            "toggle" -> AncsClient.current?.mediaCommand(AncsClient.CMD_TOGGLE)
            "next" -> AncsClient.current?.mediaCommand(AncsClient.CMD_NEXT)
            "vup" -> AncsClient.current?.mediaCommand(AncsClient.CMD_VOLUME_UP)
            "vdown" -> AncsClient.current?.mediaCommand(AncsClient.CMD_VOLUME_DOWN)
        }
        val tile = TileBuilders.Tile.Builder()
            .setResourcesVersion(VERSION)
            .setFreshnessIntervalMillis(30_000)
            .setTileTimeline(TimelineBuilders.Timeline.fromLayoutElement(layout(request.deviceConfiguration)))
            .build()
        return Futures.immediateFuture(tile)
    }

    override fun onTileResourcesRequest(request: RequestBuilders.ResourcesRequest): ListenableFuture<ResourceBuilders.Resources> {
        fun image(id: Int) = ResourceBuilders.ImageResource.Builder()
            .setAndroidResourceByResId(ResourceBuilders.AndroidImageResourceByResId.Builder().setResourceId(id).build()).build()
        return Futures.immediateFuture(ResourceBuilders.Resources.Builder().setVersion(VERSION)
            .addIdToImageMapping("play", image(R.drawable.ic_play)).addIdToImageMapping("pause", image(R.drawable.ic_pause))
            .addIdToImageMapping("next", image(R.drawable.ic_next)).addIdToImageMapping("prev", image(R.drawable.ic_prev))
            .addIdToImageMapping("vup", image(R.drawable.ic_vol_up)).addIdToImageMapping("vdown", image(R.drawable.ic_vol_down))
            .build())
    }

    private fun layout(device: DeviceParametersBuilders.DeviceParameters): LayoutElementBuilders.LayoutElement {
        val colors = Colors(0xFF0A84FF.toInt(), 0xFFFFFFFF.toInt(), 0xFF1C1C1E.toInt(), 0xFFFFFFFF.toInt())
        fun button(id: String, icon: String) = Button.Builder(this, ModifiersBuilders.Clickable.Builder().setId(id)
            .setOnClick(ActionBuilders.LoadAction.Builder().build()).build())
            .setIconContent(icon).setButtonColors(ButtonColors.secondaryButtonColors(colors)).build()
        val title = NowPlaying.title.ifEmpty { if (NowPlaying.connected) "Nothing playing" else "iPhone not linked" }
        val subtitle = NowPlaying.artist.ifEmpty { if (NowPlaying.connected) "Start music on your iPhone" else "Open WatchLink on the watch" }
        return PrimaryLayout.Builder(device)
            .setPrimaryLabelTextContent(Text.Builder(this, "NOW PLAYING").setTypography(Typography.TYPOGRAPHY_CAPTION2).setColor(argb(0xFF8E8E93.toInt())).build())
            .setContent(MultiButtonLayout.Builder()
                .addButtonContent(button("prev", "prev"))
                .addButtonContent(button("toggle", if (NowPlaying.playing) "pause" else "play"))
                .addButtonContent(button("next", "next"))
                .build())
            .setSecondaryLabelTextContent(Text.Builder(this, "$title · $subtitle").setTypography(Typography.TYPOGRAPHY_CAPTION1)
                .setMaxLines(2).setOverflow(LayoutElementBuilders.TEXT_OVERFLOW_ELLIPSIZE_END).setColor(argb(0xFFFFFFFF.toInt())).build())
            .build()
    }
}
