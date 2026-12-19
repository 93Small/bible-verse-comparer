package org.versecomparer.core

import java.io.File
import kotlinx.serialization.json.*
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class CoreTest {
    @Test fun browserFixtures() {
        val fixtures = Json.parseToJsonElement(File("../../Resources/comparison-fixtures.json").readText()).jsonArray
        fixtures.forEach { item ->
            val obj = item.jsonObject
            val verses = obj.getValue("verses").jsonArray.mapIndexed { i, row ->
                Verse("Test", 1, i + 1, row.jsonObject.getValue("text").jsonPrimitive.content)
            }
            val comparison = Comparison(verses)
            assertEquals(obj.getValue("prefixes").jsonArray.map { it.jsonPrimitive.int }, comparison.verses.map { it.prefix })
            assertEquals(obj.getValue("suffixes").jsonArray.map { it.jsonPrimitive.int }, comparison.verses.map { it.suffix })
            assertEquals(obj.getValue("counts").jsonObject.mapValues { it.value.jsonPrimitive.int }, comparison.counts)
        }
    }

    @Test fun bibleSelectionAndLimits() {
        val bible = TestData.bible
        assertEquals(31102, bible.verses.size)
        assertEquals(66, bible.books.size)
        val selection = bible.select("1. Jn 3:16–17; John 3:17\n• II Kings 2:11\nJohn 3:16")
        assertEquals(listOf("John 3:16", "John 3:17", "2 Kings 2:11"), selection.verses.map { it.reference })
        assertEquals(2, selection.duplicates)
        assertEquals(4, selection.references)
        assertTrue(selection.errors.isEmpty())
        val comparison = Comparison(selection.verses, outputLimit = 1)
        assertEquals(1, comparison.shownCount)
        assertEquals(3, comparison.verses.size)
    }

    @Test fun repeatedPhrasesAndUnicode() {
        assertEquals(listOf("john's", "john's", "3.14"), Comparison.keys("John’s John's 3.14"))
        val comparison = Comparison(listOf(
            Verse("Test", 1, 1, "alpha beta gamma"),
            Verse("Test", 1, 2, "alpha beta delta")
        ), unit = ComparisonUnit.LongestPhrases())
        assertEquals(listOf(2, 2, 1), comparison.phraseMarks[0].map { it.count })
        assertEquals(listOf(1), comparison.phraseMarks[0][0].others)
    }

    @Test fun concordanceCountsOnlyShownVerses() {
        val comparison = Comparison(listOf(
            Verse("Test", 1, 1, "God loved. God loved."),
            Verse("Test", 1, 2, "God loved."),
        ), outputLimit = 1)
        val concordance = Concordance(comparison)
        assertEquals(2, concordance.entries.single { it.word == "god" }.count)
        assertEquals(listOf(Occurrence(0, 2)), concordance.entries.single { it.word == "god" }.verses)
        assertEquals(3, comparison.counts["god"])
    }
}
