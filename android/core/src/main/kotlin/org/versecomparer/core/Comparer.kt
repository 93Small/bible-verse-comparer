package org.versecomparer.core

/** Defaults and limits shared by the app's screens (the macOS AppModel's constants). */
object AppDefaults {
    const val DEFAULT_INPUT = "John 3:16–17\nRomans 5:8\n1 John 4:10"
    const val DEFAULT_FILENAME = "Compared Verses"
    const val DEFAULT_VERSE_LIMIT = 10
    /** The number of verses in the whole Bible, so any list can be limited to any of its lengths. */
    const val MAXIMUM_VERSE_LIMIT = 31_102
    /** John 1:1 compared with Genesis 1:1: the marking sample in the settings. */
    const val SAMPLE_REFERENCES = "Gen 1:1\nJn 1:1"
}

enum class CompareBy(override val rawValue: String) : RawValued {
    WORDS("Words"), LONGEST_PHRASES("Longest shared phrases");

    fun unit(minimum: Int): ComparisonUnit = when (this) {
        WORDS -> ComparisonUnit.Words
        LONGEST_PHRASES -> ComparisonUnit.LongestPhrases(minimum)
    }
}

/** Compare only the first `count` verses, or (with `comparesWholeList`) compare all and output the first `count`. */
data class VerseLimit(val count: Int, val comparesWholeList: Boolean)

/** A finished comparison, or the error to show instead. */
class CompareResult(val selection: Selection, val comparison: Comparison?, val status: String, val error: String?)

object Comparer {
    /** Selects the listed verses and compares them; slow for long lists, so run it off the main thread. */
    fun compare(bible: Bible, input: String, limit: VerseLimit?, unit: ComparisonUnit, matching: WordMatching = WordMatching.EXACT, strongs: Strongs? = null): CompareResult {
        val selection = bible.select(input)
        if (selection.errors.isNotEmpty() || selection.verses.isEmpty()) {
            val error = if (selection.errors.isEmpty()) "Enter at least one verse." else selection.errors.joinToString("\n")
            return CompareResult(selection, null, "", error)
        }
        val comparison = when {
            limit == null -> Comparison(selection.verses, unit = unit, matching = matching, strongs = strongs)
            limit.comparesWholeList -> Comparison(selection.verses, outputLimit = limit.count, unit = unit, matching = matching, strongs = strongs)
            else -> Comparison(selection.verses.take(limit.count), unit = unit, matching = matching, strongs = strongs)
        }
        return CompareResult(selection, comparison, status(selection, comparison), null)
    }

    /** "3 verses compared · 0 duplicates removed", with the limit and phrase mode noted when they apply. */
    fun status(selection: Selection, comparison: Comparison): String {
        val total = selection.verses.size
        val shown = comparison.shownCount
        val summary = when {
            shown >= total -> "$total verses compared"
            comparison.verses.size == total -> "First $shown of $total verses shown · all $total compared"
            else -> "First $shown of $total verses compared"
        }
        val unitNote = when (val unit = comparison.unit) {
            ComparisonUnit.Words -> ""
            is ComparisonUnit.LongestPhrases -> if (unit.minimum > 2) " · longest shared phrases of ${unit.minimum}+ words" else " · longest shared phrases"
        }
        return "$summary$unitNote · ${selection.duplicates} duplicates removed"
    }
}
