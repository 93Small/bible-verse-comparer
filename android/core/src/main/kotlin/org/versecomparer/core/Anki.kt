package org.versecomparer.core

import java.io.ByteArrayOutputStream
import java.security.MessageDigest
import java.time.Instant
import java.time.ZoneId
import java.util.zip.Deflater
import kotlinx.serialization.json.*

/**
 * Anki .apkg export. The core builds every row of the collection; the platform writes them to an SQLite
 * file (on Android, `SQLiteDatabase`: run [SCHEMA] statements, then the inserts in one transaction, with
 * `PRAGMA journal_mode=DELETE`), and [pack] zips that file into the package.
 */
object Anki {
    /** The collection tables and indexes, one statement each. */
    val SCHEMA = listOf(
        "CREATE TABLE col(id integer primary key,crt integer not null,mod integer not null,scm integer not null,ver integer not null,dty integer not null,usn integer not null,ls integer not null,conf text not null,models text not null,decks text not null,dconf text not null,tags text not null)",
        "CREATE TABLE notes(id integer primary key,guid text not null,mid integer not null,mod integer not null,usn integer not null,tags text not null,flds text not null,sfld integer not null,csum integer not null,flags integer not null,data text not null)",
        "CREATE TABLE cards(id integer primary key,nid integer not null,did integer not null,ord integer not null,mod integer not null,usn integer not null,type integer not null,queue integer not null,due integer not null,ivl integer not null,factor integer not null,reps integer not null,lapses integer not null,left integer not null,odue integer not null,odid integer not null,flags integer not null,data text not null)",
        "CREATE TABLE revlog(id integer primary key,cid integer not null,usn integer not null,ease integer not null,ivl integer not null,lastIvl integer not null,factor integer not null,time integer not null,type integer not null)",
        "CREATE TABLE graves(usn integer not null,oid integer not null,type integer not null)",
        "CREATE INDEX ix_notes_usn ON notes(usn)",
        "CREATE INDEX ix_cards_usn ON cards(usn)",
        "CREATE INDEX ix_revlog_usn ON revlog(usn)",
        "CREATE INDEX ix_cards_nid ON cards(nid)",
        "CREATE INDEX ix_cards_sched ON cards(did,queue,due)",
        "CREATE INDEX ix_revlog_cid ON revlog(cid)",
        "CREATE INDEX ix_notes_csum ON notes(csum)",
    )
    const val INSERT_COL = "INSERT INTO col VALUES(1,?,?,?,11,0,-1,0,?,?,?,?,?)"
    const val INSERT_NOTE = "INSERT INTO notes VALUES(?,?,?,?,?,?,?,?,?,0,'')"
    const val INSERT_CARD = "INSERT INTO cards VALUES(?,?,?,?,?,-1,0,0,?,0,0,0,0,0,0,0,0,'')"
    private const val MODEL_ID = 1794000001L
    private const val DECK_ID = 1794000002L

    /** Every value bound to [INSERT_COL], and to [INSERT_NOTE] and [INSERT_CARD] per card, all as text. */
    class Collection(val col: List<String>, val notes: List<List<String>>, val cards: List<List<String>>)

    fun cardCss(options: Options) =
        ".card{font-family:Georgia;line-height:1.65;text-align:left;color:black;background:white}.front{font-size:${options.ankiFrontSize}pt}.back{font-size:${options.ankiBackSize}pt}sub{font-size:58%}"

