package org.versecomparer.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The compare pipeline and status line of the macOS AppModel. */
class ComparerTest {
    private val bible = TestData.bible

    @Test fun defaultListComparesThreeReferences() {
        val result = Comparer.compare(bible, AppDefaults.DEFAULT_INPUT, null, ComparisonUnit.Words)
        assertNull(result.error)
        assertEquals(listOf("John 3:16", "John 3:17", "Romans 5:8", "1 John 4:10"), result.comparison!!.verses.map { it.verse.reference })
        assertEquals("4 verses compared · 0 duplicates removed", result.status)
    }

    @Test fun limitsCompareTheFirstOrEverything() {
        val input = "Ps 23\nJn 3:16"
        val first = Comparer.compare(bible, input, VerseLimit(4, comparesWholeList = false), ComparisonUnit.Words)
        assertEquals(4, first.comparison!!.verses.size)
        assertEquals("First 4 of 7 verses compared · 0 duplicates removed", first.status)
        val whole = Comparer.compare(bible, input, VerseLimit(4, comparesWholeList = true), ComparisonUnit.Words)
        assertEquals(7, whole.comparison!!.verses.size)
        assertEquals(0 until 4, whole.comparison.shown)
        assertTrue(whole.status.startsWith("First 4 of 7 verses shown · all 7 compared"))
        assertTrue(!TestData.documents(whole.comparison).html().contains("God so loved"), "John 3:16 is compared but not output")
        val larger = Comparer.compare(bible, input, VerseLimit(50, comparesWholeList = false), ComparisonUnit.Words)
        assertEquals(7, larger.comparison!!.verses.size)
    }

    @Test fun phraseModeIsNoted() {
        assertEquals("1 verses compared · longest shared phrases · 1 duplicates removed",
            Comparer.compare(bible, "Jn 3:16\nJohn 3:16", null, CompareBy.LONGEST_PHRASES.unit(2)).status)
        assertTrue(Comparer.compare(bible, "Jn 3:16", null, CompareBy.LONGEST_PHRASES.unit(4)).status.contains("longest shared phrases of 4+ words"))
    }

    @Test fun errorsReplaceTheComparison() {
        val ambiguous = Comparer.compare(bible, "Jud 1:1", null, ComparisonUnit.Words)
        assertNull(ambiguous.comparison)
        assertTrue(ambiguous.error!!.contains("Jude, Judges"))
        assertEquals("Enter at least one verse.", Comparer.compare(bible, "  \n", null, ComparisonUnit.Words).error)
    }

    @Test fun markingSampleHasEveryCount() {
        val comparison = Comparison(bible.select(AppDefaults.SAMPLE_REFERENCES).verses)
        val colors = TestData.documents(comparison).verse(1).map { it.color }.toSet()
        assertTrue(colors.containsAll(listOf(RunColor.BLUE, RunColor.GREEN, RunColor.RED)))
    }
}
