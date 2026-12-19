package org.versecomparer.core

/**
 * Measures text for PDF layout. On Android, back this with a `Paint` using the serif typefaces (regular,
 * bold, italic, bold italic); in tests, any consistent approximation.
 */
fun interface TextMeasurer {
    /** The advance width, in points, of `text` set in the given face at `size` points. */
    fun width(text: String, bold: Boolean, italic: Boolean, size: Double): Double
}

enum class PageSide { FRONT, BACK }

data class PdfRect(val x: Double, val y: Double, val width: Double, val height: Double)

/** One word or space of a line, at its measured position. */
class PdfPart(val run: Run, val x: Double, val width: Double)

/**
 * A line of text. Coordinates are PDF points with the origin at the bottom left of the page and y
 * upward, as in the macOS renderer; on an Android canvas, draw at `pageHeight - y`.
 */
class PdfLine(val baseline: Double, val pointSize: Double, val parts: List<PdfPart>) {
    /** The band filled behind a highlighted part, before the text is drawn. */
    fun highlightRect(part: PdfPart) = PdfRect(part.x, baseline - pointSize * 0.28, part.width, pointSize * 1.18)
    /** The clickable area of a part that links to a verse. */
    fun linkRect(part: PdfPart) = PdfRect(part.x, baseline - pointSize / 4 - 2, part.width, pointSize)
}

/** A named link target ("verse-3") at the top left of the block it marks. */
data class PdfDestination(val verse: Int, val x: Double, val y: Double) {
    val name: String get() = "verse-$verse"
}

class PdfPage(val side: PageSide) {
    val lines = mutableListOf<PdfLine>()
    val destinations = mutableListOf<PdfDestination>()
}

/** The reading shadow behind text: offset (PDF coordinates, so negative y is down), blur, and a color per [RunColor]. */
data class TextShadow(val offsetX: Double, val offsetY: Double, val blur: Double, val colors: List<RgbColor>)

/**
 * What goes where on every page. A platform renderer draws, per page: the background image (named by
 * [frontBackground] or [backBackground] by side, sized by [backgroundFit]), then each line's highlight
 * bands ([Documents.background]), then its text ([Documents.color], [Run.fontSize], [Run.baselineOffset],
 * underlines) with [textShadow] when set, then link annotations to [PdfDestination]s when [links] is on.
 */
class PdfLayout(
    val pageWidth: Double,
    val pageHeight: Double,
    val pages: List<PdfPage>,
    /** References of blocks too tall for one page that were allowed to break across pages. */
    val overflowing: List<String>,
    val links: Boolean,
    val frontBackground: String?,
    val backBackground: String?,
    val backgroundFit: BackgroundFit,
    val textShadow: TextShadow?,
)

/** The verses (or flash cards) laid out on pages. Throws [AppFailure] naming the verse that can't fit. */
fun Documents.pdfLayout(measurer: TextMeasurer, isCancelled: () -> Boolean = { false }): PdfLayout {
    val layout = PdfLayoutBuilder(this, measurer)
    // Flash cards keep strict front/back page pairs, so the key only appears on normal pages.
    if (options.titlePage && !options.flashcards) {
        layout.draw(titleRuns() + Run("\n\n") + marking.key(), "Title page", null, true, options.pdfSize)
    } else if (showLegend && !options.flashcards) {
        layout.draw(legend(), "The count-marker key", null, forcePage = false, requestedSize = options.pdfSize)
    }
    if (options.flashcards) {
        for (flashcard in flashcards) {
            if (isCancelled()) break
            val reference = reference(flashcard.verseIndex)
            layout.draw(card(options.cardFrontContent, flashcard, numbered = true), reference, null, forcePage = true,
                requestedSize = options.pdfFrontSize, scaleToFit = options.flashcardScaling.scalesFront)
            layout.draw(back(flashcard), reference, flashcard.destination, forcePage = true,
                requestedSize = options.pdfBackSize, scaleToFit = options.flashcardScaling.scalesBack, side = PageSide.BACK)
        }
    } else {
        for (index in comparison.shown) {
            if (isCancelled()) break
            layout.draw(full(index), reference(index), index, forcePage = options.titlePage && index == 0, requestedSize = options.pdfSize)
        }
    }
    return layout.finish()
}

/**
 * The concordance on pages, using the PDF page size and text size. It's a running list, so flash-card
 * layout never applies and long reference lists simply continue onto the next page.
 */
fun Documents.concordancePdfLayout(measurer: TextMeasurer, isCancelled: () -> Boolean = { false }): PdfLayout {
    val settings = options.copy(flashcards = false, allowBreaks = true, pdfLinks = false)
    val documents = Documents(comparison, settings, locale)
    val concordance = index()
    val size = settings.pdfSize
    val layout = PdfLayoutBuilder(documents, measurer)
    layout.draw(listOf(Run(concordance.title, bold = true)), "The concordance title", null, false, minOf(576.0, size * 1.8))
    layout.draw(listOf(Run(concordance.summary(locale), RunColor.DARK_GRAY)), "The concordance summary", null, false, size)
    // Entries are single lines, so they sit closer together than verse paragraphs; a heading keeps room
    // for its first entry below it.
    val entryHeight = size * 1.25 + 2
    for (section in concordance.sections) {
        if (isCancelled()) break
        layout.draw(listOf(Run(section.title, bold = true)), "The “${section.title}” heading", null, false, minOf(576.0, size * 1.4),
            spacingAfter = size * 0.3, keepWithNext = entryHeight)
        for (entry in section.entries) {
            layout.draw(documents.concordanceRuns(entry), "The concordance entry “${entry.word}”", null, false, size, spacingAfter = size * 0.25)
        }
    }
    return layout.finish()
}

