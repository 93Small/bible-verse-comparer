package org.versecomparer.core

import java.text.NumberFormat
import java.text.Normalizer
import java.util.Locale

data class Occurrence(
    /** Index into the comparison's verses, in the order the user listed them. */
    val verse: Int,
    /** How many times the word occurs in that verse. */
    val times: Int,
)

data class ConcordanceEntry(
    /** The word as it normally appears: "loved", "God", "LORD"; or a phrase of such words. */
    val word: String,
    /** Total occurrences across the compared verses. */
    val count: Int,
    /** Each verse containing the word, in compared order. */
    val verses: List<Occurrence>,
    val comparisonKey: String? = null,
)

data class ConcordanceSection(val title: String, val entries: List<ConcordanceEntry>)

/**
 * An alphabetical index of the shown verses: every word, or (when the comparison counts phrases) the
 * phrases it counts, with how often each occurs and where.
 */
class Concordance(comparison: Comparison, val phrases: Boolean = comparison.unit is ComparisonUnit.LongestPhrases, filter: String = "") {
    val verseCount = comparison.shownCount
    /** Whether the entries are phrases (the comparison counted phrases) rather than single words. */

    val entries: List<ConcordanceEntry>
    val totalWords: Int get() = entries.sumOf { it.count }

    /** Spellings seen for one word, split by where they occur, to decide how to display it. */
    private class Tally {
        val lowercase = HashMap<String, Int>()
        val capitalizedMidSentence = HashMap<String, Int>()
        val capitalizedAtStart = HashMap<String, Int>()
        val verses = mutableListOf<Occurrence>()
        val spellings = linkedMapOf<String, Int>()
    }

    init {
        val rows = comparison.verses.take(verseCount)
        val tallies = LinkedHashMap<String, Tally>()
        val spellings = linkedMapOf<String, Tally>()
        rows.forEachIndexed { index, row ->
            val times = LinkedHashMap<String, Int>()
            row.words.forEach { word ->
                times[word.key] = times.getOrDefault(word.key, 0) + 1
                val tally = tallies.getOrPut(word.key) { Tally() }
                tally.spellings[word.form] = (tally.spellings[word.form] ?: 0) + 1
                val spelling = spellings.getOrPut(word.form) { Tally() }
                val forms = when {
                    word.text == word.text.lowercase(Locale.ROOT) -> spelling.lowercase
                    startsSentence(row.verse.text, word.start) -> spelling.capitalizedAtStart
                    else -> spelling.capitalizedMidSentence
                }
                forms[word.text] = forms.getOrDefault(word.text, 0) + 1
            }
            // Verses are visited in order, so each word's occurrences stay in compared order.
            times.forEach { (key, count) -> tallies.getValue(key).verses.add(Occurrence(index, count)) }
        }
        // Lowercase anywhere means an ordinary word ("For" at a sentence start is still "for"). Capitalized
        // mid-sentence means a proper noun ("God", "LORD"). A word only seen starting a sentence is ordinary too.
        val written = spellings.mapValues { (_, tally) ->
            mostFrequent(tally.lowercase) ?: mostFrequent(tally.capitalizedMidSentence)
                ?: mostFrequent(tally.capitalizedAtStart)?.lowercase(Locale.ROOT)
        }
        val totals = spellings.mapValues { (_, t) -> t.lowercase.values.sum() + t.capitalizedAtStart.values.sum() + t.capitalizedMidSentence.values.sum() }
        val display = tallies.mapValues { (_, t) ->
            written[t.spellings.keys.minWithOrNull(compareByDescending<String> { totals[it] }.thenBy { it })]
        }
        val unsorted = if (phrases) {
            val minimum = (comparison.unit as? ComparisonUnit.LongestPhrases)?.minimum ?: 2
            phraseEntries(rows.map { row -> row.words.map { it.key } }, Comparison.clampedLength(minimum), display)
        } else tallies.map { (key, tally) ->
            val base = display[key] ?: key
            val variants = tally.spellings.keys.mapNotNull { written[it] }.distinct()
                .sortedWith(compareBy<String> { it.length }.thenBy { it }).joinToString(", ")
            val label = if (comparison.matching == WordMatching.EXACT) base else variants +
                if (key.firstOrNull()?.isUpperCase() == true) " (${comparison.strongs?.display(key) ?: key})" else ""
            ConcordanceEntry(label, tally.verses.sumOf { it.times }, tally.verses.toList(), key.takeIf { comparison.matching != WordMatching.EXACT })
        }
        val query = fold(filter.trim())
        entries = unsorted.filter { query.isEmpty() || fold(it.word).contains(query) }.sortedWith(order)
    }

    /** Entries grouped under their first letter ("#" for words not starting with a letter). */
    val sections: List<ConcordanceSection> get() {
        val result = mutableListOf<ConcordanceSection>()
        var current = mutableListOf<ConcordanceEntry>()
        var title: String? = null
        for (entry in entries) {
            val next = sectionTitle(entry.word)
            if (next != title) {
                title?.let { result.add(ConcordanceSection(it, current)) }
                title = next
                current = mutableListOf()
            }
            current.add(entry)
        }
        title?.let { result.add(ConcordanceSection(it, current)) }
        return result
    }

