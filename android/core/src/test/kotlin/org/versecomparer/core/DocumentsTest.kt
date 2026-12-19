package org.versecomparer.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue
import org.versecomparer.core.TestData.documents
import org.versecomparer.core.TestData.verse

/** Ported from the Swift document, marking, color, phrase, highlight, word-list and card suites. */
class DocumentsTest {
    companion object {
        val pair = Comparison(listOf(
            Verse("John", 1, 1, "Shared words, here."),
            Verse("John", 1, 2, "Shared words, there."),
        ))
        val linkedOptions = Options(htmlLinks = true, pdfLinks = true, rtfLinks = true, numberVerses = true, boldNumbers = false, directions = true)
        val marked = Options(countMarkers = true)

        /** "alpha" once, "beta" twice, "gamma" three times. */
        val counted = Comparison(listOf(
            verse(1, "Alpha beta gamma."),
            verse(2, "Beta gamma one."),
            verse(3, "Gamma two three."),
        ))

        /** Verses 1 and 2 share "In the beginning"; verses 1 and 3 share "the Word". */
        val phraseVerses = listOf(
            verse(1, "In the beginning was the Word."),
            verse(2, "In the beginning God created."),
            verse(3, "The Word was God."),
        )

        /** "Alpha beta" in `count` verses, each followed by a word of its own. */
        fun repeated(count: Int) = Comparison((1..count).map { verse(it, "Alpha beta own$it.") }, unit = ComparisonUnit.LongestPhrases())

        fun List<Run>.text() = joinToString("") { it.text }
    }

    // Document exports

    @Test fun htmlHasLinkDestinations() {
        val html = documents(pair, linkedOptions).html()
        assertTrue(html.contains("href=\"#verse-1\""))
        assertTrue(html.contains("id=\"verse-1\""))
        assertTrue(html.startsWith("<!doctype html>"))
    }

    @Test fun htmlEscapesVerseText() {
        val comparison = Comparison(listOf(verse(1, "<script>alert(1)</script> & \"quotes\"")))
        val html = documents(comparison).html()
        assertFalse(html.contains("<script>"))
        assertTrue(html.contains("&lt;"))
    }

    @Test fun rtfHasLinks() {
        val rtf = documents(pair, linkedOptions).rtf()
        assertTrue(rtf.contains("HYPERLINK"))
        assertTrue(rtf.contains("bkmkstart verse1"))
        assertTrue(rtf.startsWith("{\\rtf1"))
    }

    @Test fun cardFrontAndBackContentCanBeChosenIndependently() {
        val comparison = Comparison(listOf(verse(1, "Alpha shared omega."), verse(2, "Beta shared delta.")))
        assertEquals(CardContent.VERSE_REFERENCE, Options().cardFrontContent)
        assertEquals(CardContent.VERSE_TEXT, Options().cardBackContent)
        val options = Options(cardFrontContent = CardContent.UNIQUE_BEGINNING, cardBackContent = CardContent.UNIQUE_ENDING)
        val documents = documents(comparison, options)
        assertEquals("Alpha", documents.card(options.cardFrontContent, 0).text())
        assertEquals("omega.", documents.card(options.cardBackContent, 0).text())
        assertEquals("Test 1:1", documents.card(CardContent.VERSE_REFERENCE, 0).text())
        assertEquals("Alpha omega", documents.card(CardContent.UNIQUE_WORDS, 0).text())
        assertEquals(documents.verse(0).map { it.text }, documents.card(CardContent.VERSE_TEXT, 0).map { it.text })
    }

    @Test fun uniqueWordFlashcardsCreateOneCardPerWordAndSkipEmptyVerses() {
        val comparison = Comparison(listOf(verse(1, "Shared alpha omega."), verse(2, "Shared beta."), verse(3, "Shared shared.")))
        val options = Options(flashcards = true, cardFrontContent = CardContent.UNIQUE_WORDS, cardBackContent = CardContent.VERSE_REFERENCE,
            customPage = true, width = 5.0, height = 3.0)
        val documents = documents(comparison, options)
        assertEquals(listOf(0, 0, 1), documents.flashcards.map { it.verseIndex })
        assertEquals(listOf("alpha", "omega", "beta"), documents.flashcards.mapNotNull { it.focusWord?.text })
        assertEquals(listOf("Test 1:1", "Test 1:1", "Test 1:2"), documents.flashcards.map { documents.card(CardContent.VERSE_REFERENCE, it).text() })
        assertEquals(6, documents.pdfLayout(TestData.measurer).pages.size)
    }

