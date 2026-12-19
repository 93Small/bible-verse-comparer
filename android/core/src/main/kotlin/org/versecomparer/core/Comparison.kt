package org.versecomparer.core

import java.util.Locale

data class Verse(val book: String, val chapter: Int, val number: Int, val text: String) {
    val reference: String get() = "$book $chapter:$number"
}

/** Offsets are UTF-16 offsets, matching Swift's NSRange and Android text APIs. */
data class Word(val text: String, val key: String, val start: Int, val end: Int, val form: String = key)
data class ComparedVerse(val verse: Verse, val words: List<Word>, val prefix: Int, val suffix: Int)

/** What the comparison counts: single words, or the longest runs of words each verse shares with the others. */
sealed interface ComparisonUnit {
    data object Words : ComparisonUnit
    /** Shared runs shorter than `minimum` words are ignored. */
    data class LongestPhrases(val minimum: Int = 2) : ComparisonUnit

    companion object {
        /** The range of the minimum-length slider. */
        val PHRASE_LENGTHS = 2..32
    }
}

/**
 * For one word in phrase mode: how often the phrase it belongs to occurs in the whole list, and the other
 * verses containing that phrase (in list order). Consecutive words with the same mark read as one shared run.
 */
data class PhraseMark(val count: Int, val others: List<Int>) {
    companion object {
        val unshared = PhraseMark(1, emptyList())
        /** Only phrases shared two to four times are colored or list their other verses. */
        const val MOST_LISTED = 4

        /** The mark for a phrase occurring in `occurrences` (a verse per occurrence), seen from `verse`. */
        fun of(occurrences: List<Int>, from: Int) =
            PhraseMark(occurrences.size, if (occurrences.size <= MOST_LISTED) Comparison.others(occurrences, from) else emptyList())
    }
}

/** A run of 2+ words that also occurs elsewhere: start, length, and the verse of every occurrence. */
data class RepeatedRun(val start: Int, val length: Int, val verses: List<Int>)

/** A shared phrase of a verse as displayed: the word positions it covers, and its mark. */
data class SharedRun(val words: IntRange, val mark: PhraseMark)