    fun collection(documents: Documents, deckName: String, nowMillis: Long = System.currentTimeMillis()): Collection {
        val now = nowMillis / 1000
        val fields = listOf("Front", "Back").mapIndexed { i, name ->
            mapOf("name" to name, "ord" to i, "sticky" to false, "rtl" to false, "font" to "Arial", "size" to 20)
        }
        val model = mapOf(
            "id" to MODEL_ID, "name" to "KJV Compared Verse (Swift)", "type" to 0, "mod" to now, "usn" to -1, "sortf" to 0, "did" to DECK_ID,
            "flds" to fields,
            "tmpls" to listOf(mapOf("name" to "Reference to verse", "ord" to 0, "qfmt" to "<div class=front>{{Front}}</div>",
                "afmt" to "{{FrontSide}}<hr id=answer><div class=back>{{Back}}</div>", "bqfmt" to "", "bafmt" to "", "did" to null)),
            "css" to cardCss(documents.options), "req" to listOf(listOf(0, "all", listOf(0))), "latexPre" to "", "latexPost" to "", "tags" to emptyList<Any>(),
        )
        fun deck(id: Long, name: String) = mapOf(
            "id" to id, "name" to name, "mod" to now, "usn" to -1, "desc" to "", "dyn" to 0, "collapsed" to false, "browserCollapsed" to false,
            "conf" to 1, "extendNew" to 0, "extendRev" to 0, "newToday" to listOf(0, 0), "revToday" to listOf(0, 0),
            "lrnToday" to listOf(0, 0), "timeToday" to listOf(0, 0),
        )
        val conf = mapOf(
            "activeDecks" to listOf(DECK_ID), "curDeck" to DECK_ID, "newSpread" to 0, "collapseTime" to 1200, "timeLim" to 0,
            "estTimes" to true, "dueCounts" to true, "curModel" to MODEL_ID, "nextPos" to documents.flashcards.size + 1,
            "sortType" to "noteFld", "sortBackwards" to false, "addToCur" to true,
        )
        val config = mapOf(
            "id" to 1, "name" to "Default", "mod" to now, "usn" to 0, "maxTaken" to 60, "autoplay" to true, "timer" to 0, "replayq" to true,
            "new" to mapOf("delays" to listOf(1, 10), "ints" to listOf(1, 4, 0), "initialFactor" to 2500, "order" to 1, "perDay" to 20, "bury" to false, "separate" to true),
            "rev" to mapOf("perDay" to 200, "ease4" to 1.3, "fuzz" to 0.05, "ivlFct" to 1, "maxIvl" to 36500, "bury" to false, "minSpace" to 1),
            "lapse" to mapOf("delays" to listOf(10), "mult" to 0, "minInt" to 1, "leechFails" to 8, "leechAction" to 0),
        )
        val col = listOf(
            now.toString(), nowMillis.toString(), nowMillis.toString(), json(conf), json(mapOf(MODEL_ID.toString() to model)),
            json(mapOf("1" to deck(1, "Default"), DECK_ID.toString() to deck(DECK_ID, deckName))), json(mapOf("1" to config)), "{}",
        )
        val notes = mutableListOf<List<String>>()
        val cards = mutableListOf<List<String>>()
        val options = documents.options
        documents.flashcards.forEachIndexed { position, flashcard ->
            val reference = documents.reference(flashcard.verseIndex)
            val front = documents.htmlRuns(documents.card(options.cardFrontContent, flashcard, numbered = true), links = false)
            val back = documents.htmlRuns(documents.back(flashcard), links = false)
            val wordSuffix = (flashcard.focusWord?.text ?: flashcard.focusPhrase?.text)?.let { " — $it" } ?: ""
            val sortField = if (flashcard.number == 0) "0. ${documents.title}" else (if (options.numberVerses) "${flashcard.number}. " else "") + reference + wordSuffix
            val checksum = sha1(sortField).take(4).fold(0L) { sum, byte -> (sum shl 8) or (byte.toLong() and 0xFF) }
            // Stable GUIDs make later exports update the same scripture note.
            val guidSuffix = if (flashcard.number == 0) ":title" else (flashcard.focusWord?.key ?: flashcard.focusPhrase?.let { "phrase:${it.key}" })?.let { ":$it" } ?: ""
            val guid = sha1(if (flashcard.number == 0) "KJV-Swift:title card" else "KJV-Swift:$reference$guidSuffix").take(10).joinToString("") { "%02x".format(it.toInt() and 0xFF) }
            val id = (nowMillis + position).toString()
            notes += listOf(id, guid, MODEL_ID.toString(), now.toString(), "-1", " KJV VerseComparer ", front + "\u001f" + back, sortField, checksum.toString())
            cards += listOf(id, id, DECK_ID.toString(), "0", now.toString(), (position + 1).toString())
        }
        return Collection(col, notes, cards)
    }

    /** The .apkg package: the collection database and an empty media map. */
    fun pack(collectionDatabase: ByteArray, date: Instant = Instant.now()): ByteArray =
        Zip.archive(listOf("collection.anki2" to collectionDatabase, "media" to "{}".toByteArray()), date)

    private fun sha1(text: String): ByteArray = MessageDigest.getInstance("SHA-1").digest(text.toByteArray(Charsets.UTF_8))

