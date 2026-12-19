package org.versecomparer.core

import java.io.File
import kotlin.test.*
import org.versecomparer.core.TestData.bible
import org.versecomparer.core.TestData.verse
import org.versecomparer.core.TestData.resources
import org.versecomparer.core.TestData.measurer
import org.versecomparer.core.TestData.text

class StudyTest {
    @Test fun translations() {
        for (translation in Translation.entries) {
            val books = File(resources, translation.folder).listFiles()!!.map { BibleFile(it.name, it.length(), it::readBytes) }
            val loaded = BibleLoader.load(books)
            assertEquals(66, loaded.books.size)
            assertEquals(if (translation == Translation.KJV || translation == Translation.YLT) 31102 else 31086, loaded.verses.size)
            assertTrue(loaded.select(AppDefaults.DEFAULT_INPUT).errors.isEmpty())
            val quiz = File(resources, "Verse Lists/BQ 2027")
            for ((level, expected) in mapOf("Beginner" to 192, "Junior" to 288, "Intermediate" to 429, "Experienced" to 530)) {
                val selected = loaded.select(File(quiz, "$level.txt").readText())
                val label = "$translation $level"
                assertTrue(selected.errors.isEmpty(), "$label: ${selected.errors}")
                assertEquals(0, selected.duplicates, label)
                assertEquals(expected, selected.verses.size, label)
            }
        }
    }

    @Test fun stems() {
        for (group in listOf("love loved loveth lovest loving loves lovedst", "sin sinned sinneth sinning sins",
            "bless blessed blesseth blessing blessings blest", "offer offered offering offerings",
            "carry carried carrieth carrying", "city cities", "die died dieth dying dies", "speak spake spoken speaketh speaking",
            "say said saith sayest", "come came cometh coming", "begin beginning began", "try tried",
            "king kings", "need needs needed", "eye eyes", "house houses", "god gods god's", "man men", "have hath had hast"))
            assertEquals(1, group.split(' ').map(WordForms::stem).distinct().size, group)
    }

    @Test fun formsKeepSpelling() {
        val comparison = Comparison(bible.select("1 John 4:7-8").verses, matching = WordMatching.FORMS)
        assertEquals(5, comparison.counts[WordForms.stem("love")])
        assertEquals("love, loveth", Concordance(comparison).entries.first { it.word.startsWith("love") }.word)
        val docs = Documents(comparison, Options(wordLists = listOf(WordList("Study", listOf("loveth"), RgbColor.white))))
        val row = comparison.verses[1]
        row.words.zip(docs.listMarks(row).first).forEach { (word, list) -> assertEquals(word.form == "loveth", list != null) }
    }

    @Test fun searchAndAdd() {
        val search = BibleSearch(bible)
        assertEquals("Genesis 1:1", search.search("in the beginning", SearchMatch.PHRASE).hits.first().verse.reference)
        assertTrue(search.search("in the beginning", SearchMatch.PHRASE, "NT").hits.any { it.verse.reference == "John 1:1" })
        assertTrue(search.search("speak", scope = "john", forms = true).hits.any { it.verse.reference == "John 1:15" })
        val hit = search.search("lov*", scope = "john").hits.first { it.verse.reference == "John 3:16" }
        assertEquals("loved", hit.verse.text.substring(hit.matched.single()))
        assertEquals("John 3:16\nJohn 3:17–18", bible.appendVerses("John 3:16", bible.select("Jn 3:16-18").verses))
        assertEquals(2, search.search("the", limit = 2).hits.size)
    }

    @Test fun treasury() {
        val treasury = Treasury(File(resources, "TSK/TSK.bin").readBytes())
        val suggestions = treasury.suggestions(bible.select("John 3:16\nRomans 5:8").verses, bible)
        assertEquals(2, suggestions.first().sources.size)
        assertEquals(2, suggestions.first { it.verses.any { v -> v.reference == "1 John 4:10" } }.sources.size)
        assertTrue(treasury.suggestions(bible.select("Gen 1:1").verses, bible).any { it.reference == "John 1:1–3" })
    }