class Comparison(input: List<Verse>, outputLimit: Int? = null, val unit: ComparisonUnit = ComparisonUnit.Words,
                 val matching: WordMatching = WordMatching.EXACT, val strongs: Strongs? = null) {
    /**
     * The verses that go into the output: the first `shownCount`. The rest still count toward word
     * frequencies and cross-references ("compare the whole list, output only the first N").
     */
    val shownCount = (outputLimit ?: input.size).coerceIn(0, input.size)
    val shown: IntRange get() = 0 until shownCount
    val counts: Map<String, Int>
    val references: Map<String, List<Int>>
    val verses: List<ComparedVerse>
    /**
     * For each word of each verse when comparing phrases, the shared phrases it belongs to, most preferred
     * first (empty when it shares none); empty when comparing words.
     */
    val phraseCandidates: List<List<List<PhraseMark>>>
    /** Each word's preferred mark, ignoring which colors are on: its first candidate, or unshared. */
    val phraseMarks: List<List<PhraseMark>> get() = phraseCandidates.map { row ->
        row.map { it.firstOrNull() ?: PhraseMark.unshared }
    }

    val wholePhrases = mutableListOf<List<SharedRun>>()

    init {
        val stems = hashMapOf<String, String>()
        val words = input.map { verse ->
            val row = tokenize(verse.text)
            when (matching) {
                WordMatching.EXACT -> row
                WordMatching.FORMS -> row.map { word -> word.copy(key = stems.getOrPut(word.form) { WordForms.stem(word.form) }) }
                WordMatching.STRONGS -> strongs?.numbers(verse, row.size)?.let { tags ->
                    row.mapIndexed { i, word -> if (tags[i] == "-") word else word.copy(key = tags[i]) }
                } ?: row
            }
        }
        val counts = mutableMapOf<String, Int>()
        val references = mutableMapOf<String, MutableList<Int>>()
        words.forEachIndexed { index, row ->
            row.forEach { counts[it.key] = counts.getOrDefault(it.key, 0) + 1 }
            row.mapTo(LinkedHashSet()) { it.key }.forEach { references.getOrPut(it) { mutableListOf() }.add(index) }
        }
        this.counts = counts
        this.references = references
        val keys = words.map { row -> row.map { it.key } }
        val prefixes = edges(keys)
        val suffixes = edges(keys.map { it.reversed() })
        verses = input.indices.map { ComparedVerse(input[it], words[it], prefixes[it], suffixes[it]) }
        phraseCandidates = when (unit) {
            ComparisonUnit.Words -> emptyList()
            is ComparisonUnit.LongestPhrases -> longestPhraseCandidates(keys, clampedLength(unit.minimum), wholePhrases)
        }
    }

    /**
     * The shared phrases of a verse in phrase mode, as displayed: runs of consecutive words with the same
     * preferred mark. Empty when comparing words.
     */
    fun sharedRuns(verse: Int): List<SharedRun> {
        if (phraseCandidates.isEmpty()) return emptyList()
        val marks = phraseCandidates[verse].map { it.firstOrNull() ?: PhraseMark.unshared }
        val result = mutableListOf<SharedRun>()
        var start = 0
        for (i in marks.indices) {
            if (i + 1 != marks.size && marks[i + 1] == marks[i]) continue
            if (marks[i].count > 1) result.add(SharedRun(start..i, marks[i]))
            start = i + 1
        }
        return result
    }

    companion object {
        private val wordRegex = Regex("[\\p{L}\\p{M}]+(?:[’'][\\p{L}\\p{M}]+)*|\\p{N}+(?:[.,]\\p{N}+)?")

        fun tokenize(text: String): List<Word> = wordRegex.findAll(text).map {
            Word(it.value, it.value.lowercase(Locale.ROOT).replace('’', '\''), it.range.first, it.range.last + 1)
        }.toList()

        /** The comparison keys of the words in `text`, by the same rules used for verses. */
        fun keys(text: String): List<String> = tokenize(text).map { it.key }

        /** A phrase length within [ComparisonUnit.PHRASE_LENGTHS]. */
        fun clampedLength(length: Int) = length.coerceIn(ComparisonUnit.PHRASE_LENGTHS)

        /** The other verses in `occurrences` (verse indices, one per occurrence), each once, in list order. */
        fun others(occurrences: List<Int>, excluding: Int): List<Int> = occurrences.filter { it != excluding }.distinct()

        private class EdgeNode {
            var count = 0
            val children = HashMap<String, EdgeNode>()
        }

        /**
         * For each verse, how many leading words it takes to tell it apart from every other verse: the depth
         * at which its path through a trie of all verses is used by that verse alone (all its words if never).
         */
        private fun edges(rows: List<List<String>>): List<Int> {
            val root = EdgeNode()
            rows.forEach { row ->
                var node = root
                row.forEach { key -> node = node.children.getOrPut(key) { EdgeNode() }; node.count++ }
            }
            return rows.map { row ->
                var node = root
                var length = row.size
                for ((index, key) in row.withIndex()) {
                    node = node.children.getValue(key)
                    if (node.count == 1) { length = index + 1; break }
                }
                length
            }
        }

        private data class Position(val verse: Int, val start: Int)
        private class RunNode {
            val verses = mutableListOf<Int>()
            val children = HashMap<String, RunNode>()
        }

        /**
         * For each verse, the runs of 2+ words that also occur elsewhere: one per length at each start, since
         * a run can match one verse for longer than another. Every repeated run begins with a repeated pair,
         * so pairs seed a tree of what follows each occurrence; walking one occurrence's path finds every
         * length at which some other occurrence stops matching, in linear rather than quadratic time.
         */
        fun repeatedRuns(rows: List<List<String>>): List<List<RepeatedRun>> {
            val pairs = LinkedHashMap<Pair<String, String>, MutableList<Position>>()
            rows.forEachIndexed { verse, row ->
                for (i in 0 until row.size - 1) pairs.getOrPut(row[i] to row[i + 1]) { mutableListOf() }.add(Position(verse, i))
            }
            val result = rows.map { mutableListOf<RepeatedRun>() }
            pairs.values.filter { it.size > 1 }.forEach { seeds ->
                val root = RunNode()
                root.verses.addAll(seeds.map { it.verse })
                seeds.forEach { seed ->
                    var node = root
                    for (position in seed.start + 2 until rows[seed.verse].size) {
                        node = node.children.getOrPut(rows[seed.verse][position]) { RunNode() }
                        node.verses.add(seed.verse)
                    }
                }
                seeds.forEach { seed ->
                    var node = root
                    var depth = 0
                    while (true) {
                        val next = rows[seed.verse].getOrNull(seed.start + 2 + depth)?.let { node.children[it] }
                        if (next == null) {
                            // This occurrence ends here; any other that got this far matches it this long.
                            if (node.verses.size > 1) result[seed.verse].add(RepeatedRun(seed.start, depth + 2, node.verses))
                            break
                        }
                        // Some other occurrence stops matching here: a match of this length.
                        if (node.verses.size > next.verses.size) result[seed.verse].add(RepeatedRun(seed.start, depth + 2, node.verses))
                        // Past this point no other occurrence follows, so there are no longer matches.
                        if (next.verses.size == 1) break
                        node = next
                        depth++
                    }
                }
            }
            return result
        }

        /** Longest first, then earliest: the order a word prefers the runs covering it. */
        val runPreference: Comparator<RepeatedRun> = compareByDescending<RepeatedRun> { it.length }.thenBy { it.start }

        /** A word's candidates are the repeated runs covering it, longest first; each mark counts every occurrence of its run. */
        fun longestPhraseCandidates(keys: List<List<String>>, minimum: Int = 2, whole: MutableList<List<SharedRun>>? = null): List<List<List<PhraseMark>>> {
            val runs = repeatedRuns(keys).map { row -> row.filter { it.length >= minimum } }
            return keys.mapIndexed { verse, row ->
                val candidates = List(row.size) { mutableListOf<PhraseMark>() }
                val chosen = mutableListOf<SharedRun>()
                runs[verse].sortedWith(runPreference).forEach { run ->
                    val mark = PhraseMark.of(run.verses, verse)
                    val range = run.start until run.start + run.length
                    if (range.any { candidates[it].isEmpty() }) chosen += SharedRun(range, mark)
                    for (position in range) {
                        if (mark !in candidates[position]) candidates[position].add(mark)
                    }
                }
                whole?.add(chosen.sortedBy { it.words.first })
                candidates
            }
        }
    }
}