    /** Compact JSON with sorted keys, as JSONSerialization writes it with `.sortedKeys`. */
    private fun json(value: Any?): String = element(value).toString()
    private fun element(value: Any?): JsonElement = when (value) {
        null -> JsonNull
        is String -> JsonPrimitive(value)
        is Boolean -> JsonPrimitive(value)
        is Number -> JsonPrimitive(value)
        is Map<*, *> -> JsonObject(value.entries.sortedBy { it.key.toString() }.associate { it.key.toString() to element(it.value) })
        is List<*> -> JsonArray(value.map(::element))
        else -> error("Unsupported JSON value $value")
    }
}

/** Minimal in-memory ZIP writer for .apkg packages. Entries are DEFLATE-compressed when that makes them smaller. */
object Zip {
    fun archive(entries: List<Pair<String, ByteArray>>, date: Instant = Instant.now()): ByteArray {
        val output = ByteArrayOutputStream()
        val directory = ByteArrayOutputStream()
        val (time, day) = dosDateTime(date)
        for ((name, data) in entries) {
            val nameBytes = name.toByteArray(Charsets.UTF_8)
            if (data.size.toLong() >= 0xFFFFFFFFL) throw AppFailure("Anki package entry is too large.")
            val deflated = deflate(data)
            val compress = deflated.size < data.size
            val body = if (compress) deflated else data
            val offset = output.size()
            val crc = crc32(data)
            fun header(signature: Int, central: Boolean): ByteArray {
                val h = ByteArrayOutputStream()
                h.le32(signature)
                if (central) h.le16(20)            // version made by
                h.le16(20)                          // version needed to extract
                h.le16(0x0800)                      // flags: UTF-8 names
                h.le16(if (compress) 8 else 0)      // method: deflate or stored
                h.le16(time); h.le16(day)
                h.le32(crc.toInt()); h.le32(body.size); h.le32(data.size)
                h.le16(nameBytes.size); h.le16(0)   // extra field length
                if (central) {
                    h.le16(0); h.le16(0)            // comment length, disk number
                    h.le16(0); h.le32(0)            // internal, external attributes
                    h.le32(offset)
                }
                h.write(nameBytes)
                return h.toByteArray()
            }
            output.write(header(0x04034b50, central = false))
            output.write(body)
            directory.write(header(0x02014b50, central = true))
        }
        // Classic ZIP stores sizes and offsets in 32 bits; fail cleanly rather than wrap past 2 GB.
        if (output.size().toLong() + directory.size() >= Int.MAX_VALUE || entries.size > 0xFFFF) throw AppFailure("Anki package is too large.")
        val directoryOffset = output.size()
        output.write(directory.toByteArray())
        output.le32(0x06054b50); output.le16(0); output.le16(0)
        output.le16(entries.size); output.le16(entries.size)
        output.le32(directory.size()); output.le32(directoryOffset); output.le16(0)
        return output.toByteArray()
    }

    /** Raw DEFLATE (no zlib header), which is what ZIP method 8 expects. */
    private fun deflate(data: ByteArray): ByteArray {
        val deflater = Deflater(Deflater.DEFAULT_COMPRESSION, true)
        try {
            deflater.setInput(data)
            deflater.finish()
            val out = ByteArrayOutputStream()
            val buffer = ByteArray(65_536)
            while (!deflater.finished()) out.write(buffer, 0, deflater.deflate(buffer))
            return out.toByteArray()
        } finally {
            deflater.end()
        }
    }

    private val crcTable = LongArray(256) { n ->
        var c = n.toLong()
        repeat(8) { c = if (c and 1L == 1L) 0xEDB88320L xor (c ushr 1) else c ushr 1 }
        c
    }

    fun crc32(data: ByteArray): Long {
        var crc = 0xFFFFFFFFL
        for (byte in data) crc = crcTable[((crc xor byte.toLong()) and 0xFF).toInt()] xor (crc ushr 8)
        return crc xor 0xFFFFFFFFL
    }

    private fun dosDateTime(date: Instant): Pair<Int, Int> {
        val c = date.atZone(ZoneId.systemDefault())
        val year = maxOf(1980, c.year)
        val time = (c.hour shl 11) or (c.minute shl 5) or (c.second / 2)
        val day = ((year - 1980) shl 9) or (c.monthValue shl 5) or c.dayOfMonth
        return time to day
    }

    private fun ByteArrayOutputStream.le16(value: Int) { write(value and 0xFF); write((value ushr 8) and 0xFF) }
    private fun ByteArrayOutputStream.le32(value: Int) { le16(value and 0xFFFF); le16((value ushr 16) and 0xFFFF) }
}
