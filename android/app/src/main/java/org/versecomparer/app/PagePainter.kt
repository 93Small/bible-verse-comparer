package org.versecomparer.app

import android.graphics.*
import android.util.Base64
import java.io.ByteArrayOutputStream
import java.io.OutputStream
import java.util.Locale
import kotlin.math.*
import org.versecomparer.core.*
import org.versecomparer.core.Run

internal interface PageSurface {
    fun image(bitmap: Bitmap, rect: RectF)
    fun rectangle(rect: RectF, color: RgbColor)
    fun text(value: String, x: Float, y: Float, paint: Paint, color: RgbColor, outline: Outline?)
}

internal class CanvasSurface(private val canvas: Canvas) : PageSurface {
    private val brush = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    override fun image(bitmap: Bitmap, rect: RectF) = canvas.drawBitmap(bitmap, null, rect, brush)
    override fun rectangle(rect: RectF, color: RgbColor) {
        brush.color = color.argb
        canvas.drawRect(rect, brush)
    }
    override fun text(value: String, x: Float, y: Float, paint: Paint, color: RgbColor, outline: Outline?) {
        if (outline != null) {
            paint.style = Paint.Style.STROKE
            paint.strokeJoin = Paint.Join.ROUND
            outline.rings { thickness, tint ->
                paint.strokeWidth = thickness
                paint.color = tint.argb
                canvas.drawText(value, x, y, paint)
            }
        }
        paint.style = Paint.Style.FILL
        paint.color = color.argb
        canvas.drawText(value, x, y, paint)
    }
}

internal class Outline(val color: RgbColor, val thickness: Double, val softness: Double, val resolution: Double) {
    fun rings(stroke: (Float, RgbColor) -> Unit) {
        val count = ceil(softness * resolution).toInt().coerceIn(1, 128)
        var previous = 0.0
        for (i in count downTo 0) {
            if (softness == 0.0 && i != 0) continue
            val t = i.toDouble() / (count + 1)
            val alpha = color.alpha * (1 - t)
            if (alpha > previous) stroke((.5 + 2 * (thickness + t * softness)).toFloat(), color.withAlpha((alpha - previous) / (1 - previous)))
            previous = alpha
        }
    }
}

/** Draw the exact same page geometry to print, PDF, raster or vector output. */
internal class PagePainter(val layout: PdfLayout, val docs: Documents, val measurer: PaintMeasurer, val store: BackgroundStore) {
    private val pictures = mutableMapOf<String, Pair<Bitmap, RectF>>()
    private val width = layout.pageWidth
    private val height = layout.pageHeight
    private fun rect(r: PdfRect) = RectF(r.x.toFloat(), (height - r.y - r.height).toFloat(), (r.x + r.width).toFloat(), (height - r.y).toFloat())

    private fun outline(back: Boolean, color: RgbColor): Outline? = with(docs.options) {
        if (!(if (back) backTextOutline else textShadow)) return null
        val mode = if (back) backColorMode else shadowColorMode
        val tint = if (mode == ShadowColorMode.CONTRASTING) ShadowColorMode.contrasting(color) else if (back) backColor else shadowColor
        Outline(tint.withAlpha(1 - (if (back) backTransparency else shadowTransparency).coerceIn(0.0, 1.0)),
            (if (back) backThickness else shadowSize).coerceIn(0.0, 10.0),
            (if (back) backSoftness else shadowFade).coerceIn(0.0, 32.0),
            (if (back) backResolution else outlineResolution).coerceIn(.5, 8.0))
    }