    @Test fun repeatedWordFlashcardsCombineEveryMatchingVerse() {
        val comparison = Comparison(listOf(
            verse(1, "Twice triple solo."), verse(2, "Twice triple."), verse(3, "Triple other."), verse(4, "Common common common common."),
        ))
        var options = Options(cardFrontContent = CardContent.WORDS_USED_TWICE, cardBackContent = CardContent.VERSE_REFERENCE)
        var documents = documents(comparison, options)
        assertEquals(listOf("Twice"), documents.flashcards.mapNotNull { it.focusWord?.text })
        assertEquals(listOf(0, 1), documents.flashcards[0].verseIndices)
        assertEquals("Test 1:1\nTest 1:2", documents.card(CardContent.VERSE_REFERENCE, documents.flashcards[0]).text())

        options = options.copy(cardFrontContent = CardContent.VERSE_TEXT, cardBackContent = CardContent.WORDS_USED_THREE_TIMES)
        documents = documents(comparison, options)
        assertEquals(listOf("triple"), documents.flashcards.mapNotNull { it.focusWord?.text })
        assertEquals(listOf(0, 1, 2), documents.flashcards[0].verseIndices)
        val sections = documents.card(CardContent.VERSE_TEXT, documents.flashcards[0]).text().split("\n\n")
        assertEquals(3, sections.size)
        assertTrue(sections[0].contains("solo."))
        assertTrue(sections[1].contains("Twice"))
        assertTrue(sections[2].contains("other."))
    }

    @Test fun wordLocationReferencesCanBeHidden() {
        val comparison = Comparison(listOf(verse(1, "Three twice alpha."), verse(2, "Three twice beta."), verse(3, "Three gamma.")))
        var documents = documents(comparison)
        assertEquals(3, documents.verse(0).mapNotNull { it.target }.size, "two locations for “three” and one for “twice”")
        assertEquals(3, documents.card(CardContent.VERSE_TEXT, 0).mapNotNull { it.target }.size, "card exports show the same references")
        documents = documents(comparison, Options(showWordReferences = false))
        assertFalse(documents.verse(0).any { it.subscripted })
    }

    @Test fun countMarkersFollowColoredWords() {
        val runs = documents(pair, marked).verse(0)
        assertEquals(listOf("2", "2", "1"), runs.filter { it.superscripted }.map { it.text }, "Shared² words² here¹")
        // Each marker takes its word's color and directly follows it.
        runs.forEachIndexed { i, run ->
            if (run.superscripted) assertTrue(i > 0 && runs[i - 1].color == run.color && !runs[i - 1].small)
        }
    }

    @Test fun noMarkersOrKeyByDefault() {
        val documents = documents(pair)
        assertFalse(documents.verse(0).any { it.superscripted })
        val html = documents.html()
        assertFalse(html.contains("<sup>"))
        assertFalse(html.contains("Key:"))
        assertFalse(documents.rtf().contains("\\super"))
    }

    @Test fun markersAndKeyInHtmlAndRtf() {
        val documents = documents(pair, marked)
        val html = documents.html()
        assertTrue(html.contains("<p class=\"legend\">"))
        assertTrue(html.contains("<sup><span style=\"color:#1559b3\">1</span></sup>"))
        val rtf = documents.rtf()
        assertTrue(rtf.contains("\\super"))
        assertTrue(rtf.contains("Key: "))
        assertTrue(documents.previewBlocks().first().runs.text().startsWith("Key: once1"))
    }

    // Output limit

    @Test fun everyVerseIsComparedButOnlyTheFirstAreShown() {
        val verses = listOf(Verse("John", 1, 1, "alpha beta"), Verse("John", 1, 2, "gamma delta"), Verse("John", 1, 3, "alpha zeta"))
        val comparison = Comparison(verses, outputLimit = 1)
        assertEquals(3, comparison.verses.size)
        assertEquals(0 until 1, comparison.shown)
        assertEquals(2, comparison.counts["alpha"])
        assertEquals(0 until 3, Comparison(verses).shown)
        assertEquals(0 until 3, Comparison(verses, outputLimit = 50).shown)

        val documents = documents(comparison, Options(htmlLinks = true, rtfLinks = true))
        val html = documents.html()
        assertTrue(html.contains("id=\"verse-0\""))
        assertFalse(html.contains("id=\"verse-1\"") || html.contains("id=\"verse-2\""))
        assertFalse(html.contains("gamma") || html.contains("zeta"))
        // The shared word is still colored and refers to the hidden verse, by name only.
        assertTrue(html.contains("John 1:3"))
        assertFalse(html.contains("href=\"#verse-2\""))
        val rtf = documents.rtf()
        assertTrue(rtf.contains("John 1:3") && !rtf.contains("zeta") && !rtf.contains("HYPERLINK \\\\l \"verse2\""))

        val cards = documents(comparison, Options(cardFrontContent = CardContent.WORDS_USED_TWICE))
        assertEquals(listOf("alpha"), cards.flashcards.map { it.focusWord?.key })
        assertEquals(listOf(0), cards.flashcards.first().verseIndices, "the hidden verse isn't on the card")
    }

