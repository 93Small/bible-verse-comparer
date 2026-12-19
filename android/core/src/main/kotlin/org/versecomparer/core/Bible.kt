package org.versecomparer.core

import java.util.Locale

fun bookKey(value: String): String = value.lowercase(Locale.ROOT).filter { it.isLetterOrDigit() }

sealed interface BookMatch {
    data class Found(val key: String) : BookMatch
    data class Ambiguous(val names: List<String>) : BookMatch
    data object Missing : BookMatch
}
data class Selection(val verses: List<Verse>, val errors: List<String>, val duplicates: Int, val references: Int)

class Bible(val verses: List<Verse>) {
    val books: Map<String, List<Verse>> = verses.groupBy { bookKey(it.book) }
        .mapValues { (_, rows) -> rows.sortedWith(compareBy<Verse> { it.chapter }.thenBy { it.number }) }

    init {
        if (verses.isEmpty()) throw AppFailure("No Bible verses found in this folder.")
        // Sorted rows make duplicates adjacent.
        books.values.forEach { rows ->
            rows.zipWithNext().forEach { (a, b) ->
                if (a.chapter == b.chapter && a.number == b.number) throw AppFailure("Duplicate verse: ${b.reference}")
            }
        }
    }

    /**
     * Resolves what the user typed to a loaded book: exact name, alias, or unique prefix, also accepting
     * Roman-numeral and spelled-out ordinals ("II Kings", "First John", "1st John").
     */
    fun resolveBook(typed: String): BookMatch {
        val key = bookKey(typed)
        val candidates = mutableListOf(key)
        listOf("iii" to "3", "third" to "3", "3rd" to "3", "ii" to "2", "second" to "2", "2nd" to "2", "i" to "1", "first" to "1", "1st" to "1").forEach { (word, digit) ->
            if (key.startsWith(word) && key.length > word.length) candidates.add(digit + key.drop(word.length))
        }
        var ambiguity: List<String>? = null
        candidates.forEach { candidate ->
            if (candidate in books) return BookMatch.Found(candidate)
            aliases[candidate]?.takeIf { it in books }?.let { return BookMatch.Found(it) }
            val matches = books.keys.filter { it.startsWith(candidate) }.sorted()
            if (matches.size == 1) return BookMatch.Found(matches[0])
            if (matches.size > 1 && ambiguity == null) ambiguity = matches.map { books.getValue(it).first().book }
        }
        return ambiguity?.let { BookMatch.Ambiguous(it) } ?: BookMatch.Missing
    }

    /** The verses a list selects, in order without repeats; `references` counts the references written. */
    fun select(input: String): Selection {
        val chosen = mutableListOf<Verse>()
        val errors = mutableListOf<String>()
        val seen = mutableSetOf<String>()
        var duplicates = 0
        var references = 0
        input.split(Regex("\\R")).forEachIndexed { line, raw ->
            raw.split(';').forEach partLoop@ { part ->
                val ref = part.trim().replace(Regex("^(?:[-•*]\\s+|\\d+[.)]\\s+)"), "").replace('–', '-').replace('—', '-')
                if (ref.isEmpty()) return@partLoop
                references++
                val match = referenceRegex.matchEntire(ref)
                if (match == null) { errors.add("Line ${line + 1}: unrecognized reference “$ref”."); return@partLoop }
                fun group(index: Int) = match.groups[index]?.value
                val book = group(1)!!
                val rows = when (val result = resolveBook(book)) {
                    is BookMatch.Found -> books.getValue(result.key)
                    is BookMatch.Ambiguous -> { errors.add("Line ${line + 1}: “$book” could be ${result.names.joinToString(", ")}. Type more of the book name."); return@partLoop }
                    BookMatch.Missing -> { errors.add("Line ${line + 1}: book not found: $ref."); return@partLoop }
                }
                val chapter = group(2)?.toLongOrNull()
                if (chapter == null) { errors.add("Line ${line + 1}: chapter number too large: $ref."); return@partLoop }
                val start = group(3)?.toLongOrNull()
                val endChapter = group(4)?.toLongOrNull() ?: chapter
                val end = group(5)?.toLongOrNull() ?: start
                val found = if (start != null && end != null) {
                    val first = rows.indexOfFirst { it.chapter.toLong() == chapter && it.number.toLong() == start }
                    val last = rows.indexOfFirst { it.chapter.toLong() == endChapter && it.number.toLong() == end }
                    if (first < 0 || last < first) { errors.add("Line ${line + 1}: invalid range endpoints: $ref."); return@partLoop }
                    rows.subList(first, last + 1)
                } else {
                    if (group(5) != null) { errors.add("Line ${line + 1}: specify a starting verse for a range."); return@partLoop }
                    rows.filter { it.chapter.toLong() == chapter }
                }
                if (found.isEmpty()) errors.add("Line ${line + 1}: no verses found for $ref.")
                found.forEach { if (seen.add(it.reference)) chosen.add(it) else duplicates++ }
            }
        }
        return Selection(chosen, errors, duplicates, references)
    }

    companion object {
        private val referenceRegex = Regex("^(.+?)\\s+(\\d+)(?:\\s*:\\s*(\\d+))?(?:\\s*-\\s*(?:(\\d+)\\s*:\\s*)?(\\d+))?$")
        private val aliases = mapOf(
            "dt" to "deuteronomy", "lv" to "leviticus", "nm" to "numbers", "nb" to "numbers", "jsh" to "joshua",
            "jdg" to "judges", "jdgs" to "judges", "jg" to "judges", "rth" to "ruth", "jb" to "job",
            "pss" to "psalms", "psa" to "psalms", "prv" to "proverbs", "qoh" to "ecclesiastes",
            "song" to "songofsolomon", "songofsongs" to "songofsolomon", "sos" to "songofsolomon", "canticles" to "songofsolomon",
            "ezk" to "ezekiel", "dn" to "daniel", "jl" to "joel", "jon" to "jonah", "zc" to "zechariah", "zp" to "zephaniah", "ml" to "malachi",
            "mt" to "matthew", "mk" to "mark", "mrk" to "mark", "lk" to "luke", "jn" to "john", "jhn" to "john",
            "rm" to "romans", "phil" to "philippians", "php" to "philippians", "phm" to "philemon", "phlm" to "philemon",
            "jas" to "james", "jm" to "james", "revelations" to "revelation", "1jn" to "1john", "2jn" to "2john", "3jn" to "3john", "1pt" to "1peter", "2pt" to "2peter"
        )
    }
}