    /** "1,234 words · 456 different · 12 verses", or for phrases "30 phrases · 64 occurrences · 12 verses". */
    fun summary(locale: Locale = Locale.getDefault()): String {
        val format = NumberFormat.getIntegerInstance(locale)
        val verses = if (verseCount == 1) "1 verse" else "${format.format(verseCount)} verses"
        if (phrases) return "${format.format(entries.size)} phrases · ${format.format(totalWords)} occurrences · $verses"
        return "${format.format(totalWords)} words · ${format.format(entries.size)} different · $verses"
    }

    val title: String get() = if (phrases) "Phrase Concordance" else "Concordance"

    companion object {
        /** The phrases a phrase comparison counts, in the shown verses: each word's longest repeated run. */
        private fun phraseEntries(rows: List<List<String>>, minimum: Int, display: Map<String, String?>): List<ConcordanceEntry> {
            val runs = Comparison.repeatedRuns(rows).map { row -> row.filter { it.length >= minimum } }
            // The phrases to index, grouped by length so each length is found with one pass over the verses.
            val wanted = LinkedHashMap<Int, MutableSet<String>>()
            rows.forEachIndexed { verse, row ->
                for (position in row.indices) {
                    // Each word's longest repeated run (the earliest, on a tie), as in the verse exports.
                    val run = runs[verse].filter { position >= it.start && position < it.start + it.length }
                        .minWithOrNull(Comparison.runPreference) ?: continue
                    wanted.getOrPut(run.length) { LinkedHashSet() }.add(row.subList(run.start, run.start + run.length).joinToString(" "))
                }
            }
            val found = LinkedHashMap<String, MutableList<Occurrence>>()
            rows.forEachIndexed { index, row ->
                val times = LinkedHashMap<String, Int>()
                for ((length, phrases) in wanted) {
                    if (length > row.size) continue
                    for (start in 0..row.size - length) {
                        val key = row.subList(start, start + length).joinToString(" ")
                        if (key in phrases) times[key] = times.getOrDefault(key, 0) + 1
                    }
                }
                times.forEach { (key, count) -> found.getOrPut(key) { mutableListOf() }.add(Occurrence(index, count)) }
            }
            return found.map { (key, verses) ->
                val words = key.split(' ').map { display[it] ?: it }
                ConcordanceEntry(words.joinToString(" "), verses.sumOf { it.times }, verses.sortedBy { it.verse })
            }
        }

        fun sectionTitle(word: String): String {
            if (word.isEmpty()) return "#"
            val first = word.codePointAt(0)
            if (!Character.isLetter(first)) return "#"
            return fold(String(Character.toChars(first))).uppercase(Locale.ROOT)
        }

        private fun mostFrequent(forms: Map<String, Int>): String? =
            forms.entries.minWithOrNull(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy { it.key })?.key

        private const val SKIPPED_BEFORE_WORD = "‘“\"'(["

        /**
         * True when the word begins the verse or follows sentence-ending punctuation (ignoring spaces and
         * opening quotes), where a capital letter says nothing about whether it's a proper noun.
         */
        private fun startsSentence(text: String, start: Int): Boolean {
            for (i in start - 1 downTo 0) {
                val c = text[i]
                if (c.isWhitespace() || c in SKIPPED_BEFORE_WORD) continue
                return c in ".?!"
            }
            return true
        }

        private val marks = Regex("\\p{M}+")
        private fun fold(text: String) = marks.replace(Normalizer.normalize(text.lowercase(Locale.ROOT), Normalizer.Form.NFD), "")

        /**
         * Foundation's `compare(_:options: [.caseInsensitive, .diacriticInsensitive, .numeric])`: case and
         * accents ignored, and runs of digits compared by value ("Psalm 9" before "Psalm 10").
         */
        fun compareNatural(a: String, b: String): Int {
            val x = fold(a)
            val y = fold(b)
            var i = 0
            var j = 0
            while (i < x.length && j < y.length) {
                if (x[i].isDigit() && y[j].isDigit()) {
                    var iEnd = i
                    while (iEnd < x.length && x[iEnd].isDigit()) iEnd++
                    var jEnd = j
                    while (jEnd < y.length && y[jEnd].isDigit()) jEnd++
                    val m = x.substring(i, iEnd).trimStart('0')
                    val n = y.substring(j, jEnd).trimStart('0')
                    val order = if (m.length != n.length) m.length.compareTo(n.length) else m.compareTo(n)
                    if (order != 0) return order
                    i = iEnd
                    j = jEnd
                } else {
                    if (x[i] != y[j]) return x[i].compareTo(y[j])
                    i++
                    j++
                }
            }
            return (x.length - i).compareTo(y.length - j)
        }

        /** Alphabetical, ignoring case and accents; exact spelling breaks ties so the order is stable. */
        val order: Comparator<ConcordanceEntry> = Comparator { a, b ->
            compareNatural(a.word, b.word).takeIf { it != 0 } ?: a.word.compareTo(b.word)
        }
    }
}