    // Optional word colors and unique-part underlines

    /** Verse 1's unique beginning is "Alpha beta gamma" and its unique ending "delta eta theta". */
    private val emphasis = Comparison(listOf(
        verse(1, "Alpha beta gamma middle delta eta theta."),
        verse(2, "Alpha beta zeta."),
        verse(3, "Iota eta theta."),
    ))
    private fun emphasisRuns(options: Options = Options()) = documents(emphasis, options).verse(0)
    private fun underlinedWords(runs: List<Run>) = runs.filter { it.underline && it.text != "/ " && it.text != "/" }.map { it.text }
    private fun slashes(runs: List<Run>) = runs.count { it.text.startsWith("/") }

    @Test fun bothUnderlinesAreOnByDefault() {
        val runs = emphasisRuns()
        assertEquals(listOf("Alpha", "beta", "gamma", "delta", "eta", "theta"), underlinedWords(runs))
        assertEquals(2, slashes(runs))
    }

    @Test fun eachUnderlineCanBeTurnedOff() {
        val noBeginning = emphasisRuns(Options(underlineUniqueBeginnings = false))
        assertEquals(listOf("delta", "eta", "theta"), underlinedWords(noBeginning))
        assertEquals(1, slashes(noBeginning))
        val noEnding = emphasisRuns(Options(underlineUniqueEndings = false))
        assertEquals(listOf("Alpha", "beta", "gamma"), underlinedWords(noEnding))
        assertEquals(1, slashes(noEnding))
        val neither = emphasisRuns(Options(underlineUniqueBeginnings = false, underlineUniqueEndings = false))
        assertTrue(underlinedWords(neither).isEmpty())
        assertEquals(0, slashes(neither))
        assertEquals("Alpha beta gamma middle delta eta theta.", neither.filter { !it.subscripted }.text(), "the text itself is unchanged")
    }

    @Test fun uniqueBeginningAndEndingCardsFollowTheOptions() {
        var documents = documents(emphasis)
        assertTrue(documents.card(CardContent.UNIQUE_BEGINNING, 0).any { it.underline })
        assertTrue(documents.card(CardContent.UNIQUE_ENDING, 0).any { it.underline })
        documents = documents(emphasis, Options(underlineUniqueBeginnings = false, underlineUniqueEndings = false))
        assertFalse(documents.card(CardContent.UNIQUE_BEGINNING, 0).any { it.underline })
        assertFalse(documents.card(CardContent.UNIQUE_ENDING, 0).any { it.underline })
    }

    @Test fun wordColorsCanBeTurnedOff() {
        val colored = emphasisRuns()
        assertTrue(colored.any { it.color == RunColor.BLUE } && colored.any { it.color == RunColor.GREEN })
        val documents = documents(emphasis, Options(colorWords = false, countMarkers = true))
        val plain = documents.verse(0)
        assertTrue(plain.all { it.color == RunColor.BLACK || it.color == RunColor.DARK_GRAY }, "cross-references keep their gray")
        assertTrue(plain.any { it.superscripted && it.text == "1" }, "count markers still show the counts")
        assertTrue(documents.legend().all { it.color == RunColor.BLACK })
        assertFalse(documents.legend().text().contains("black"))
        val concordance = Concordance(emphasis)
        assertTrue(concordance.entries.flatMap(documents::concordanceRuns).all { it.color == RunColor.BLACK || it.color == RunColor.DARK_GRAY })
        assertTrue(documents.html().contains("Alpha"))
    }

    // Comparing phrases

    @Test fun phrasesUsedFourTimesAreColoredWithReferences() {
        val documents = documents(repeated(4), marked)
        val runs = documents.verse(0)
        assertEquals(RunColor.PURPLE, runs.first { it.text == "Alpha" }.color)
        assertEquals(listOf("4"), runs.filter { it.superscripted }.map { it.text })
        assertEquals(listOf(1, 2, 3), runs.mapNotNull { it.target })
        assertTrue(documents.legend().any { it.text == "four times" })
    }

    @Test fun phraseColoringStopsAtFive() {
        val runs = documents(repeated(5), marked).verse(0)
        assertEquals(RunColor.BLACK, runs.first { it.text == "Alpha" }.color)
        assertFalse(runs.any { it.superscripted })
        assertTrue(runs.mapNotNull { it.target }.isEmpty())
    }

    /** Word comparisons still stop at four. */
    @Test fun wordsUsedFourTimesStayBlack() {
        val comparison = Comparison((1..4).map { verse(it, "Alpha own$it.") })
        assertEquals(RunColor.BLACK, documents(comparison).verse(0).first { it.text == "Alpha" }.color)
    }

