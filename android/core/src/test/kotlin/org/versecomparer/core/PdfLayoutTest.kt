package org.versecomparer.core

import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import org.versecomparer.core.DocumentsTest.Companion.linkedOptions
import org.versecomparer.core.DocumentsTest.Companion.marked
import org.versecomparer.core.DocumentsTest.Companion.pair
import org.versecomparer.core.TestData.documents
import org.versecomparer.core.TestData.measurer
import org.versecomparer.core.TestData.text
import org.versecomparer.core.TestData.verse

/** The Swift PDF tests' page structure, checked on the layout rather than on a rendered PDF. */
class PdfLayoutTest {
    private val card = Options(flashcards = true, customPage = true, width = 5.0, height = 3.0)
    private val longVerse = Comparison(listOf(Verse("Acts", 9, 1, "A long verse, with punctuation! ".repeat(100))))

    @Test fun pdfFitsOnOnePage() {
        assertEquals(1, documents(pair, linkedOptions).pdfLayout(measurer).pages.size)
    }

    @Test fun flashcardsHaveTwoPagesPerVerse() {
        val layout = documents(pair, linkedOptions.copy(flashcards = true, customPage = true, width = 5.0, height = 3.0)).pdfLayout(measurer)
        assertEquals(4, layout.pages.size)
        assertEquals(listOf(PageSide.FRONT, PageSide.BACK, PageSide.FRONT, PageSide.BACK), layout.pages.map { it.side })
    }

    @Test fun flashcardFrontsAndBacksAreCenteredByDefault() {
        val layout = documents(Comparison(listOf(Verse("John", 3, 16, "For God so loved the world."))), card).pdfLayout(measurer)
        assertEquals(2, layout.pages.size)
        for (page in layout.pages) {
            val line = page.lines.single()
            val left = line.parts.first().x
            val right = line.parts.last().let { it.x + it.width }
            assertTrue(abs((left + right) / 2 - layout.pageWidth / 2) < 1)
            // The block's top and bottom sit equally far from the page's middle.
            val top = line.baseline + line.pointSize
            val bottom = top - (line.pointSize * 1.25 + 2)
            assertTrue(abs((top + bottom) / 2 - layout.pageHeight / 2) < 1)
        }
    }

    /** Every card must fit on its own page, and text must grow to fill it. */
    @Test fun ignoringSizesScalesEveryCardToFit() {
        val comparison = Comparison(TestData.bible.select("Psalms 119").verses)
        val layout = documents(comparison, card.copy(flashcardScaling = FlashcardScaling.BOTH, ignoreSizesWhenScaling = true)).pdfLayout(measurer)
        assertEquals(comparison.verses.size * 2, layout.pages.size, "one front and one back page per verse")
        assertTrue(layout.pages[0].lines[0].pointSize > 30, "a one-line reference front grows beyond the default size")
    }

    @Test fun flashcardScalingDefaultsOffAndCanTargetEitherSide() {
        assertEquals(FlashcardScaling.OFF, Options().flashcardScaling)
        fun layout(comparison: Comparison, scaling: FlashcardScaling) = documents(comparison, card.copy(flashcardScaling = scaling)).pdfLayout(measurer)
        val longBack = Comparison(listOf(verse(1, "A long verse with punctuation. ".repeat(25))))
        assertFailsWith<AppFailure> { layout(longBack, FlashcardScaling.FRONT) }
        assertTrue(layout(longBack, FlashcardScaling.BACK).pages.isNotEmpty())
        val longFront = Comparison(listOf(Verse("A".repeat(80), 1, 1, "Short back.")))
        assertTrue(layout(longFront, FlashcardScaling.FRONT).pages.isNotEmpty())
        assertFailsWith<AppFailure> { layout(longFront, FlashcardScaling.BACK) }
        assertTrue(layout(longFront, FlashcardScaling.BOTH).pages.isNotEmpty())
    }

    @Test fun oversizedVerseThrowsNamingTheVerse() {
        val error = assertFailsWith<AppFailure> { documents(longVerse, linkedOptions.copy(customPage = true, width = 5.0, height = 3.0)).pdfLayout(measurer) }
        assertTrue(error.message!!.contains("Acts 9:1"))
    }

