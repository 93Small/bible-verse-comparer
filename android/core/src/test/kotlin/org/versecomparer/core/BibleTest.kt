package org.versecomparer.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue
import org.versecomparer.core.TestData.bible

/** Ported from the Swift "Bible loading and reference lookup" suite. */
class BibleTest {
    @Test fun loadsWholeBible() {
        assertEquals(31102, bible.verses.size)
        assertEquals(66, bible.books.size)
    }

    @Test fun selectionPreservesOrderAndRemovesDuplicates() {
        val selection = bible.select("John 3:16-17\nActs 1:1\nJohn 3:16")
        assertTrue(selection.errors.isEmpty())
        assertEquals(listOf("John 3:16", "John 3:17", "Acts 1:1"), selection.verses.map { it.reference })
        assertEquals(1, selection.duplicates)
    }

    @Test fun mixedReferenceSyntaxKeepsOrderAndCountsDuplicates() {
        val selection = bible.select("1. Jn 3:16–17; John 3:17\n• II Kings 2:11\nJohn 3:16")
        assertEquals(listOf("John 3:16", "John 3:17", "2 Kings 2:11"), selection.verses.map { it.reference })
        assertTrue(selection.errors.isEmpty())
        assertEquals(4, selection.references)
        assertEquals(2, selection.duplicates)
    }

    @Test fun invalidReferencesDoNotDiscardValidSelections() {
        val selection = bible.select("John 3:16; Jud 1:1\nJohn 3:16-999\nActs 1:1")
        assertEquals(listOf("John 3:16", "Acts 1:1"), selection.verses.map { it.reference })
        assertEquals(4, selection.references)
        assertEquals(2, selection.errors.size)
        assertTrue(selection.errors[0].contains("Line 1:"))
        assertTrue(selection.errors[1].contains("Line 2:"))
    }

    @Test fun rejectsInvalidEndpoint() {
        assertTrue(bible.select("John 3:16-999").errors.isNotEmpty())
    }

    @Test fun crossChapterRange() {
        assertEquals(listOf("John 3:36", "John 4:1", "John 4:2"), bible.select("John 3:36-4:2").verses.map { it.reference })
    }

    @Test fun wholeChapter() {
        assertEquals(176, bible.select("Psalms 119").verses.size)
    }

    /** Regression: a chapter of Int.max used to overflow and crash the app. */
    @Test fun hugeChapterNumbersReportAnError() {
        for (input in listOf("John 9223372036854775807", "John 9223372036854775807:1", "John 99999999999999999999999")) {
            val selection = bible.select(input)
            assertTrue(selection.verses.isEmpty(), input)
            assertTrue(selection.errors.isNotEmpty(), input)
        }
    }

    @Test fun resolvesBookAbbreviations() {
        val cases = listOf(
            "John" to "john", "Jn" to "john", "Psalm" to "psalms", "Ps" to "psalms", "Ps." to "psalms",
            "Rom" to "romans", "1 Cor" to "1corinthians", "I Corinthians" to "1corinthians", "II Kings" to "2kings",
            "First John" to "1john", "1st Jn" to "1john", "3rd John" to "3john", "Song of Songs" to "songofsolomon",
            "Phil" to "philippians", "Philem" to "philemon", "Revelations" to "revelation", "Is" to "isaiah",
            "Judg" to "judges", "Jude" to "jude", "Mt" to "matthew", "Jas" to "james",
        )
        for ((typed, key) in cases) assertEquals(BookMatch.Found(key), bible.resolveBook(typed), typed)
    }

    @Test fun ambiguousAbbreviationListsTheCandidates() {
        assertEquals(BookMatch.Ambiguous(listOf("Job", "Joel", "John", "Jonah", "Joshua")), bible.resolveBook("Jo"))
        val errors = bible.select("Jud 1:1").errors
        assertEquals(1, errors.size)
        assertTrue(errors[0].contains("Jude, Judges"))
    }