    @Test fun sharedRunsAreColoredWithOneReferenceAndMarker() {
        val documents = documents(Comparison(phraseVerses, unit = ComparisonUnit.LongestPhrases()), marked)
        val runs = documents.verse(0)
        val words = runs.filter { !it.subscripted && !it.superscripted && it.text.any(Char::isLetter) }
        assertEquals(listOf(RunColor.GREEN, RunColor.GREEN, RunColor.GREEN, RunColor.BLACK, RunColor.GREEN, RunColor.GREEN), words.map { it.color }, "unshared words aren't colored")
        assertEquals(listOf(1, 2), runs.mapNotNull { it.target }, "one reference after each run")
        assertEquals(listOf("2", "2"), runs.filter { it.superscripted }.map { it.text }, "one marker after each run; unshared text is unmarked")
        assertEquals("Key (phrases): ", documents.legend().first().text)
        assertFalse(documents.legend().any { it.text == "once" }, "no color for unshared phrases")
    }

    // Switching single colors off

    private fun colors(options: Options): List<RunColor?> {
        val runs = documents(counted, options).verse(0)
        return listOf("Alpha", "beta", "gamma").map { word -> runs.firstOrNull { it.text == word }?.color }
    }

    @Test fun allColorsAreOnByDefault() {
        assertEquals(listOf(RunColor.BLUE, RunColor.GREEN, RunColor.RED), colors(Options()))
    }

    @Test fun eachColorCanBeSwitchedOffAlone() {
        assertEquals(listOf(RunColor.BLACK, RunColor.GREEN, RunColor.RED), colors(Options(colorOnce = false)))
        assertEquals(listOf(RunColor.BLUE, RunColor.BLACK, RunColor.RED), colors(Options(colorTwice = false)))
        assertEquals(listOf(RunColor.BLUE, RunColor.GREEN, RunColor.BLACK), colors(Options(colorThreeTimes = false)))
    }

    @Test fun markersAndReferencesStayWhenAColorIsOff() {
        val documents = documents(counted, Options(countMarkers = true, colorTwice = false, referencesOnlyForColoredWords = false))
        val runs = documents.verse(0)
        assertTrue(runs.any { it.superscripted && it.text == "2" })
        assertTrue(runs.any { it.target == 1 }, "beta still lists the other verse")
        assertEquals(RunColor.BLACK, documents.legend().first { it.text == "twice" }.color)
    }

    @Test fun referencesFollowTheColorsByDefault() {
        // "beta" (twice) loses its reference; "gamma" (three times) keeps its two.
        assertEquals(listOf(1, 2), documents(counted, Options(colorTwice = false)).verse(0).mapNotNull { it.target })
        assertTrue(documents(counted, Options(colorTwice = false, colorWords = false)).verse(0).all { it.target == null }, "no colors, no references")
    }

    @Test fun fourTimesPhraseColorCanBeSwitchedOff() {
        assertEquals(RunColor.BLACK, documents(repeated(4), Options(colorFourTimes = false)).verse(0).first { it.text == "Alpha" }.color)
    }

    // Phrase colors fall back when one is switched off

    /** The whole phrase occurs twice; "the LORD" also occurs in a third verse. */
    private val longest = Comparison(listOf(
        verse(1, "And the LORD said."), verse(2, "And the LORD said."), verse(3, "Praise the LORD."),
    ), unit = ComparisonUnit.LongestPhrases())

    private fun phraseColors(comparison: Comparison, options: Options = Options()): List<RunColor?> {
        val runs = documents(comparison, options).verse(0)
        return listOf("And", "the", "LORD", "said").map { word -> runs.firstOrNull { it.text == word }?.color }
    }

    @Test fun longestPhrasesFallBackToAShorterColoredRun() {
        assertEquals(List(4) { RunColor.GREEN }, phraseColors(longest), "the longest run wins when its color is on")
        assertEquals(listOf(RunColor.BLACK, RunColor.RED, RunColor.RED, RunColor.BLACK), phraseColors(longest, Options(colorTwice = false)),
            "with twice off, “the LORD” shows as its three-times run")
    }

    @Test fun noColorOnMeansBlack() {
        assertEquals(List(4) { RunColor.BLACK }, phraseColors(longest, Options(colorTwice = false, colorThreeTimes = false)))
    }