/** Splits and measures words, breaks lines, fits flash-card text, and moves to new pages as needed. */
private class PdfLayoutBuilder(private val documents: Documents, private val measurer: TextMeasurer) {
    /** One word or space: its run and its measured width. */
    private class Part(val run: Run, val width: Double)
    /** Consecutive word parts (or consecutive spaces), which are kept together when breaking lines. */
    private class Group(val parts: MutableList<Part>, val space: Boolean, var width: Double)

    private val options = documents.options
    private val width = options.pageWidth
    private val height = options.pageHeight
    private val margin: Double
    private val available: Double
    private val pages = mutableListOf<PdfPage>()
    private val overflow = mutableListOf<String>()
    /** Top of the free space on the current page. */
    private var top = 0.0

    /** Widths already measured, by text, font and size: words like "the" repeat thousands of times. */
    private data class WidthKey(val text: String, val font: Int, val size: Double)
    private val widths = HashMap<WidthKey, Double>()

    init {
        val requestedSizes = if (options.flashcards) listOf(options.pdfFrontSize, options.pdfBackSize) else listOf(options.pdfSize)
        val pageRange = 144.0..1728.0
        if (!width.isFinite() || !height.isFinite() || width !in pageRange || height !in pageRange ||
            !requestedSizes.all { it.isFinite() && it in Options.TEXT_SIZE_RANGE }) {
            throw AppFailure("Use page dimensions from 2 to 24 inches and text sizes from 6 to 576 points.")
        }
        margin = minOf(54.0, width * 0.1, height * 0.1)
        available = width - margin * 2
    }

    fun finish(): PdfLayout {
        val shadow = if (!options.textShadow) null else {
            // Clamped, since saved settings could hold out-of-range values. The offset points down and to
            // the right; size 0 leaves the shadow centered as a glow.
            val distance = options.shadowSize.coerceIn(Options.SHADOW_SIZE_RANGE)
            val blur = options.shadowFade.coerceIn(Options.SHADOW_FADE_RANGE)
            val opacity = 1 - options.shadowTransparency.coerceIn(0.0, 1.0)
            val colors = documents.palette.map { text ->
                (if (options.shadowColorMode == ShadowColorMode.CONTRASTING) ShadowColorMode.contrasting(text) else options.shadowColor).withAlpha(opacity)
            }
            TextShadow(distance, -distance, blur, colors)
        }
        val front = options.backgroundImage
        val back = if (options.flashcards && !options.sameBackgroundBothSides) options.backBackgroundImage else front
        return PdfLayout(width, height, pages.toList(), overflow.toList(), options.pdfLinks, front, back, options.backgroundFit, shadow)
    }

    /**
     * Lays out one block of text; `reference` names it in error messages and `destination` marks it as a
     * link target. `spacingAfter` is the gap below the block; `keepWithNext` reserves extra room below it,
     * so a heading moves to the next page rather than being stranded without its entries. `side` picks the
     * background for any page this block starts.
     */
    fun draw(
        runs: List<Run>, reference: String, destination: Int?, forcePage: Boolean, requestedSize: Double,
        scaleToFit: Boolean = false, spacingAfter: Double = 12.0, keepWithNext: Double = 0.0, side: PageSide = PageSide.FRONT,
    ) {
        val fitted = options.flashcards && scaleToFit
        val maximum = if (options.ignoreSizesWhenScaling) 576.0 else requestedSize
        val (lines, pointSize) = if (fitted) fittedLayout(runs, reference, maximum) else layout(runs, reference, requestedSize) to requestedSize
        val lineHeight = pointSize * 23 / 12
        val blockHeight = blockHeight(lines, pointSize)
        if (blockHeight > height - margin * 2) {
            if (!options.allowBreaks || options.flashcards) {
                throw AppFailure("$reference does not fit on one page. Increase page size or reduce PDF text size.")
            }
            overflow.add(reference)
        }
        if (forcePage || pages.isEmpty() || top - blockHeight - keepWithNext < margin) newPage(side)
        val centered = options.flashcards && options.centerFlashcards
        val blockTop = if (centered) (height + blockHeight) / 2 else top
        if (destination != null) pages.last().destinations.add(PdfDestination(destination, margin, blockTop))
        var baseline = blockTop - pointSize
        for (line in lines) {
            if (baseline - pointSize / 4 - 2 < margin) { newPage(side); baseline = top - pointSize }
            var x = if (centered) (width - line.sumOf { it.width }) / 2 else margin
            val parts = line.map { part -> PdfPart(part.run, x, part.width).also { x += part.width } }
            pages.last().lines.add(PdfLine(baseline, pointSize, parts))
            baseline -= lineHeight
        }
        top = baseline + lineHeight - pointSize / 4 - spacingAfter
    }