    @Test fun originalLanguage() {
        val strongs = Strongs(File(resources, "Strongs/KJV Strongs.json").readText(), File(resources, "Strongs/Strongs Lexicon.json").readText())
        val c = Comparison(bible.select("John 21:15; John 21:17").verses, matching = WordMatching.STRONGS, strongs = strongs)
        assertEquals(listOf("G25", "G5368"), c.verses.map { it.words.first { w -> w.form == "lovest" }.key })
        assertTrue(strongs.display("G26").contains("ἀγάπη"))
        val charity = Comparison(bible.select("1 Corinthians 13:4; 1 John 4:8").verses, matching = WordMatching.STRONGS, strongs = strongs)
        assertEquals("love, charity (G26 ἀγάπη agápē)", Concordance(charity).entries.first { it.comparisonKey == "G26" }.word)
        val phrases = Comparison(bible.select("1 Thessalonians 5:8; 1 Timothy 2:15").verses, unit = ComparisonUnit.LongestPhrases(), matching = WordMatching.STRONGS, strongs = strongs)
        assertTrue(phrases.wholePhrases.first().any { it.words.count() >= 3 })
    }

    @Test fun notesTitlesAndStyles() {
        val c = Comparison(listOf(verse(1,"Alpha beta gamma."), verse(2,"Alpha beta delta.")), unit = ComparisonUnit.LongestPhrases())
        val o = Options(markPhrases = true, verseNotes = mapOf("Test 1:1" to "<note>\nsecond"), titlePage = true,
            title = "My <title>", phraseMarkers = true, markerLetters = true, countMarkers = true,
            phraseStyleTwo = CountStyle(underline = true, bookends = true), cardFrontContent = CardContent.SHARED)
        assertEquals(o, OptionsJson.decodingWithDefaults(OptionsJson.encode(o)))
        val d = Documents(c, o)
        assertTrue(d.verse(0).any { it.text == "Alpha" && it.fill != null && it.ink != null })
        assertTrue(d.html().contains("&lt;note&gt;<br>second"))
        assertTrue(d.html().contains("My &lt;title&gt;"))
        assertTrue(d.rtf().startsWith("{\\rtf1"))
        assertTrue(d.rtf().contains("\\line second"))
        assertTrue(d.pdfLayout(measurer).text(1).contains("second"))
        assertEquals(2, d.flashcards.size)
        assertTrue(d.back(d.flashcards.last()).any { it.text.contains("<note>") })
        assertFalse(Documents(c, o.copy(includeNotes = false)).html().contains("second"))
        assertTrue(Documents(c, o.copy(useColors = false)).verse(0).all { it.ink == null && it.fill == null })
    }

    @Test fun closingBookendComesBeforePhraseNumber() {
        val comparison = Comparison(listOf(verse(1, "Love is kind."), verse(2, "Love is patient.")), unit = ComparisonUnit.LongestPhrases())
        val o = Options(markPhrases = true, phraseMarkers = true, countMarkers = true, markerLetters = true,
            showWordReferences = false, phraseReferences = false, underlineUniqueBeginnings = false, underlineUniqueEndings = false,
            styleTwice = CountStyle(bookends = true, superscript = "W"), styleOnce = CountStyle(subscript = "1"),
            phraseStyleTwo = CountStyle(bookends = true, opening = "[", closing = "]", superscript = "P"))
        assertEquals("[(Love)WB (is)W]P2 kind1A.", Documents(comparison, o).verse(0).joinToString("") { it.text })
    }

    @Test fun phraseCardOverlapAndIndexChoice() {
        val c = Comparison(listOf(verse(1,"one two three four"), verse(2,"one two three"), verse(3,"two three four")), unit = ComparisonUnit.LongestPhrases())
        val d = Documents(c, Options(markPhrases = false, cardFrontContent = CardContent.SHARED, concordanceOfPhrases = false, concordanceFilter = "four"))
        assertEquals(listOf("one two three", "two three four"), d.flashcards.map { it.focusPhrase?.text })
        assertEquals("four", d.index().entries.single().word)
        assertFalse(d.concordanceCsv().decodeToString().contains("three"))
    }
}