    @Test fun shorterSharedRunsAreIgnored() {
        val verses = longest.verses.map { it.verse }
        // "And the LORD said" (4 words, twice) and "the LORD" (2 words, three times).
        val atLeastTwo = Comparison(verses, unit = ComparisonUnit.LongestPhrases(2))
        assertEquals(listOf(1, 3, 3), atLeastTwo.phraseMarks[2].map { it.count }, "“the LORD” counts with the default minimum")
        val atLeastThree = Comparison(verses, unit = ComparisonUnit.LongestPhrases(3))
        assertEquals(listOf(2, 2, 2, 2), atLeastThree.phraseMarks[0].map { it.count }, "the four-word phrase still counts")
        assertTrue(atLeastThree.phraseMarks[2].all { it == PhraseMark.unshared }, "“the LORD” is too short to count")
        // With "the LORD" ignored there's no shorter phrase to fall back on.
        assertTrue(documents(atLeastThree, Options(colorTwice = false)).verse(0).filter { it.text == "LORD" }.all { it.color == RunColor.BLACK })
        val atLeastFive = Comparison(verses, unit = ComparisonUnit.LongestPhrases(5))
        assertTrue(atLeastFive.phraseMarks.all { row -> row.all { it == PhraseMark.unshared } })
    }

    // Highlighting instead of coloring

    private val highlighted = Options(colorStyle = ColorStyle.HIGHLIGHT)

    @Test fun textColorIsTheDefault() {
        assertEquals(ColorStyle.TEXT, Options().colorStyle)
        assertFalse(documents(counted).html().contains("background-color"))
    }

    @Test fun htmlHighlightsBehindBlackText() {
        val html = documents(counted, highlighted).html()
        assertTrue(html.contains("color:#000000;background-color:#a6d3ff\"><u>Alpha"), "once: blue highlight, black text")
        assertTrue(html.contains("background-color:#b6eba5\">beta"), "twice: green highlight")
        assertTrue(html.contains("background-color:#ffb3cb\">gamma"), "three times: pink highlight")
    }

    @Test fun rtfHighlights() {
        val documents = documents(counted, highlighted)
        val rtf = documents.rtf()
        assertTrue(rtf.contains("\\red166\\green211\\blue255;"), "the highlight is in the color table")
        assertTrue(rtf.contains("\\chcbpat") && rtf.contains("\\cb"))
        val alpha = documents.verse(0).first { it.text == "Alpha" }
        assertNotNull(documents.background(alpha))
        assertEquals(RgbColor.black, documents.color(alpha))
    }

    @Test fun switchedOffColorsAreNotHighlighted() {
        assertFalse(documents(counted, highlighted.copy(colorTwice = false)).html().contains("#b6eba5"))
    }

    /** In phrase mode the spaces inside a shared phrase are highlighted with it. */
    @Test fun phraseHighlightsCoverTheSpacesBetweenWords() {
        val comparison = Comparison(phraseVerses, unit = ComparisonUnit.LongestPhrases())
        val runs = documents(comparison, highlighted).verse(0)
        val between = runs[runs.indexOfFirst { it.text == "In" } + 1]
        assertTrue(between.text == " " && between.color == RunColor.GREEN)
        val colored = documents(comparison).verse(0)
        assertEquals(RunColor.BLACK, colored[colored.indexOfFirst { it.text == "In" } + 1].color, "text-color mode leaves spaces alone")
    }

    @Test fun oneOpacityCoversEveryHighlightByDefault() {
        assertFalse(highlighted.separateHighlightOpacities)
        val html = documents(counted, highlighted.copy(highlightOpacity = 0.5, highlightTwiceOpacity = 0.9)).html()
        assertTrue(html.contains("rgba(166,211,255,0.50)") && html.contains("rgba(182,235,165,0.50)") && html.contains("rgba(255,179,203,0.50)"))
    }

    @Test fun highlightOpacityAppliesToEachColor() {
        val documents = documents(counted, highlighted.copy(separateHighlightOpacities = true, highlightTwiceOpacity = 0.5))
        val html = documents.html()
        assertTrue(html.contains("background-color:rgba(182,235,165,0.50)\">beta"), "twice at half strength")
        assertTrue(html.contains("background-color:#a6d3ff"), "once stays solid")
        // RTF can't store transparency, so it gets the color blended with white: 182 → 218.5, 235 → 245, 165 → 210.
        val rtf = documents.rtf()
        assertTrue(rtf.contains("\\red219\\green245\\blue210;") || rtf.contains("\\red218\\green245\\blue210;"))
        val beta = documents.verse(0).first { it.text == "beta" }
        assertEquals(0.5, documents.background(beta)!!.alpha, 0.01)
    }

    @Test fun outOfRangeOpacityIsClamped() {
        assertTrue(documents(counted, highlighted.copy(highlightOpacity = -3.0)).html().contains("rgba(166,211,255,0.10)"))
    }

    // Word lists

    private val john = Comparison(listOf(
        Verse("John", 3, 16, "For God so loved the world, that he gave."),
        Verse("John", 3, 17, "For God sent not his Son."),
    ))
    private val yellow = RgbColor(1.0, 236 / 255.0, 105 / 255.0)
    private val aqua = RgbColor(140 / 255.0, 226 / 255.0, 222 / 255.0)