    fun draw(index: Int, surface: PageSurface) {
        val page = layout.pages[index]
        val back = page.side == PageSide.BACK
        val name = if (back) layout.backBackground else layout.frontBackground
        if (name != null) {
            val (bitmap, bounds) = pictures.getOrPut(name) {
                val file = store.file(name) ?: throw AppFailure("Background missing. Choose the image again.")
                val size = PageImages.size(file) ?: throw AppFailure("Unable to load background.")
                val picture = PageImages.decode(file, width, height) ?: throw AppFailure("Unable to decode background.")
                picture to rect(layout.backgroundFit.rect(size.first.toDouble(), size.second.toDouble(), width, height))
            }
            surface.image(bitmap, bounds)
        }
        for (line in page.lines) {
            for (part in line.parts) docs.background(part.run)?.let { surface.rectangle(rect(line.highlightRect(part)), it) }
            for (part in line.parts) {
                val run = part.run
                val x = part.x.toFloat()
                val baseline = (height - line.baseline - run.baselineOffset(line.pointSize)).toFloat()
                val size = run.fontSize(line.pointSize).toFloat()
                val paint = measurer.paint(run.bold, run.italic).apply { textSize = size }
                val color = docs.color(run)
                if (run.text.isNotBlank()) surface.text(run.text, x, baseline, paint, color, outline(back && !docs.options.sameOutlineBothSides, color))
                if (run.underline || run.doubleUnderline || run.thickUnderline) {
                    val stroke = maxOf(size / 16f, .5f) * if (run.thickUnderline) 2 else 1
                    repeat(if (run.doubleUnderline) 2 else 1) { n ->
                        val top = baseline + size * (.12f + n * .1f)
                        surface.rectangle(RectF(x, top, x + part.width.toFloat(), top + stroke), color)
                    }
                }
            }
        }
    }

    fun image(index: Int, format: ExportKind, output: OutputStream) {
        if (format == ExportKind.SVG) {
            val svg = SvgSurface(output, width, height)
            draw(index, svg)
            svg.finish()
        } else {
            val scale = 300f / 72
            val w = (width * scale).roundToInt()
            val h = (height * scale).roundToInt()
            val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            try {
                draw(index, CanvasSurface(Canvas(bitmap).apply { scale(scale, scale) }))
                if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)) throw AppFailure("Could not write PNG.")
            } finally { bitmap.recycle() }
        }
    }

    fun name(base: String, i: Int, format: ExportKind): String {
        val cards = docs.options.flashcards
        val number = ((if (cards) i / 2 else i) + 1).toString().padStart(2, '0')
        val side = if (!cards) "" else if (i % 2 == 0) " front" else " back"
        return "$base $number$side.${format.extension}"
    }
}

/** Convert Android's shaped glyph contours to paths. No installed fonts or external files are needed. */
private class SvgSurface(output: OutputStream, width: Double, height: Double) : PageSurface {
    private val writer = output.bufferedWriter()
    private var nextId = 0
    init {
        writer.write("""<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="${width}pt" height="${height}pt" viewBox="0 0 $width $height">""")
    }
    private fun RectF.geometry() = """x="$left" y="$top" width="${width()}" height="${height()}""""
    override fun image(bitmap: Bitmap, rect: RectF) {
        val bytes = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 100, bytes)
        writer.write("""<image ${rect.geometry()} preserveAspectRatio="none" xlink:href="data:image/png;base64,${Base64.encodeToString(bytes.toByteArray(), Base64.NO_WRAP)}"/>""")
    }
    override fun rectangle(rect: RectF, color: RgbColor) {
        writer.write("""<rect ${rect.geometry()} fill="${color.hex}" fill-opacity="${color.alpha}"/>""")
    }
    override fun text(value: String, x: Float, y: Float, paint: Paint, color: RgbColor, outline: Outline?) {
        val path = Path()
        paint.getTextPath(value, 0, value.length, x, y, path)
        val points = path.approximate(.025f)
        val id = "g${nextId++}"
        writer.write("""<defs><path id="$id" d="""")
        for (i in points.indices step 3) {
            val move = i == 0 || points[i] == points[i - 3]
            writer.write(if (move) "M" else "L")
            writer.write("${points[i+1]} ${points[i+2]}")
        }
        writer.write("\"/></defs>")
        outline?.rings { size, tint ->
            writer.write("""<use xlink:href="#$id" fill="none" stroke="${tint.hex}" stroke-opacity="${tint.alpha}" stroke-width="$size" stroke-linejoin="round"/>""")
        }
        writer.write("""<use xlink:href="#$id" fill="${color.hex}"/>""")
    }
    fun finish() { writer.write("</svg>"); writer.flush() }
}
