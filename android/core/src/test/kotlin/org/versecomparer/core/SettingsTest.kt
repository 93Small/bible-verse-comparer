package org.versecomparer.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.serialization.json.*

/** Ported from the Swift "Saved settings" suite and the settings checks of the later suites. */
class SettingsTest {
    private fun decode(json: String) = assertNotNull(OptionsJson.decodingWithDefaults(json))

    @Test fun defaultsMatchTheBaseline() {
        val options = Options()
        assertTrue(options.htmlSize == 12.0 && options.pdfSize == 12.0 && options.rtfSize == 12.0)
        assertTrue(options.ankiFrontSize == 22.0 && options.ankiBackSize == 22.0)
        assertTrue(options.colorWords && options.underlineUniqueBeginnings && options.underlineUniqueEndings && options.showWordReferences)
        assertTrue(!options.htmlLinks && !options.pdfLinks && options.rtfLinks)
        assertTrue(!options.customPage && options.pageWidth == 612.0 && options.pageHeight == 792.0)
        assertTrue(options.centerFlashcards && options.flashcardScaling == FlashcardScaling.OFF)
        assertTrue(options.backgroundImage == null && !options.textShadow)
    }

    @Test fun corruptSettingsFallBackToDefaults() {
        assertNull(OptionsJson.decodingWithDefaults("not json"))
    }

    /** Settings saved by an older or newer version (missing or extra keys) still load. */
    @Test fun partialSettingsKeepOtherDefaults() {
        assertEquals(Options(pdfSize = 20.0), decode("""{"pdfSize": 20, "futureSetting": true}"""))
    }

    /** A damaged entry resets only itself; the other saved settings survive. */
    @Test fun damagedSettingFallsBackAlone() {
        val options = decode("""{"pdfSize": "huge", "flashcards": true, "red": [0.5, 0, 0.5], "green": [1, 2]}""")
        assertEquals(Options().pdfSize, options.pdfSize, "wrong type: back to default")
        assertEquals(Options().green, options.green, "malformed color: back to default")
        assertTrue(options.flashcards)
        assertEquals("#800080", options.red.hex)
    }

    /** Settings exactly as saved by the macOS app's earlier, hand-written encoder must load unchanged. */
    @Test fun settingsSavedByPreviousVersionLoad() {
        val saved = """
            {"numberVerses":true,"boldNumbers":false,"singularPsalm":false,"directions":true,"countMarkers":true,
             "blue":[0.2,0.4,0.6],"green":[0.0941,0.5059,0.2902],"red":[0.7725,0.1647,0.1922],
             "htmlSize":14,"pdfSize":16,"rtfSize":11,"pdfFrontSize":30,"pdfBackSize":18,"ankiFrontSize":24,"ankiBackSize":20,
             "htmlLinks":true,"pdfLinks":true,"rtfLinks":false,"customPage":true,"width":6,"height":4,
             "flashcards":true,"centerFlashcards":false,"flashcardScaling":"Back only","ignoreSizesWhenScaling":true,"allowBreaks":true}
        """
        val options = decode(saved)
        assertTrue(options.numberVerses && !options.boldNumbers && !options.singularPsalm && options.directions && options.countMarkers)
        assertEquals("#336699", options.blue.hex)
        assertEquals(listOf(14.0, 16.0, 11.0), listOf(options.htmlSize, options.pdfSize, options.rtfSize))
        assertEquals(listOf(30.0, 18.0, 24.0, 20.0), listOf(options.pdfFrontSize, options.pdfBackSize, options.ankiFrontSize, options.ankiBackSize))
        assertTrue(options.htmlLinks && options.pdfLinks && !options.rtfLinks)
        assertTrue(options.customPage && options.width == 6.0 && options.height == 4.0)
        assertTrue(options.flashcards && !options.centerFlashcards && options.flashcardScaling == FlashcardScaling.BACK)
        assertTrue(options.ignoreSizesWhenScaling && options.allowBreaks)
        // And the encoder writes the same shape back (colors as [r, g, b], enums by name).
        val reencoded = OptionsJson.toJson(options)
        assertEquals(3, reencoded.getValue("blue").jsonArray.size)
        assertEquals("Back only", reencoded.getValue("flashcardScaling").jsonPrimitive.content)
    }

    @Test fun olderSettingsGetTheNewerDefaults() {
        val options = decode("""{"pdfSize": 14}""")
        assertEquals(14.0, options.pdfSize)
        assertTrue(options.colorWords && options.underlineUniqueBeginnings && options.underlineUniqueEndings)
        assertTrue(options.colorOnce && options.colorTwice && options.colorThreeTimes && options.colorFourTimes && options.referencesOnlyForColoredWords)
        assertTrue(options.colorStyle == ColorStyle.TEXT && options.highlightOpacity == 1.0 && !options.separateHighlightOpacities)
        assertTrue(options.wordLists.isEmpty())
        assertEquals(FlashcardVerseColoring.PHRASES, options.flashcardVerseColoring)
        assertTrue(options.styleOnce == CountStyle.PLAIN && options.styleFourTimes == CountStyle.PLAIN)
        assertTrue(!options.textShadow && options.shadowTransparency == 0.4 && options.shadowColorMode == ShadowColorMode.CUSTOM)
        assertEquals(RgbColor.white, options.shadowColor, "white by default")
        assertEquals(BackgroundFit.ACTUAL_SIZE, options.backgroundFit)
    }

    @Test fun oldVectorScalingSettingIsIgnored() {
        assertEquals(BackgroundFit.ACTUAL_SIZE, decode("""{"backgroundScaling": "Fit width", "pdfSize": 14}""").backgroundFit)
    }

    @Test fun everySettingSurvivesARoundTrip() {
        val list = WordList("Names", listOf("God", "the world"), RgbColor(1.0, 0.5, 0.25), opacity = 0.5, enabled = false, sharesColorWith = "ABC", builtIn = "Nouns")
        val options = Options(
            cardFrontContent = CardContent.WHOLE_VERSE, cardBackContent = CardContent.PHRASES_USED_TWICE, styleTwice = CountStyle(bold = true, underline = true),
            colorStyle = ColorStyle.HIGHLIGHT, wordLists = listOf(list), backgroundImage = "X/a.png", backgroundFit = BackgroundFit.FIT_HEIGHT,
            shadowColorMode = ShadowColorMode.CONTRASTING, flashcardVerseColoring = FlashcardVerseColoring.WORDS, highlightTwiceOpacity = 0.3,
        )
        assertEquals(options, OptionsJson.decodingWithDefaults(OptionsJson.encode(options)))
        assertEquals(CardContent.VERSE_TEXT, decode("""{"cardBackContent": "Verse text"}""").cardBackContent)
        assertEquals(null, decode("""{"backgroundImage": null}""").backgroundImage)
        assertTrue(decode("""{"colorWords": null}""").colorWords, "null is damage for a required setting, so it keeps the default")
    }

    @Test fun aDamagedWordListResetsOnlyTheLists() {
        val options = decode("""{"pdfSize": 9, "wordLists": [{"name": "A", "entries": ["God"], "color": [1, 1, 0]}, {"name": 3}]}""")
        assertEquals(9.0, options.pdfSize)
        assertTrue(options.wordLists.isEmpty())
        val lenient = decode("""{"wordLists": [{"id": "L1", "name": "A", "entries": ["God"], "color": [1, 1, 0]}]}""")
        assertEquals(listOf("L1"), lenient.wordLists.map { it.id })
        assertTrue(lenient.wordLists[0].enabled && lenient.wordLists[0].opacity == 1.0)
    }
}