    @Test fun entriesComeFromLinesCommasAndTabs() {
        assertEquals(listOf("God", "loved", "world", "Son", "The World"), WordList.entries("God\nloved, world;\tSon\n\n  \ngod\nThe World"),
            "blank and repeated entries (ignoring case) are dropped")
        val keys = WordList("x", listOf("God’s", "the world", "LORD,"), yellow).keys
        assertEquals(setOf("god's", "lord"), keys.words)
        assertEquals(listOf(listOf("the", "world")), keys.phrases)
    }

    @Test fun firstListWinsAndPhrasesCoverTheirSpaces() {
        val first = WordList("First", listOf("God", "the world"), yellow)
        val second = WordList("Second", listOf("loved", "God"), aqua)
        val documents = documents(john, Options(wordLists = listOf(first, second)))
        val (lists, continues) = documents.listMarks(john.verses[0])
        // For God so loved the world that he gave
        assertEquals(listOf(null, 0, null, 1, 0, 0, null, null, null), lists)
        assertEquals(listOf(false, false, false, false, false, true, false, false, false), continues)
        val runs = documents.verse(0)
        assertEquals(0, runs.first { it.text == "God" }.list)
        assertEquals(1, runs.first { it.text == "loved" }.list)
        assertTrue(runs.any { it.text == " " && it.list == 0 }, "the space inside “the world” is highlighted")
    }

    @Test fun disabledAndEmptyListsHighlightNothing() {
        val off = WordList("Off", listOf("God"), yellow, enabled = false)
        assertTrue(documents(john, Options(wordLists = listOf(off))).verse(0).all { it.list == null })
        val empty = WordList("Empty", emptyList(), yellow)
        assertTrue(documents(john, Options(wordLists = listOf(empty))).verse(0).all { it.list == null })
    }

    @Test fun everyFormatHighlightsListedWords() {
        val documents = documents(john, Options(wordLists = listOf(WordList("Names", listOf("God"), yellow, opacity = 0.5))))
        assertTrue(documents.html().contains("background-color:rgba(255,236,105,0.50)\"><u>God"), "half-strength yellow")
        assertTrue(documents.rtf().contains("\\red255\\green246\\blue180;"), "RTF gets the color blended with white")
        assertNotNull(documents.background(documents.verse(0).first { it.text == "God" }))
    }

    /** In highlight mode a word can only have one background; the list's wins over the count's. */
    @Test fun listHighlightWinsOverCountHighlight() {
        val html = documents(john, Options(colorStyle = ColorStyle.HIGHLIGHT, wordLists = listOf(WordList("Names", listOf("God"), yellow)))).html()
        assertTrue(html.contains("background-color:#ffec69\"><u>God"))
        assertFalse(html.contains("#b6eba5\"><u>God"), "not the twice highlight")
    }

    @Test fun flashcardWordsAreHighlightedToo() {
        val documents = documents(john, Options(cardFrontContent = CardContent.WORDS_USED_TWICE, wordLists = listOf(WordList("Names", listOf("God"), yellow))))
        val god = documents.flashcards.first { it.focusWord?.key == "god" }
        assertEquals(0, documents.card(CardContent.WORDS_USED_TWICE, god).first { it.text == "God" }.list)
    }

    @Test fun sharedColorsRenderInEveryList() {
        val a = WordList("A", listOf("God"), yellow)
        val b = WordList("B", listOf("world"), RgbColor(0.0, 0.0, 1.0), sharesColorWith = a.id)
        val html = documents(john, Options(wordLists = listOf(a, b))).html()
        assertTrue(html.split("background-color:#ffec69").size - 1 >= 3, "God twice and world, all in A's yellow")
    }

    @Test fun builtInListsShipWithTheApp() {
        fun list(name: String) = WordList.builtInList(name, java.io.File(TestData.resources, "Word Lists/$name.txt").readText(), yellow)
        for (name in WordList.builtInNames) {
            val list = list(name)
            assertTrue(list.entries.size > 50, "$name: ${list.entries.size} entries")
            assertFalse(list.enabled, "built-in lists start switched off")
        }
        fun contains(name: String, word: String) = word in list(name).keys.words
        assertTrue(contains("Place Names", "jerusalem") && contains("Place Names", "egypt"))
        assertTrue(contains("Names of People", "moses") && contains("Names of People", "abraham"))
        assertTrue(contains("Names of Things", "baal") && contains("Names of Things", "amen"))
        assertTrue(contains("Proper Nouns", "moses") && contains("Proper Nouns", "jerusalem"))
        assertTrue(contains("Nouns", "abomination") && !contains("Nouns", "abideth"))
        assertTrue(contains("Verbs", "abideth"))
    }

