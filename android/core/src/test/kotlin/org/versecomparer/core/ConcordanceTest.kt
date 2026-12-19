package org.versecomparer.core

import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import org.versecomparer.core.TestData.documents
import org.versecomparer.core.TestData.verse

/** Ported from the Swift "Concordance" and "Phrase concordance" suites. */
class ConcordanceTest {
    /** The app's default list: John 3:16–17, Romans 5:8, 1 John 4:10. */
    private val sample = Comparison(TestData.bible.select("John 3:16-17\nRomans 5:8\n1 John 4:10").verses)
    private fun entry(word: String, concordance: Concordance = Concordance(sample)) = concordance.entries.first { it.word == word }

    @Test fun countsEveryWordWithItsVerses() {
        val concordance = Concordance(sample)
        val docs = documents(sample)
        assertEquals(sample.verses.sumOf { it.words.size }, concordance.totalWords)
        assertEquals(sample.counts.size, concordance.entries.size, "one entry per distinct word")
        val loved = entry("loved")
        assertEquals(3, loved.count)
        assertEquals("John 3:16; 1 John 4:10 (×2)", docs.concordanceReferences(loved))
        assertEquals("John 3:16; John 3:17 (×3); 1 John 4:10", docs.concordanceReferences(entry("the")))
    }

    @Test fun entriesAreAlphabeticalIgnoringCase() {
        val words = Concordance(sample).entries.map { it.word }
        assertEquals(words.sortedWith(String.CASE_INSENSITIVE_ORDER), words)
    }

    @Test fun numbersSortByValueAndAccentsAreIgnored() {
        val order = listOf("Psalm 10", "psalm 9", "élan", "elan", "zeal").sortedWith { a, b -> Concordance.compareNatural(a, b).takeIf { it != 0 } ?: a.compareTo(b) }
        assertEquals(listOf("elan", "élan", "psalm 9", "Psalm 10", "zeal"), order)
    }

    /** Proper nouns keep their capitals; words capitalized only at the start of a sentence don't. */
    @Test fun showsWordsAsTheyNormallyAppear() {
        val words = Concordance(sample).entries.map { it.word }.toSet()
        assertTrue("God" in words && "god" !in words)
        assertTrue("for" in words && "For" !in words, "“For” starts three of the verses but is lowercase elsewhere")
        assertTrue("herein" in words, "only ever at the start of a verse, so not a proper noun")
        val custom = Comparison(listOf(verse(1, "And the LORD said. Behold the LORD.")))
        assertEquals(setOf("and", "the", "LORD", "said", "behold"), Concordance(custom).entries.map { it.word }.toSet())
    }

    @Test fun sectionsGroupByFirstLetter() {
        val sections = Concordance(sample).sections
        assertEquals(sections.map { it.title }.sorted(), sections.map { it.title })
        assertTrue(sections.all { section -> section.entries.all { Concordance.sectionTitle(it.word) == section.title } })
        assertEquals("#", Concordance.sectionTitle("3"))
        assertEquals("E", Concordance.sectionTitle("élan"))
    }

    @Test fun csvHasHeaderRowsAndExcelFriendlyEncoding() {
        val data = documents(sample).concordanceCsv()
        assertContentEquals(byteArrayOf(0xEF.toByte(), 0xBB.toByte(), 0xBF.toByte()), data.copyOfRange(0, 3), "UTF-8 byte-order mark")
        val lines = data.decodeToString().drop(1).split("\r\n").filter { it.isNotEmpty() }
        assertEquals("Word,Occurrences,Verses,References", lines.first())
        assertEquals(Concordance(sample).entries.size + 1, lines.size)
        assertTrue("loved,3,2,John 3:16; 1 John 4:10 (×2)" in lines)
    }

