package org.versecomparer.app

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import java.io.ByteArrayOutputStream
import java.io.File
import org.versecomparer.core.AppFailure
import org.versecomparer.core.Documents
import org.versecomparer.core.PageSide
import org.versecomparer.core.PdfLayout
import org.versecomparer.core.RgbColor
import org.versecomparer.core.Run
import org.versecomparer.core.TextMeasurer

/** Measures with the serif faces the PDF is drawn in, so the core's line breaks match the drawing. */
class PaintMeasurer(private val face: Typeface = Typeface.SERIF) : TextMeasurer {
    private val paints = HashMap<Int, Paint>()

    fun paint(bold: Boolean, italic: Boolean): Paint = paints.getOrPut((if (bold) 2 else 0) + (if (italic) 1 else 0)) {
        val style = when {
            bold && italic -> Typeface.BOLD_ITALIC
            bold -> Typeface.BOLD
            italic -> Typeface.ITALIC
            else -> Typeface.NORMAL
        }
        Paint(Paint.ANTI_ALIAS_FLAG).apply { typeface = Typeface.create(face, style) }
    }

    override fun width(text: String, bold: Boolean, italic: Boolean, size: Double): Double {
        val paint = paint(bold, italic)
        paint.textSize = size.toFloat()
        return paint.measureText(text).toDouble()
    }
}

/** Background photos, decoded once per export at a resolution that suits the page. */
object PageImages {
    private fun <T> pdfPage(file: File, block: (android.graphics.pdf.PdfRenderer.Page) -> T): T? = runCatching {
        val descriptor = android.os.ParcelFileDescriptor.open(file, android.os.ParcelFileDescriptor.MODE_READ_ONLY)
        descriptor.use {
            android.graphics.pdf.PdfRenderer(it).use { pdf -> pdf.openPage(0).use(block) }
        }
    }.getOrNull()

    /** The image's pixel size, or null if it isn't an image Android can decode. */
    fun size(file: File): Pair<Int, Int>? {
        if (file.extension.equals("pdf", true)) return pdfPage(file) { it.width to it.height }
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.path, options)
        return if (options.outWidth > 0 && options.outHeight > 0) options.outWidth to options.outHeight else null
    }

    /** Decodes at no more than about twice the page's size in points (roughly 150 dpi). */
    fun decode(file: File, pageWidth: Double, pageHeight: Double): Bitmap? {
        val (width, height) = size(file) ?: return null
        if (file.extension.equals("pdf", true)) return pdfPage(file) { page ->
            val scale = minOf(3.0, 4096.0 / maxOf(width, height))
            Bitmap.createBitmap((width * scale).toInt().coerceAtLeast(1), (height * scale).toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888).also {
                page.render(it, null, null, android.graphics.pdf.PdfRenderer.Page.RENDER_MODE_FOR_PRINT)
            }
        }
        var sample = 1
        while (width / (sample * 2) >= pageWidth * 2 && height / (sample * 2) >= pageHeight * 2) sample *= 2
        while (width.toLong() / sample * (height / sample) > 16_000_000L) sample *= 2
        return BitmapFactory.decodeFile(file.path, BitmapFactory.Options().apply { inSampleSize = sample })
    }
}

/**
 * Draws a [PdfLayout] into a PDF. Android's PdfDocument has no link annotations, so verse links are not
 * written (the PDF links setting is hidden on Android); everything else matches the macOS export.
 */
object AndroidPdf {
    fun write(layout: PdfLayout, documents: Documents, measurer: PaintMeasurer, backgrounds: BackgroundStore, isCancelled: () -> Boolean = { false }): ByteArray {
        val document = PdfDocument()
        try {
            val width = layout.pageWidth
            val height = layout.pageHeight
            val painter = PagePainter(layout, documents, measurer, backgrounds)
            layout.pages.forEachIndexed { index, page ->
                if (isCancelled()) return@forEachIndexed
                val pdfPage = document.startPage(PdfDocument.PageInfo.Builder(width.toInt(), height.toInt(), index + 1).create())
                try { painter.draw(index, CanvasSurface(pdfPage.canvas)) } finally { document.finishPage(pdfPage) }
            }
            val output = ByteArrayOutputStream()
            document.writeTo(output)
            return output.toByteArray()
        } finally {
            document.close()
        }
    }
}

/** Packed colors for Compose and Android views. */
val RgbColor.composeColor get() = androidx.compose.ui.graphics.Color(red.toFloat().coerceIn(0f, 1f), green.toFloat().coerceIn(0f, 1f), blue.toFloat().coerceIn(0f, 1f), alpha.toFloat().coerceIn(0f, 1f))
