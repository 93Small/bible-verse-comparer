package org.versecomparer.app

import androidx.compose.ui.text.AnnotatedString
import java.io.File
import java.util.Locale
import org.versecomparer.core.AppFailure
import org.versecomparer.core.Comparison
import org.versecomparer.core.Documents
import org.versecomparer.core.Options
import org.versecomparer.core.concordancePdfLayout
import org.versecomparer.core.pdfLayout

import org.versecomparer.core.Run
import org.versecomparer.core.PdfLayout

class PreviewRow(val runs: List<Run>, val size: Double, val letter: String? = null, val card: String? = null) {
    val text by lazy { runs.joinToString("") { it.text } }
}
sealed interface Preview {
    val docs: Documents
    val rows: List<PreviewRow>
    val destinations: Map<Int, Int>
    class Rows(override val docs: Documents, override val rows: List<PreviewRow>, override val destinations: Map<Int, Int>) : Preview
    class Pdf(val file: File, override val docs: Documents, override val rows: List<PreviewRow>,
              override val destinations: Map<Int, Int>, val layout: PdfLayout) : Preview
}

/** A rendered preview, the bytes to save when rendering already produced them, and pages that overflowed. */
class RenderOutput(val preview: Preview, val bytes: ByteArray?, val overflowing: List<String> = emptyList())

/** Builds previews and exports from a comparison; runs off the main thread. */
class Renderer(private val cacheDir: File, private val backgrounds: BackgroundStore, private val locale: Locale = Locale.getDefault()) {
    private fun documents(comparison: Comparison, options: Options) = Documents(comparison, options, locale)

    fun preview(comparison: Comparison, options: Options, content: ExportContent, format: ExportKind,
                previewFile: File, isCancelled: () -> Boolean): RenderOutput {
        val docs = documents(comparison, options.forPages(format))
        val rows = mutableListOf<PreviewRow>()
        val destinations = mutableMapOf<Int, Int>()
        if (format.paged) {
            val measurer = PaintMeasurer(backgrounds.face(options.pdfFont))
            val layout = if (content == ExportContent.CONCORDANCE) docs.concordancePdfLayout(measurer, isCancelled) else docs.pdfLayout(measurer, isCancelled)
            if (layout.pages.isEmpty()) throw AppFailure("No cards match these settings.")
            val bytes = AndroidPdf.write(layout, docs, measurer, backgrounds, isCancelled)
            previewFile.parentFile?.mkdirs()
            previewFile.writeBytes(bytes)
            layout.pages.forEachIndexed { i, page ->
                page.destinations.forEach { destinations[it.verse] = if (options.flashcards) i - 1 else i }
                val text = page.lines.joinToString("\n") { line -> line.parts.joinToString("") { it.run.text } }
                rows += PreviewRow(listOf(Run(text)), 12.0)
            }
            return RenderOutput(Preview.Pdf(previewFile, docs, rows, destinations, layout), if (format.images) null else bytes, layout.overflowing)
        }
        val size = if (format == ExportKind.HTML) options.htmlSize else options.rtfSize
        var bytes: ByteArray? = null
        when {
            format == ExportKind.ANKI -> {
                for (card in docs.flashcards) {
                    if (isCancelled()) break
                    card.verseIndices.forEach { destinations.putIfAbsent(it, rows.size) }
                    rows += PreviewRow(docs.card(options.cardFrontContent, card, true), options.ankiFrontSize * .75, card = "Front")
                    rows += PreviewRow(docs.back(card), options.ankiBackSize * .75, card = "Back")
                }
                if (rows.isEmpty()) throw AppFailure("No cards match these settings.")
            }
            format == ExportKind.CSV -> {
                bytes = docs.concordanceCsv()
                bytes.decodeToString().removePrefix("\uFEFF").lineSequence().forEach { rows += PreviewRow(listOf(Run(it)), 12.0) }
            }
            content == ExportContent.CONCORDANCE -> {
                for (block in docs.concordanceBlocks(isCancelled = isCancelled)) {
                    val heading = if (block.scale == 1.4) block.runs.first().text else null
                    rows += PreviewRow(block.runs, block.scale * size, heading)
                }
            }
            else -> {
                if (options.titlePage) rows += PreviewRow(docs.titleRuns(), size * 1.2)
                if (docs.showLegend || options.titlePage) rows += PreviewRow(docs.legend(), size)
                for (i in comparison.shown) {
                    if (isCancelled()) break
                    destinations[i] = rows.size
                    rows += PreviewRow(docs.full(i), size)
                }
            }
        }
        return RenderOutput(Preview.Rows(docs, rows, destinations), bytes)
    }

