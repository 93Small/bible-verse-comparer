package org.versecomparer.core

import java.time.Instant
import java.util.zip.ZipInputStream
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.serialization.json.*

/** Ported from the Swift "Anki export" suite; the SQLite file itself is written by the Android layer. */
class AnkiTest {
    @Test fun zipChecksumMatchesStandardCrc32() {
        assertEquals(0xCBF43926L, Zip.crc32("123456789".toByteArray()))
        assertEquals(0L, Zip.crc32(ByteArray(0)))
    }

    @Test fun zipHasExpectedStructure() {
        val zip = Zip.archive(listOf("collection.anki2" to ByteArray(5000) { 7 }, "media" to "{}".toByteArray()))
        assertContentEquals(byteArrayOf(0x50, 0x4b, 0x03, 0x04), zip.copyOfRange(0, 4), "local file header")
        assertContentEquals(byteArrayOf(0x50, 0x4b, 0x05, 0x06), zip.copyOfRange(zip.size - 22, zip.size - 18), "end of central directory")
        assertTrue(zip.size < 5000, "repetitive data should be compressed")
    }

    @Test fun zipReadsBackWithAStandardReader() {
        val database = ByteArray(5000) { (it % 7).toByte() }
        val zip = Anki.pack(database, Instant.parse("2026-12-08T12:00:00Z"))
        val entries = mutableMapOf<String, ByteArray>()
        ZipInputStream(zip.inputStream()).use { stream ->
            while (true) {
                val entry = stream.nextEntry ?: break
                entries[entry.name] = stream.readBytes()
            }
        }
        assertContentEquals(database, entries["collection.anki2"])
        assertEquals("{}", entries["media"]?.decodeToString())
    }

    @Test fun collectionRowsDescribeEveryCard() {
        val documents = TestData.documents(DocumentsTest.pair, DocumentsTest.linkedOptions)
        val collection = Anki.collection(documents, "Kotlin test", nowMillis = 1_800_000_000_000)
        assertEquals(8, collection.col.size)
        assertEquals("1800000000", collection.col[0])
        val decks = Json.parseToJsonElement(collection.col[5]).jsonObject
        assertEquals("Kotlin test", decks.getValue("1794000002").jsonObject.getValue("name").jsonPrimitive.content)
        val models = Json.parseToJsonElement(collection.col[4]).jsonObject
        assertTrue(models.getValue("1794000001").jsonObject.getValue("css").jsonPrimitive.content.contains(".front{font-size:22.0pt}"))
        assertEquals(2, collection.notes.size)
        assertEquals(2, collection.cards.size)
        val note = collection.notes[0]
        assertEquals("1800000000000", note[0])
        assertEquals(20, note[1].length, "ten SHA-1 bytes in hex")
        assertEquals("1. John 1:1", note[7], "the sort field")
        assertTrue(note[6].contains("\u001f"), "front and back fields")
        assertEquals(listOf("1800000000001", "1800000000001", "1794000002", "0", "1800000000", "2"), collection.cards[1])
        // Stable GUIDs make later exports update the same notes.
        assertEquals(note[1], Anki.collection(documents, "Again", nowMillis = 1).notes[0][1])
    }

    @Test fun largeDeck() {
        val verses = TestData.bible.select("John 3:16-17\nActs 1:1").verses
        val many = Comparison((0 until 96).flatMap { verses }.mapIndexed { i, v -> Verse("Test", 1, i + 1, v.text) })
        assertEquals(288, Anki.collection(TestData.documents(many), "288 verse test").notes.size)
    }
}
