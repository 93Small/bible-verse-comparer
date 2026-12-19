package org.versecomparer.core

import java.io.File
import kotlin.test.*

class StudyFileTest {
    /** Encoded with the Swift app's current StudyFile and PropertyListEncoder. */
    @Test fun readsSwiftStudy() {
        val value = StudyFile.read(javaClass.getResourceAsStream("/swift-study.vstudy")!!.use { it.readBytes() })
        assertEquals("KJV", value.translation)
        assertEquals("Study — αγάπη", value.options.title)
        assertEquals("A note 📖", value.options.verseNotes["John 3:16"])
        assertEquals("α", value.options.styleTwice.superscript)
        assertTrue(value.options.phraseStyleTwo.bookends)
        assertEquals("Love", value.options.wordLists.single().name)
        assertEquals(CardContent.RARE, value.options.cardFrontContent)
    }

    @Test fun studyRoundTrip() {
        val style = CountStyle(bold = true, bookends = true, opening = "[", closing = "]", superscript = "α")
        val options = Options(markPhrases = true, concordanceOfPhrases = false, phraseStyleTwo = style,
            styleTwice = style, verseNotes = mapOf("John 3:16" to "A note 📖"), wordMatching = WordMatching.FORMS,
            wordLists = listOf(WordList("Love", listOf("love", "loved"), RgbColor.white, markers = style.copy(bold = false))),
            title = "Study — αγάπη", titlePage = true, pdfFont = "serif", cardFrontContent = CardContent.RARE,
            cardWordCounts = setOf(2, 3), phraseColorStyle = ColorStyle.TEXT)
        val file = StudyFile("John 3:16", "KJV", null, options, "Verses", "HTML", "Test", false, 10, false, 2, emptyMap())
        val bytes = file.encode()
        val example = File("build/study-test/android.vstudy")
        example.parentFile.mkdirs()
        example.writeBytes(bytes)
        val restored = StudyFile.read(bytes)
        assertEquals(options, restored.options)
        assertEquals(file.references, restored.references)
        assertFailsWith<AppFailure> { StudyFile.read(bytes.copyOf(80)) }
        assertFailsWith<AppFailure> { StudyFile.read(ByteArray(60)) }
    }
}