    @Test fun unknownBookIsNotFound() {
        assertEquals(BookMatch.Missing, bible.resolveBook("Hezekiah"))
        assertTrue(bible.select("Hezekiah 1:1").errors.first().contains("book not found"))
    }

    @Test fun whitespaceIsNormalized() {
        val cases = listOf(
            "In the beginning" to "In the beginning",
            "  In  the\tbeginning\n" to "In the beginning",
            "God’s word" to "God’s word",
            "non\u00A0breaking" to "non breaking",
            "ideographic\u3000space" to "ideographic space",
            "" to "",
        )
        for ((raw, expected) in cases) assertEquals(expected, BibleLoader.normalized(raw))
    }

    /** A chosen folder is untrusted: an oversized "book" is refused before it is read into memory. */
    @Test fun oversizedBookFileIsRefused() {
        val file = BibleFile("Jude.json", BibleLoader.MAX_BOOK_FILE_SIZE + 1_048_576L) { error("must not be read") }
        val error = assertFailsWith<AppFailure> { BibleLoader.load(listOf(file)) }
        assertTrue(error.message!!.contains("Jude.json") && error.message!!.contains("too large"))
    }

    @Test fun tooManyBookFilesAreRefused() {
        val files = (0..256).map { BibleFile("Book$it.json", "{}".toByteArray()) }
        val error = assertFailsWith<AppFailure> { BibleLoader.load(files) }
        assertTrue(error.message!!.contains("more than 256"))
    }

    @Test fun excessiveAggregateBookSizeIsRefused() {
        val count = BibleLoader.MAX_BIBLE_SIZE / BibleLoader.MAX_BOOK_FILE_SIZE + 1
        val files = (0 until count).map { BibleFile("Book$it.json", BibleLoader.MAX_BOOK_FILE_SIZE.toLong()) { error("must not be read") } }
        val error = assertFailsWith<AppFailure> { BibleLoader.load(files) }
        assertTrue(error.message!!.contains("total limit"))
    }

    @Test fun abbreviationsWorkInReferences() {
        val selection = bible.select("Ps 23:1\nJn 3:16\nII Kings 2:11")
        assertTrue(selection.errors.isEmpty())
        assertEquals(listOf("Psalms 23:1", "John 3:16", "2 Kings 2:11"), selection.verses.map { it.reference })
    }

    @Test fun everySupportedJsonShapeLoads() {
        val nested = """{"books":[{"book_name":"Jude","chapters":[{"chapter":"1","verses":[{"verse":1,"text":"Jude, the  servant."}]}]}]}"""
        val flat = """{"verses":[{"book":"Obadiah","chapter":1,"verse":"2","text":"Behold."}]}"""
        val bible = BibleLoader.load(listOf(BibleFile("A.json", nested.toByteArray()), BibleFile("B.json", flat.toByteArray()), BibleFile("Books.json", "[]".toByteArray())))
        assertEquals(listOf("Jude 1:1", "Obadiah 1:2"), bible.verses.map { it.reference })
        assertEquals("Jude, the servant.", bible.verses[0].text)
    }

    @Test fun malformedDataIsRejectedNamingTheFile() {
        fun failure(json: String) = assertFailsWith<AppFailure> { BibleLoader.load(listOf(BibleFile("Bad.json", json.toByteArray()))) }.message!!
        assertTrue(failure("[]").contains("Top level must be an object"))
        assertTrue(failure("""{"verses":[{"book":"X","chapter":0,"verse":1,"text":"t"}]}""").contains("Invalid verse in Bad.json"))
        assertTrue(failure("""{"book":"X","chapters":[{"chapter":1,"verses":[{"verse":1}]}]}""").contains("Invalid verse"))
        assertTrue(failure("""{"other":1}""").contains("no supported verse data"))
        assertTrue(failure("not json").startsWith("Bad.json: "))
        val duplicate = """{"verses":[{"book":"X","chapter":1,"verse":1,"text":"a"},{"book":"X","chapter":1,"verse":1,"text":"b"}]}"""
        assertTrue(failure(duplicate).contains("Duplicate verse: X 1:1"))
    }
}