    @Test fun csvFieldsAreQuotedAndFormulasNeutralized() {
        assertEquals("plain", Documents.csvField("plain"))
        assertEquals("\"a,b\"", Documents.csvField("a,b"))
        assertEquals("\"say \"\"hi\"\"\"", Documents.csvField("say \"hi\""))
        assertEquals("'=HYPERLINK(1)", Documents.csvField("=HYPERLINK(1)"))
        assertEquals("'+1; -2", Documents.csvField("+1; -2"))
        assertEquals("'@cmd", Documents.csvField("@cmd"))
    }

    @Test fun htmlRtfAndBlocksContainTheEntries() {
        val docs = documents(sample)
        val html = docs.concordanceHtml()
        assertTrue(html.contains("<h1>Concordance</h1>"))
        assertTrue(html.contains("loved</strong>"))
        assertTrue(html.contains("(3): John 3:16; 1 John 4:10 (×2)"))
        assertTrue(docs.concordanceRtf().startsWith("{\\rtf"))
        assertTrue(docs.concordanceRtf().contains("loved"))
        assertTrue(docs.concordanceBlocks().any { block -> block.runs.joinToString("") { it.text } == "loved (3): John 3:16; 1 John 4:10 (×2)" })
    }

    @Test fun concordanceCountsOnlyShownVerses() {
        val verses = listOf(Verse("John", 1, 1, "alpha beta"), Verse("John", 1, 2, "gamma delta"), Verse("John", 1, 3, "alpha zeta"))
        val concordance = Concordance(Comparison(verses, outputLimit = 1))
        assertEquals(1, concordance.verseCount)
        assertEquals(listOf("alpha", "beta"), concordance.entries.map { it.word })
    }

    // Phrase concordance

    private val phraseVerses = listOf(
        verse(1, "In the beginning God created."),
        verse(2, "In the beginning was the Word."),
        verse(3, "So God created man."),
    )

    @Test fun wordComparisonsKeepAWordConcordance() {
        val concordance = Concordance(Comparison(phraseVerses))
        assertFalse(concordance.phrases)
        assertTrue(concordance.entries.any { it.word == "beginning" })
    }

    @Test fun longestSharedPhrasesListEachLongestRun() {
        val concordance = Concordance(Comparison(phraseVerses, unit = ComparisonUnit.LongestPhrases()))
        assertEquals(listOf("God created", "in the beginning"), concordance.entries.map { it.word })
        assertEquals(listOf(0, 1), concordance.entries.first { it.word == "in the beginning" }.verses.map { it.verse })
    }

    @Test fun phraseConcordanceExportsSayPhrases() {
        val documents = documents(Comparison(phraseVerses, unit = ComparisonUnit.LongestPhrases()))
        val html = documents.concordanceHtml()
        assertTrue(html.contains("<h1>Phrase Concordance</h1>"))
        assertTrue(html.contains("in the beginning</strong>"))
        assertTrue(html.contains("color:#18814a"), "shared twice: the twice color")
        val csv = documents.concordanceCsv().decodeToString()
        assertTrue(csv.startsWith("\uFEFFPhrase,Occurrences,Verses,References"))
        assertTrue(csv.contains("in the beginning,2,2,Test 1:1; Test 1:2"))
        assertEquals("Phrase Concordance", documents.concordanceBlocks().first().runs.first().text)
        assertTrue(Concordance(documents.comparison).summary(java.util.Locale.US).startsWith("2 phrases · 4 occurrences"))
    }

    @Test fun theConcordanceUsesTheMinimumToo() {
        val concordance = Concordance(Comparison(phraseVerses, unit = ComparisonUnit.LongestPhrases(3)))
        assertEquals(listOf("in the beginning"), concordance.entries.map { it.word }, "“God created” is only two words")
    }

    @Test fun summaryGroupsThousands() {
        val comparison = Comparison(TestData.bible.select("Psalms 119").verses)
        assertTrue(Concordance(comparison).summary(java.util.Locale.US).matches(Regex("\\d,\\d{3} words · \\d+ different · 176 verses")))
    }
}
