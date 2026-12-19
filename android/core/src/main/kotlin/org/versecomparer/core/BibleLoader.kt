package org.versecomparer.core

import java.util.concurrent.Callable
import java.util.concurrent.ExecutionException
import java.util.concurrent.Executors
import kotlinx.serialization.json.*

/** A named JSON book supplied by an asset or a document provider. */
class BibleFile(val name: String, val size: Long, private val read: () -> ByteArray) {
    constructor(name: String, bytes: ByteArray) : this(name, bytes.size.toLong(), { bytes })
    fun bytes(): ByteArray = read()
}

object BibleLoader {
    const val MAX_BOOK_FILE_SIZE = 32 * 1_048_576
    const val MAX_BOOK_FILE_COUNT = 256
    const val MAX_BIBLE_SIZE = 256 * 1_048_576

    /**
     * Loads every book JSON file (all but Books.json). A chosen folder is untrusted, so file count and
     * sizes are checked from [BibleFile.size] before any file is read into memory.
     */
    fun load(files: List<BibleFile>): Bible {
        val books = files.filter { it.name.substringAfterLast('.', "").equals("json", ignoreCase = true) }
            .sortedBy { it.name }
            .filter { !it.name.equals("Books.json", ignoreCase = true) }
        if (books.size > MAX_BOOK_FILE_COUNT) throw AppFailure("Bible folder contains more than $MAX_BOOK_FILE_COUNT book JSON files.")
        var total = 0L
        for (file in books) {
            if (file.size > MAX_BOOK_FILE_SIZE) {
                throw AppFailure("${file.name}: File is larger than ${MAX_BOOK_FILE_SIZE / 1_048_576} MB, too large for one Bible book.")
            }
            total += file.size
            if (total > MAX_BIBLE_SIZE) throw AppFailure("Bible folder JSON files exceed the ${MAX_BIBLE_SIZE / 1_048_576} MB total limit.")
        }
        // Book files are independent. A small fixed pool cuts load time without decoding every file at once.
        val pool = Executors.newFixedThreadPool(minOf(books.size, 4).coerceAtLeast(1))
        try {
            val parsed = books.map { file -> pool.submit(Callable { parse(file) }) }
            val verses = ArrayList<Verse>()
            for (result in parsed) {
                try {
                    verses.addAll(result.get())
                } catch (e: ExecutionException) {
                    throw e.cause ?: e
                }
            }
            return Bible(verses)
        } finally {
            pool.shutdownNow()
        }
    }

    private fun parse(file: BibleFile): List<Verse> = try {
        val bytes = file.bytes()
        if (bytes.size > MAX_BOOK_FILE_SIZE) throw AppFailure("File is larger than ${MAX_BOOK_FILE_SIZE / 1_048_576} MB, too large for one Bible book.")
        val root = Json.parseToJsonElement(bytes.decodeToString()) as? JsonObject ?: throw AppFailure("Top level must be an object.")
        mutableListOf<Verse>().also { read(root, file.name, it) }
    } catch (e: Exception) {
        throw AppFailure("${file.name}: ${e.message}", e)
    }

    /** Collapses whitespace runs (including no-break and ideographic spaces) to single spaces and trims the ends. */
    fun normalized(text: String): String {
        // Almost every verse is already clean: single ASCII spaces between words, none at the ends.
        var previousSpace = true
        var clean = true
        for (c in text) {
            val space = c == ' '
            if ((space && previousSpace) || (!space && (c.isWhitespace() || Character.isSpaceChar(c) || c == '\u0085'))) { clean = false; break }
            previousSpace = space
        }
        if (clean && (text.isEmpty() || !previousSpace)) return text
        return text.split(whitespace).filter { it.isNotEmpty() }.joinToString(" ")
    }
    private val whitespace = Regex("[\\p{javaWhitespace}\\p{Z}\\u0085]+")

    private fun read(obj: JsonObject, file: String, result: MutableList<Verse>) {
        fun JsonElement?.string(): String? = (this as? JsonPrimitive)?.takeIf { it.isString }?.content
        // Numbers may be written as numbers or strings, and must be positive.
        fun JsonElement?.positive(): Int? = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content?.toIntOrNull()?.takeIf { it > 0 }
        // As in Swift, "book_name" wins when present, even if it isn't a string.
        fun JsonObject.bookName(): String? = (this["book_name"] ?: this["book"]).string()

        val books = obj["books"] as? JsonArray
        if (books != null) {
            books.filterIsInstance<JsonObject>().forEach { read(it, file, result) }
            return
        }
        val chapters = obj["chapters"] as? JsonArray
        val name = obj.bookName()
        if (chapters != null && name != null) {
            chapters.forEach { item ->
                val chapter = item as? JsonObject ?: throw AppFailure("Invalid chapter in $file.")
                val number = chapter["chapter"].positive() ?: throw AppFailure("Invalid chapter in $file.")
                val rows = chapter["verses"] as? JsonArray ?: throw AppFailure("Invalid chapter in $file.")
                rows.forEach { row ->
                    val verse = row as? JsonObject ?: throw AppFailure("Invalid verse in $file.")
                    val v = verse["verse"].positive() ?: throw AppFailure("Invalid verse in $file.")
                    val text = verse["text"].string() ?: throw AppFailure("Invalid verse in $file.")
                    result.add(Verse(name, number, v, normalized(text)))
                }
            }
            return
        }
        val rows = obj["verses"] as? JsonArray ?: throw AppFailure("$file has no supported verse data.")
        rows.forEach { row ->
            val verse = row as? JsonObject ?: throw AppFailure("Invalid verse in $file.")
            val book = verse.bookName() ?: throw AppFailure("Invalid verse in $file.")
            val c = verse["chapter"].positive() ?: throw AppFailure("Invalid verse in $file.")
            val v = verse["verse"].positive() ?: throw AppFailure("Invalid verse in $file.")
            val text = verse["text"].string() ?: throw AppFailure("Invalid verse in $file.")
            result.add(Verse(book, c, v, normalized(text)))
        }
    }
}