    @Test fun allowBreaksReportsSpanningVerse() {
        val layout = documents(longVerse, linkedOptions.copy(customPage = true, width = 5.0, height = 3.0, allowBreaks = true)).pdfLayout(measurer)
        assertEquals(listOf("Acts 9:1"), layout.overflowing)
        assertTrue(layout.pages.size > 1)
    }

    /** Flash cards put verse 1's back on page 1 and verse 2's back on page 3, and each cites the other. */
    @Test fun pdfLinksJumpToTheCitedVerse() {
        val layout = documents(pair, linkedOptions.copy(flashcards = true, customPage = true, width = 5.0, height = 3.0)).pdfLayout(measurer)
        val destinationPages = layout.pages.withIndex().flatMap { (index, page) -> page.destinations.map { it.verse to index } }.toMap()
        fun linkTargets(page: Int) = layout.pages[page].lines.flatMap { it.parts }.mapNotNull { it.run.target }.map { destinationPages.getValue(it) }.toSet()
        assertTrue(layout.links)
        assertEquals(setOf(3), linkTargets(1))
        assertEquals(setOf(1), linkTargets(3))
        assertTrue(linkTargets(0).isEmpty(), "reference fronts have no subscripts")
    }

    @Test fun markersAndKeyInPdf() {
        val layout = documents(pair, marked).pdfLayout(measurer)
        assertTrue(layout.text().contains("Key:"))
        assertEquals(1, layout.pages.size)
    }

    /** Flash cards must stay strict front/back pairs, so they get markers but no key page. */
    @Test fun flashcardsGetMarkersButNoKey() {
        val layout = documents(pair, marked.copy(flashcards = true, customPage = true, width = 5.0, height = 3.0)).pdfLayout(measurer)
        assertEquals(4, layout.pages.size)
        assertFalse(layout.text().contains("Key:"))
    }

    @Test fun outputsHoldOnlyTheShownVerses() {
        val verses = listOf(Verse("John", 1, 1, "alpha beta"), Verse("John", 1, 2, "gamma delta"), Verse("John", 1, 3, "alpha zeta"))
        val text = documents(Comparison(verses, outputLimit = 1)).pdfLayout(measurer).text()
        assertTrue(text.contains("beta") && text.contains("John 1:3"))
        assertFalse(text.contains("zeta"))
    }

    @Test fun phraseCardsExportToPdf() {
        val comparison = Comparison(DocumentsTest.phraseVerses, unit = ComparisonUnit.LongestPhrases())
        val options = Options(flashcards = true, cardFrontContent = CardContent.PHRASES_USED_TWICE, cardBackContent = CardContent.VERSE_TEXT)
        assertEquals(4, documents(comparison, options).pdfLayout(measurer).pages.size)
    }

    @Test fun pageAndTextSizesAreValidated() {
        assertFailsWith<AppFailure> { documents(pair, Options(customPage = true, width = 1.0)).pdfLayout(measurer) }
        assertFailsWith<AppFailure> { documents(pair, Options(pdfSize = 600.0)).pdfLayout(measurer) }
    }

    @Test fun longConcordancePdfIgnoresFlashcardSettings() {
        val comparison = Comparison(TestData.bible.select("Psalms 119").verses)
        val layout = documents(comparison, card).concordancePdfLayout(measurer)
        assertTrue(layout.pages.size > 2)
        assertTrue(layout.text(0).startsWith("Concordance"))
        assertFalse(layout.links)
    }

    @Test fun shadowAndBackgroundsArePassedToTheRenderer() {
        val options = card.copy(textShadow = true, shadowSize = 99.0, shadowFade = -1.0, shadowTransparency = 0.25,
            shadowColorMode = ShadowColorMode.CONTRASTING, backgroundImage = "front.png", backBackgroundImage = "back.png", sameBackgroundBothSides = false)
        val layout = documents(pair, options).pdfLayout(measurer)
        val shadow = layout.textShadow!!
        assertEquals(10.0, shadow.offsetX, "clamped size")
        assertEquals(-10.0, shadow.offsetY)
        assertEquals(0.0, shadow.blur, "clamped fade")
        assertEquals(RgbColor.white.withAlpha(0.75), shadow.colors[RunColor.BLACK.ordinal])
        assertEquals("front.png", layout.frontBackground)
        assertEquals("back.png", layout.backBackground)
        assertEquals("front.png", documents(pair, options.copy(sameBackgroundBothSides = true)).pdfLayout(measurer).backBackground)
    }
}