    private fun newPage(side: PageSide) {
        pages.add(PdfPage(side))
        top = height - margin
    }

    /** The run's text split into alternating runs of spaces and non-spaces. */
    private fun fragments(text: String): List<Pair<String, Boolean>> {
        val result = mutableListOf<Pair<String, Boolean>>()
        var start = 0
        var space = text.firstOrNull()?.isWhitespace() ?: false
        for (i in text.indices) {
            if (text[i].isWhitespace() == space) continue
            result.add(text.substring(start, i) to space)
            start = i
            space = !space
        }
        if (start < text.length) result.add(text.substring(start) to space)
        return result
    }

    /** Splits runs into word/space fragments and measures each one at `pointSize`. */
    private fun measure(runs: List<Run>, pointSize: Double): List<Group> {
        val groups = mutableListOf<Group>()
        for (run in runs) {
            for ((text, space) in fragments(run.text)) {
                val fragment = run.copy(text = text)
                val width = widths.getOrPut(WidthKey(text, run.fontIndex, pointSize)) {
                    measurer.width(text, run.bold, run.italic, run.fontSize(pointSize))
                }
                if (groups.lastOrNull()?.space != space) groups.add(Group(mutableListOf(), space, 0.0))
                groups.last().parts.add(Part(fragment, width))
                groups.last().width += width
            }
        }
        return groups
    }

    /**
     * Breaks measured groups into lines. `scale` multiplies every measured width, so a layout measured once
     * can be line-broken at other sizes (width is proportional to point size) without re-measuring.
     */
    private fun breakLines(groups: List<Group>, reference: String, scale: Double = 1.0): List<List<Part>> {
        val lines = mutableListOf<List<Part>>()
        var current = mutableListOf<Part>()
        var lineWidth = 0.0
        var pending: Group? = null
        for (group in groups) {
            if (group.space) {
                val breaks = group.parts.sumOf { part -> part.run.text.count { it == '\n' } }
                if (breaks == 0) pending = group else {
                    repeat(breaks) { lines.add(current); current = mutableListOf() }
                    pending = null
                    lineWidth = 0.0
                }
                continue
            }
            val groupWidth = group.width * scale
            val pendingWidth = (pending?.width ?: 0.0) * scale
            if (groupWidth > available) {
                throw AppFailure("$reference: a complete word with punctuation/subscript is wider than the page. Increase page width or reduce text size.")
            }
            if (lineWidth > 0 && lineWidth + pendingWidth + groupWidth > available) {
                lines.add(current); current = mutableListOf(); lineWidth = 0.0
            }
            if (lineWidth > 0 && pending != null) { current.addAll(pending.parts); lineWidth += pendingWidth }
            current.addAll(group.parts)
            lineWidth += groupWidth
            pending = null
        }
        if (current.isNotEmpty()) lines.add(current)
        return lines
    }

    private fun layout(runs: List<Run>, reference: String, pointSize: Double) = breakLines(measure(runs, pointSize), reference)

    private fun blockHeight(lines: List<List<Part>>, pointSize: Double) =
        pointSize * 1.25 + 2 + maxOf(0, lines.size - 1) * (pointSize * 23 / 12)

    /**
     * Finds the largest size that fits a flash-card page; four points is the emergency floor. The text is
     * measured once at the maximum size; the binary search only re-breaks lines with scaled widths, and real
     * measuring happens again only for the chosen size.
     */
    private fun fittedLayout(runs: List<Run>, reference: String, maximum: Double): Pair<List<List<Part>>, Double> {
        val availableHeight = height - margin * 2
        fun fits(lines: List<List<Part>>, pointSize: Double) = blockHeight(lines, pointSize) <= availableHeight
        val measured = measure(runs, maximum)
        runCatching { breakLines(measured, reference) }.getOrNull()?.let { if (fits(it, maximum)) return it to maximum }
        fun estimatedFit(pointSize: Double) =
            runCatching { breakLines(measured, reference, pointSize / maximum) }.getOrNull()?.let { fits(it, pointSize) } ?: false
        val minimum = 4.0
        var lower = minimum
        var upper = maximum
        repeat(10) {
            val candidate = (lower + upper) / 2
            if (estimatedFit(candidate)) lower = candidate else upper = candidate
        }
        // Widths are very nearly but not exactly proportional to size, so confirm with a real layout and
        // step down slightly in the rare case it doesn't fit.
        var candidate = lower
        while (candidate > minimum) {
            runCatching { layout(runs, reference, candidate) }.getOrNull()?.let { if (fits(it, candidate)) return it to candidate }
            candidate = maxOf(minimum, candidate * 0.97)
        }
        val lines = runCatching { layout(runs, reference, minimum) }.getOrNull()?.takeIf { fits(it, minimum) }
            ?: throw AppFailure("$reference does not fit on one flash card even when scaled to 4 points. Increase the page size.")
        return lines to minimum
    }
}
