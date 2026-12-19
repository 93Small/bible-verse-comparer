package org.versecomparer.app

import android.database.sqlite.SQLiteDatabase
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import android.util.Log
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.util.zip.ZipInputStream
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.BeforeClass
import org.junit.Test
import org.junit.runner.RunWith
import org.versecomparer.core.Bible
import org.versecomparer.core.BibleLoader
import org.versecomparer.core.CardContent
import org.versecomparer.core.Comparison
import org.versecomparer.core.ComparisonUnit
import org.versecomparer.core.Options

/** The Android-only parts of exporting: the bundled assets, PDF drawing, and the Anki SQLite file. */
@RunWith(AndroidJUnit4::class)
class ExportTest {
    companion object {
        private val context get() = InstrumentationRegistry.getInstrumentation().targetContext
        lateinit var bible: Bible

        @BeforeClass @JvmStatic fun loadBible() {
            val start = System.nanoTime()
            bible = BibleFiles.bundled(context)
            Log.i("ExportTest", "Bundled KJV loaded in ${(System.nanoTime() - start) / 1_000_000} ms")
        }
    }

    private val renderer get() = Renderer(context.cacheDir, BackgroundStore(context))
    private val sample get() = Comparison(bible.select("John 3:16-17\nRomans 5:8\n1 John 4:10").verses)

    @Test fun bundledAssetsAreTheWholeKjvAndTheWordLists() {
        assertEquals(31102, bible.verses.size)
        assertEquals(66, bible.books.size)
        for (name in org.versecomparer.core.WordList.builtInNames) {
            val list = BuiltInWordLists.load(context, name, org.versecomparer.core.RgbColor.white)
            assertTrue("$name is bundled", list != null && list.entries.size > 50)
        }
    }

    @Test fun everyBundledSearchIndexMatchesItsBible() {
        for (translation in org.versecomparer.core.Translation.entries) {
            val book = BibleFiles.bundled(context, translation)
            val query = java.io.DataInputStream(context.assets.open("${translation.name}.search").buffered()).use {
                org.versecomparer.core.BibleSearch(book, it)
            }
            val hit = query.search("lov*", scope = "john").hits.first { it.verse.reference == "John 3:16" }
            assertTrue(hit.matched.any { hit.verse.text.substring(it).startsWith("lov", true) })
        }
    }

    @Test fun everyContentAndFormatExports() {
        for (content in ExportContent.entries) {
            for (format in content.formats) {
                val options = Options(flashcards = content == ExportContent.FLASHCARDS, markPhrases = false, verseNotes = mapOf("John 3:16" to "Test note"), flashcardScaling = org.versecomparer.core.FlashcardScaling.BOTH)
                val (bytes, _) = renderer.export(sample, options, content, format, "Test deck")
                assertTrue("${content.label} ${format.label} is empty", bytes.isNotEmpty())
                when (format) {
                    ExportKind.HTML -> assertTrue(bytes.decodeToString().startsWith("<!doctype html>"))
                    ExportKind.RTF -> assertTrue(bytes.decodeToString().startsWith("{\\rtf1"))
                    ExportKind.CSV -> assertTrue(bytes.decodeToString().startsWith("\uFEFFWord,Occurrences"))
                    ExportKind.PNG, ExportKind.SVG -> ZipInputStream(bytes.inputStream()).use { zip ->
                        var pages = 0
                        while (zip.nextEntry != null) {
                            pages++
                            val data = zip.readBytes()
                            if (format == ExportKind.PNG) {
                                val bitmap = android.graphics.BitmapFactory.decodeByteArray(data, 0, data.size)
                                assertEquals(if (options.flashcards) 1500 else 2550, bitmap.width)
                                assertEquals(0, bitmap.getPixel(0, 0))
                                bitmap.recycle()
                            } else {
                                val svg = data.decodeToString()
                                assertTrue(svg.startsWith("<svg") && svg.contains("<path") && svg.endsWith("</svg>"))
                                val parser = android.util.Xml.newPullParser()
                                parser.setInput(svg.reader())
                                while (parser.next() != org.xmlpull.v1.XmlPullParser.END_DOCUMENT) { }
                            }
                        }
                        assertTrue(pages >= 1)
                        if (options.flashcards) assertEquals(8, pages)
                    }
                    ExportKind.PDF -> assertTrue(pageCount(bytes) >= 1)
                    ExportKind.ANKI -> assertEquals(listOf(0x50, 0x4b), bytes.take(2).map { it.toInt() })
                }
            }
        }
    }

    @Test fun flashcardPdfsHaveAFrontAndBackPagePerVerse() {
        val options = Options(flashcards = true, customPage = true, width = 5.0, height = 3.0)
        val (bytes, _) = renderer.export(sample, options, ExportContent.FLASHCARDS, ExportKind.PDF, "")
        assertEquals(8, pageCount(bytes))
    }

    @Test fun ankiPackageHoldsAReadableCollection() {
        val options = Options(cardFrontContent = CardContent.VERSE_REFERENCE, cardBackContent = CardContent.VERSE_TEXT)
        val (bytes, _) = renderer.export(sample, options, ExportContent.FLASHCARDS, ExportKind.ANKI, "Test deck")
        val entries = mutableMapOf<String, ByteArray>()
        ZipInputStream(bytes.inputStream()).use { zip ->
            while (true) {
                val entry = zip.nextEntry ?: break
                entries[entry.name] = zip.readBytes()
            }
        }
        assertEquals(setOf("collection.anki2", "media"), entries.keys)
        val file = File(context.cacheDir, "check.anki2").apply { writeBytes(entries.getValue("collection.anki2")) }
        val db = SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.OPEN_READONLY)
        try {
            fun count(table: String) = db.rawQuery("SELECT count(*) FROM $table", null).use { it.moveToFirst(); it.getInt(0) }
            assertEquals(1, count("col"))
            assertEquals(4, count("notes"))
            assertEquals(4, count("cards"))
            // Values bound as text are stored as integers in integer columns, as Anki expects.
            db.rawQuery("SELECT typeof(id), typeof(mid), sfld FROM notes ORDER BY id LIMIT 1", null).use {
                it.moveToFirst()
                assertEquals("integer", it.getString(0))
                assertEquals("integer", it.getString(1))
                assertEquals("John 3:16", it.getString(2))
            }
            val tables = db.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'", null).use { cursor ->
                buildList { while (cursor.moveToNext()) add(cursor.getString(0)) }
            }
            assertTrue("no Android metadata table: $tables", "android_metadata" !in tables)
        } finally {
            db.close()
            file.delete()
        }
    }

    @Test fun phraseComparisonsExportToo() {
        val comparison = Comparison(bible.select("Gen 1:1\nJn 1:1").verses, unit = ComparisonUnit.LongestPhrases())
        val (bytes, _) = renderer.export(comparison, Options(), ExportContent.CONCORDANCE, ExportKind.CSV, "")
        assertTrue(bytes.decodeToString().startsWith("\uFEFFPhrase,"))
    }

    private fun pageCount(pdf: ByteArray): Int {
        val file = File.createTempFile("check", ".pdf", context.cacheDir).apply { writeBytes(pdf) }
        try {
            ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { descriptor ->
                PdfRenderer(descriptor).use { return it.pageCount }
            }
        } finally {
            file.delete()
        }
    }
}
