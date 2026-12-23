package app.watchlink

import android.content.ComponentName
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Shader
import android.graphics.drawable.Icon
import androidx.wear.watchface.complications.data.ComplicationData
import androidx.wear.watchface.complications.data.ComplicationType
import androidx.wear.watchface.complications.data.PhotoImageComplicationData
import androidx.wear.watchface.complications.data.PlainComplicationText
import androidx.wear.watchface.complications.datasource.ComplicationDataSourceService
import androidx.wear.watchface.complications.datasource.ComplicationDataSourceUpdateRequester
import androidx.wear.watchface.complications.datasource.ComplicationRequest
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.zip.CRC32

/** The picture for the photo face. It comes from the iPhone over Bluetooth and stays on this watch. */
object Photo {
    private const val MAX = 400_000
    private fun file(ctx: Context) = File(ctx.filesDir, "photo.jpg")
    fun checksum(bytes: ByteArray) = CRC32().apply { update(bytes) }.value
    /** 0 without a photo. */
    fun checksum(ctx: Context): Long = file(ctx).takeIf { it.exists() }?.let { checksum(it.readBytes()) } ?: 0L

    private val pending = ByteArrayOutputStream()
    private var next = 0

    /** Numbered pieces in order. Piece 0 starts over, and a gap makes the whole photo fail its check at the end. */
    fun piece(index: Int, bytes: ByteArray) {
        if (index == 0) { pending.reset(); next = 0 }
        if (index != next || pending.size() + bytes.size > MAX) { next = -1; return }
        pending.write(bytes); next++
    }

    fun finish(ctx: Context, size: Int, crc: Long): Boolean {
        val bytes = pending.toByteArray(); pending.reset(); next = 0
        if (size == 0) { file(ctx).delete(); update(ctx); return true }
        if (bytes.size != size || checksum(bytes) != crc || BitmapFactory.decodeByteArray(bytes, 0, bytes.size) == null) return false
        val part = File(ctx.filesDir, "photo.part")
        part.writeBytes(bytes)
        if (!part.renameTo(file(ctx))) return false
        LinkLog.log("photo: received ${bytes.size} bytes")
        update(ctx)
        return true
    }

    private fun update(ctx: Context) = ComplicationDataSourceUpdateRequester.create(ctx, ComponentName(ctx, PhotoSource::class.java)).requestUpdateAll()

    fun bitmap(ctx: Context): Bitmap = runCatching { BitmapFactory.decodeFile(file(ctx).path) }.getOrNull() ?: Bitmap.createBitmap(450, 450, Bitmap.Config.ARGB_8888).also {
        Canvas(it).drawPaint(Paint().apply { shader = LinearGradient(0f, 0f, 0f, 450f, 0xFF39464F.toInt(), 0xFF101416.toInt(), Shader.TileMode.CLAMP) })
    }
}

/** Hands the photo to Onyx's photo face. */
class PhotoSource : ComplicationDataSourceService() {
    override fun getPreviewData(type: ComplicationType): ComplicationData? = data(type)
    override fun onComplicationRequest(request: ComplicationRequest, listener: ComplicationRequestListener) = listener.onComplicationData(data(request.complicationType))

    private fun data(type: ComplicationType): ComplicationData? = if (type != ComplicationType.PHOTO_IMAGE) null
        else PhotoImageComplicationData.Builder(Icon.createWithBitmap(Photo.bitmap(this)), PlainComplicationText.Builder("Your photo").build()).build()
}