    // Phrase flash cards

    /** "In the beginning" is shared by verses 1 and 2, "the Word" by 1 and 3, "Grace and peace" by 4 to 6. */
    private val phraseCardVerses = phraseVerses + listOf(
        verse(4, "Grace and peace be yours."), verse(5, "Grace and peace from above."), verse(6, "Grace and peace abound."),
    )
    private val phraseCardComparison = Comparison(phraseCardVerses, unit = ComparisonUnit.LongestPhrases())

    @Test fun phraseOnTheFrontMakesOneCardPerPhrase() {
        val documents = documents(phraseCardComparison, Options(cardFrontContent = CardContent.PHRASES_USED_TWICE, cardBackContent = CardContent.VERSE_REFERENCE))
        assertEquals(listOf("In the beginning", "the Word"), documents.flashcards.mapNotNull { it.focusPhrase?.text })
        assertEquals(listOf(listOf(0, 1), listOf(0, 2)), documents.flashcards.map { it.verseIndices })
        assertEquals(listOf("In the beginning", "the Word"), documents.flashcards.map { documents.card(CardContent.PHRASES_USED_TWICE, it).text() })
        assertEquals("Test 1:1\nTest 1:3", documents.card(CardContent.VERSE_REFERENCE, documents.flashcards[1]).text())
        assertEquals(RunColor.GREEN, documents.card(CardContent.PHRASES_USED_TWICE, documents.flashcards[0]).first().color)
    }

    @Test fun phraseOnTheBackAndOtherCounts() {
        val options = Options(cardFrontContent = CardContent.VERSE_REFERENCE, cardBackContent = CardContent.PHRASES_USED_THREE_TIMES)
        val documents = documents(phraseCardComparison, options)
        assertEquals(listOf("grace and peace"), documents.flashcards.mapNotNull { it.focusPhrase?.key })
        assertEquals(listOf(3, 4, 5), documents.flashcards[0].verseIndices)
        assertEquals("Grace and peace", documents.card(CardContent.PHRASES_USED_THREE_TIMES, documents.flashcards[0]).text())
        assertEquals("Test 1:4\nTest 1:5\nTest 1:6", documents.card(CardContent.VERSE_REFERENCE, documents.flashcards[0]).text())
        assertTrue(documents(phraseCardComparison, options.copy(cardBackContent = CardContent.PHRASES_USED_FOUR_TIMES)).flashcards.isEmpty())
    }

    @Test fun allSharedPhrasesMakeACardForEveryCount() {
        val documents = documents(phraseCardComparison, Options(cardFrontContent = CardContent.ALL_PHRASES, cardBackContent = CardContent.VERSE_REFERENCE))
        assertEquals(listOf("In the beginning", "the Word", "Grace and peace"), documents.flashcards.mapNotNull { it.focusPhrase?.text })
        assertEquals(listOf(2, 2, 3), documents.flashcards.mapNotNull { it.focusPhrase?.count })
        assertEquals(RunColor.RED, documents.card(CardContent.ALL_PHRASES, documents.flashcards[2]).first().color)
        assertEquals("In the beginning\nthe Word", documents.card(CardContent.ALL_PHRASES, 0).text())
    }

    @Test fun phraseCardsNeedAPhraseComparison() {
        assertTrue(documents(Comparison(phraseCardVerses), Options(cardFrontContent = CardContent.PHRASES_USED_TWICE)).flashcards.isEmpty())
    }

    @Test fun phraseSideOnAVerseCardListsThatVersesPhrases() {
        val documents = documents(phraseCardComparison, Options(cardFrontContent = CardContent.VERSE_TEXT, cardBackContent = CardContent.VERSE_TEXT))
        assertEquals("In the beginning\nthe Word", documents.card(CardContent.PHRASES_USED_TWICE, 0).text())
    }

    @Test fun verseTextAndWholeVerse() {
        val documents = documents(Comparison(listOf(verse(1, "Alpha beta."), verse(2, "Gamma beta."))))
        assertEquals("Verse text", CardContent.VERSE_TEXT.rawValue)
        assertEquals("Whole verse", CardContent.WHOLE_VERSE.rawValue)
        val text = documents.card(CardContent.VERSE_TEXT, 0).text()
        assertTrue(text.contains("Alpha") && !text.contains("Test 1:1"))
        val whole = documents.card(CardContent.WHOLE_VERSE, 0)
        assertTrue(whole.first().text == "Test 1:1" && whole.first().bold)
        assertEquals("Test 1:1 $text", whole.text())
    }