    /** The file to save, and any verses that ran onto a second page. */
    fun export(comparison: Comparison, options: Options, content: ExportContent, format: ExportKind, deckName: String): Pair<ByteArray, List<String>> {
        val documents = documents(comparison, options)
        if (format.images) {
            val painter = painter(comparison, options, content, format)
            val bytes = java.io.ByteArrayOutputStream()
            java.util.zip.ZipOutputStream(bytes).use { zip ->
                for (i in painter.layout.pages.indices) {
                    zip.putNextEntry(java.util.zip.ZipEntry(painter.name(deckName.substringAfterLast('/'), i, format)))
                    painter.image(i, format, zip)
                    zip.closeEntry()
                }
            }
            return bytes.toByteArray() to painter.layout.overflowing
        }
        return when (content to format) {
            ExportContent.VERSES to ExportKind.HTML -> documents.html().toByteArray() to emptyList()
            ExportContent.VERSES to ExportKind.RTF -> documents.rtf().toByteArray() to emptyList()
            ExportContent.VERSES to ExportKind.PDF, ExportContent.FLASHCARDS to ExportKind.PDF, ExportContent.CONCORDANCE to ExportKind.PDF ->
                pdf(documents, content) { false }
            ExportContent.FLASHCARDS to ExportKind.ANKI -> AnkiWriter.pack(cacheDir, documents, deckName) to emptyList()
            ExportContent.CONCORDANCE to ExportKind.HTML -> documents.concordanceHtml().toByteArray() to emptyList()
            ExportContent.CONCORDANCE to ExportKind.RTF -> documents.concordanceRtf().toByteArray() to emptyList()
            ExportContent.CONCORDANCE to ExportKind.CSV -> documents.concordanceCsv() to emptyList()
            else -> throw AppFailure("${content.label} can't be exported as ${format.label}.")
        }
    }

    private fun Options.forPages(format: ExportKind) =
        if (format == ExportKind.PNG && !pngBackground || format == ExportKind.SVG && !svgBackground)
            copy(backgroundImage = null, backBackgroundImage = null) else this

    internal fun painter(comparison: Comparison, options: Options, content: ExportContent, format: ExportKind): PagePainter {
        val docs = documents(comparison, options.forPages(format))
        val measurer = PaintMeasurer(backgrounds.face(options.pdfFont))
        val layout = if (content == ExportContent.CONCORDANCE) docs.concordancePdfLayout(measurer) else docs.pdfLayout(measurer)
        if (layout.pages.isEmpty()) throw AppFailure("No cards match these settings.")
        return PagePainter(layout, docs, measurer, backgrounds)
    }

    private fun pdf(documents: Documents, content: ExportContent, isCancelled: () -> Boolean): Pair<ByteArray, List<String>> {
        val measurer = PaintMeasurer(backgrounds.face(documents.options.pdfFont))
        val layout = if (content == ExportContent.CONCORDANCE) documents.concordancePdfLayout(measurer, isCancelled) else documents.pdfLayout(measurer, isCancelled)
        if (layout.pages.isEmpty()) throw AppFailure("No cards match these settings.")
        return AndroidPdf.write(layout, documents, measurer, backgrounds, isCancelled) to layout.overflowing
    }
}