    @Test fun cardVersesCanBeColoredByWords() {
        val comparison = Comparison(listOf(
            Verse("Genesis", 1, 1, "In the beginning God created the heaven and the earth."),
            Verse("John", 1, 1, "In the beginning was the Word, and the Word was with God, and the Word was God."),
        ), unit = ComparisonUnit.LongestPhrases())
        fun color(word: String, runs: List<Run>) = runs.firstOrNull { it.text == word }?.color
        assertEquals(FlashcardVerseColoring.PHRASES, Options().flashcardVerseColoring)
        val byPhrases = documents(comparison, Options(cardBackContent = CardContent.WHOLE_VERSE)).card(CardContent.WHOLE_VERSE, 1)
        assertEquals(RunColor.BLACK, color("with", byPhrases), "unshared words stay black in phrase coloring")
        assertEquals(RunColor.GREEN, color("beginning", byPhrases))

        val documents = documents(comparison, Options(cardBackContent = CardContent.WHOLE_VERSE, flashcardVerseColoring = FlashcardVerseColoring.WORDS))
        val byWords = documents.card(CardContent.WHOLE_VERSE, 1)
        assertEquals(RunColor.BLUE, color("with", byWords), "used once")
        assertEquals(RunColor.RED, color("Word", byWords), "used three times")
        assertEquals("John 1:1", byWords.first().text, "the reference still leads")
        assertEquals(RunColor.BLUE, color("with", documents.card(CardContent.VERSE_TEXT, 1)), "Verse text too")
        assertEquals(RunColor.BLACK, color("with", documents.verse(1)), "the verse exports keep their phrase coloring")
    }

    // Count styles

    private val styled = Options(styleOnce = CountStyle(italic = true), styleTwice = CountStyle(bold = true), styleThreeTimes = CountStyle(underline = true))

    @Test fun countStylesAreOffByDefault() {
        val runs = documents(counted).verse(0)
        assertTrue(runs.all { !it.italic && !it.doubleUnderline })
        assertFalse(runs.first { it.text == "beta" }.bold)
    }

    @Test fun eachCountGetsItsStyle() {
        val runs = documents(counted, styled).verse(0)
        assertTrue(runs.first { it.text == "Alpha" }.italic)
        assertTrue(runs.first { it.text == "beta" }.bold)
        assertTrue(runs.first { it.text == "gamma" }.doubleUnderline)
        assertFalse(runs.first { it.text == "beta" }.italic)
    }

    @Test fun stylesWorkWithColorsOff() {
        val alpha = documents(counted, styled.copy(colorWords = false)).verse(0).first { it.text == "Alpha" }
        assertTrue(alpha.color == RunColor.BLACK && alpha.italic)
    }

    @Test fun everyFormatShowsTheStyles() {
        val documents = documents(counted, styled)
        val html = documents.html()
        assertTrue(html.contains("<em>Alpha</em>") && html.contains("<strong>beta</strong>") && html.contains("underline double"))
        val rtf = documents.rtf()
        assertTrue(rtf.contains("\\i ") && rtf.contains("\\uldb"))
    }

    @Test fun sharedPhrasesAreStyledAcrossTheirSpaces() {
        val runs = documents(Comparison(phraseVerses, unit = ComparisonUnit.LongestPhrases()), Options(styleTwice = CountStyle(underline = true))).verse(0)
        val afterIn = runs[runs.indexOfFirst { it.text == "In" } + 1]
        assertTrue(afterIn.text == " " && afterIn.doubleUnderline, "the space inside “In the beginning”")
    }

    // Shadows and backgrounds

    @Test fun contrastingPicksBlackOrWhite() {
        assertEquals(RgbColor.white, ShadowColorMode.contrasting(RgbColor.black))
        assertEquals(RgbColor.white, ShadowColorMode.contrasting(RgbColor.rgb255(21, 89, 179)), "the default blue")
        assertEquals(RgbColor.black, ShadowColorMode.contrasting(RgbColor.white))
        assertEquals(RgbColor.black, ShadowColorMode.contrasting(RgbColor(1.0, 1.0, 0.0)))
    }

    @Test fun fitRectangles() {
        fun rect(fit: BackgroundFit) = fit.rect(100.0, 50.0, 360.0, 216.0)
        assertEquals(PdfRect(130.0, 83.0, 100.0, 50.0), rect(BackgroundFit.ACTUAL_SIZE))
        assertEquals(PdfRect(0.0, 0.0, 360.0, 216.0), rect(BackgroundFit.STRETCH_TO_FIT))
        assertEquals(PdfRect(0.0, 18.0, 360.0, 180.0), rect(BackgroundFit.SCALE_TO_FIT))
        assertEquals(PdfRect(0.0, 18.0, 360.0, 180.0), rect(BackgroundFit.FIT_WIDTH))
        assertEquals(PdfRect(-36.0, 0.0, 432.0, 216.0), rect(BackgroundFit.FIT_HEIGHT))
    }
}
