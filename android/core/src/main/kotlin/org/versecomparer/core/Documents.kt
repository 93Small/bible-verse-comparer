package org.versecomparer.core

import java.util.Locale

enum class RunColor {
    BLACK, BLUE, GREEN, RED, DARK_GRAY, PURPLE;

    /** The colors that show a count (as opposed to black text and gray references). */
    val showsCount get() = this == BLUE || this == GREEN || this == RED || this == PURPLE
}

/** A piece of text with one style: what every export and preview is built from. */
data class Run(
    val text: String,
    val color: RunColor = RunColor.BLACK,
    val bold: Boolean = false,
    val italic: Boolean = false,
    val underline: Boolean = false,
    /** The counted-word underline, drawn double so it's told apart from the unique-beginning underline. */
    val doubleUnderline: Boolean = false,
    val subscripted: Boolean = false,
    val superscripted: Boolean = false,
    /** The verse (index into the comparison) this text links to. */
    val target: Int? = null,
    /** The word list (index into `Options.wordLists`) whose highlight goes behind this text. */
    val list: Int? = null,
    val thickUnderline: Boolean = false,
    val ink: RgbColor? = null,
    val fill: RgbColor? = null,
    val wordKey: String? = null,
) {
    /** Sub- and superscripts are both drawn at the reduced size. */
    val small get() = subscripted || superscripted
    /** 0–7: italic, bold, small, as bits 4, 2, 1. */
    val fontIndex get() = (if (italic) 4 else 0) + (if (bold) 2 else 0) + (if (small) 1 else 0)

    /** The point size this run is drawn at, in text of `size`. */
    fun fontSize(size: Double) = size * (if (small) SMALL_SCALE else 1.0)
    /** How far the baseline is raised (negative: lowered) in text of `size`. */
    fun baselineOffset(size: Double) = when {
        subscripted -> -size / 4
        superscripted -> size / 3
        else -> 0.0
    }

    /** This run with a count's bold, italics and underline added. */
    fun styled(style: CountStyle) = copy(bold = bold || style.bold, italic = style.italic, doubleUnderline = style.underline)

    companion object { const val SMALL_SCALE = 0.58 }
}

/**
 * A paragraph of runs for styled previews (Android spans) and paginated output. Sizes and spacing are
 * multiples of the text size it's rendered at.
 */
data class StyledBlock(
    val runs: List<Run>,
    val scale: Double = 1.0,
    val spacingBefore: Double = 0.0,
    val spacingAfter: Double = 0.0,
    /** Wrapped lines are indented by 1.5 × the text size, so long reference lists wrap under the word. */
    val hangingIndent: Boolean = false,
)

fun escapeHTML(text: String): String =
    text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;")

/** Builds every export's content from a comparison and the settings. */
class Documents(val comparison: Comparison, val options: Options, val locale: Locale = Locale.getDefault()) {
    val marking by lazy { Marking(this) }
    // An absent switch is the original Android comparison mode, where the unit selects the markings.
    val independent get() = options.markPhrases != null
    val indexPhrases get() = options.concordanceOfPhrases ?: (comparison.unit != ComparisonUnit.Words)
    fun index() = Concordance(comparison, indexPhrases, options.concordanceFilter)
    val showLegend get() = if (independent) options.markWords && options.countMarkers ||
        options.markPhrases == true && options.phraseMarkers else options.countMarkers
    val title get() = options.title.trim().ifEmpty { AppDefaults.DEFAULT_FILENAME }
    fun titleRuns() = listOf(Run(title, bold = true), Run("\n" + comparison.shown.joinToString(", ") { reference(it) }))
    fun noteRuns(i: Int): List<Run> {
        if (!options.includeNotes) return emptyList()
        val note = options.verseNotes[comparison.verses[i].verse.reference]?.trim().orEmpty()
        return if (note.isEmpty()) emptyList() else listOf(Run("\n$note", RunColor.DARK_GRAY, italic = true))
    }
    fun back(card: Flashcard) = if (card.number == 0) marking.key()
        else card(options.cardBackContent, card) + card.verseIndices.distinct().flatMap(::noteRuns)

    class Flashcard(
        val verseIndex: Int,
        val verseIndices: List<Int>,
        val focusWord: Word?,
        /** The shared phrase a phrase card is about, as it reads in the verse it was first found in. */
        val focusPhrase: FocusPhrase? = null,
        val number: Int,
        /** The verse this card's back is the link target for, if any. */
        val destination: Int?,
    )

    data class FocusPhrase(val text: String, val key: String, val count: Int) {
        companion object {
            /** A shared run of a verse, as its text reads there (punctuation inside the run included). */
            fun of(run: SharedRun, row: ComparedVerse): FocusPhrase? {
                val words = row.words.slice(run.words)
                val first = words.firstOrNull() ?: return null
                val last = words.last()
                return FocusPhrase(row.verse.text.substring(first.start, last.end), words.joinToString(" ") { it.key }, run.mark.count)
            }
        }
    }

    /** The flash cards, built the first time they're needed rather than for every document. */
    val flashcards: List<Flashcard> by lazy {
        val cards = makeFlashcards()
        if (options.titlePage && cards.isNotEmpty()) listOf(Flashcard(0, emptyList(), null, number = 0, destination = null)) + cards else cards
    }

    /**
     * Text colors by [RunColor]. When highlighting, count colors are black here and their color moves to
     * [highlights], the background behind the text (null where there's none).
     */
    val palette: List<RgbColor>
    val highlights: List<RgbColor?>
    /** Word-list highlight colors (opacity applied), by list index. */
    val listColors: List<RgbColor>
    private val listKeys: List<Triple<Int, Set<String>, List<List<String>>>>

    init {
        val colors = listOf(RgbColor.black, options.blue, options.green, options.red, RgbColor.darkGray, options.fourTimes)
        if (options.colorStyle == ColorStyle.HIGHLIGHT) {
            // Opacities are clamped, since saved settings could hold out-of-range values.
            fun faded(color: RgbColor, opacity: Double) = color.withAlpha(opacity.coerceIn(Options.HIGHLIGHT_OPACITY_RANGE))
            val marks = listOf(
                RgbColor.black,
                faded(options.highlightOnce, options.opacity(options.highlightOnceOpacity)),
                faded(options.highlightTwice, options.opacity(options.highlightTwiceOpacity)),
                faded(options.highlightThreeTimes, options.opacity(options.highlightThreeTimesOpacity)),
                RgbColor.black,
                faded(options.highlightFourTimes, options.opacity(options.highlightFourTimesOpacity)),
            )
            palette = colors.indices.map { if (RunColor.entries[it].showsCount) RgbColor.black else colors[it] }
            highlights = colors.indices.map { if (RunColor.entries[it].showsCount) marks[it] else null }
        } else {
            palette = colors
            highlights = colors.map { null }
        }
        listColors = options.wordLists.indices.map { index ->
            val (color, opacity) = options.highlightColor(index)
            color.withAlpha(opacity.coerceIn(Options.HIGHLIGHT_OPACITY_RANGE.start, 1.0))
        }
        listKeys = options.wordLists.indices.filter { options.wordLists[it].enabled }.map { index ->
            val keys = options.wordLists[index].keys
            Triple(index, keys.words, keys.phrases)
        }
    }

    /** The text color of a run. */
    fun color(run: Run): RgbColor = run.ink ?: palette[run.color.ordinal]

    /** What's highlighted behind a run: its word list's color, else its count highlight. */
    fun background(run: Run): RgbColor? = run.fill ?: run.list?.let { listColors[it] } ?: highlights[run.color.ordinal]

    /**
     * For each word of `row`, the first enabled list matching it (alone or inside a listed phrase), and
     * whether it continues a listed phrase from the word before (so the space between is highlighted).
     */
    fun listMarks(row: ComparedVerse): Pair<List<Int?>, List<Boolean>> {
        val lists = MutableList<Int?>(row.words.size) { null }
        val continues = MutableList(row.words.size) { false }
        if (listKeys.isEmpty()) return lists to continues
        val keys = row.words.map { it.form }
        // Lists are applied last to first, so the first list containing a word has the final say.
        for ((list, words, phrases) in listKeys.asReversed()) {
            keys.forEachIndexed { i, key -> if (key in words) { lists[i] = list; continues[i] = false } }
            for (phrase in phrases) {
                if (phrase.size > keys.size) continue
                for (start in 0..keys.size - phrase.size) {
                    if (keys.subList(start, start + phrase.size) != phrase) continue
                    for (i in start until start + phrase.size) { lists[i] = list; continues[i] = i > start }
                }
            }
        }
        return lists to continues
    }

    /** The first enabled list containing the single word `key`. */
    private fun list(forWord: String): Int? = listKeys.firstOrNull { forWord in it.second }?.first

    /**
     * One card per verse, or with a word-based side one card per such word, listing every verse it occurs
     * in. Each word's verses come from an index built in one pass, so this stays linear.
     */
    private fun makeFlashcards(): List<Flashcard> {
        val focus = options.cardFocus
        if (focus == CardContent.SHARED) return makePhraseFlashcards(2..8)
        focus.phraseCounts?.let { return makePhraseFlashcards(it) }
        val frequency = if (focus == CardContent.RARE) 0 else focus.wordFrequency
            ?: return comparison.shown.map { Flashcard(it, listOf(it), null, number = it + 1, destination = it) }
        // Every occurrence of each word in the shown verses, in order (a verse repeats per occurrence).
        val locations = HashMap<String, MutableList<Int>>()
        for (index in comparison.shown) {
            for (word in comparison.verses[index].words) locations.getOrPut(word.key) { mutableListOf() }.add(index)
        }
        val cards = mutableListOf<Flashcard>()
        val seenWords = HashSet<String>()
        val destinations = HashSet<Int>()
        for (verseIndex in comparison.shown) {
            val words = comparison.verses[verseIndex].words.filter { (if (frequency == 0) comparison.counts[it.key] in options.cardWordCounts else comparison.counts[it.key] == frequency) && seenWords.add(it.key) }
            for (word in words) {
                val verses = locations[word.key].orEmpty()
                val destination = verses.firstOrNull { destinations.add(it) }
                cards.add(Flashcard(verseIndex, verses, word, number = cards.size + 1, destination = destination))
            }
        }
        return cards
    }

    /**
     * One card per shared phrase used a number of times in `counts`, in the order the phrases first appear,
     * listing the shown verses containing it. Comparing words makes none.
     */
    private fun makePhraseFlashcards(counts: IntRange): List<Flashcard> {
        val cards = mutableListOf<Flashcard>()
        val seenPhrases = HashSet<String>()
        val destinations = HashSet<Int>()
        for (verseIndex in comparison.shown) {
            for (run in comparison.wholePhrases.getOrNull(verseIndex).orEmpty()) {
                if (options.cardFocus == CardContent.SHARED && run.mark.count !in options.cardPhraseCounts) continue
                if (run.mark.count !in counts) continue
                val phrase = FocusPhrase.of(run, comparison.verses[verseIndex]) ?: continue
                if (!seenPhrases.add(phrase.key)) continue
                val verses = comparison.references[phrase.key.substringBefore(' ')].orEmpty().filter { i ->
                    i in comparison.shown && comparison.verses[i].words.windowed(run.words.count()).any { window ->
                        window.joinToString(" ") { it.key } == phrase.key
                    }
                }
                val destination = verses.firstOrNull { destinations.add(it) }
                cards.add(Flashcard(verseIndex, verses, null, phrase, cards.size + 1, destination))
            }
        }
        return cards
    }

    fun reference(index: Int): String {
        val verse = comparison.verses[index].verse
        val book = if (options.singularPsalm && verse.book == "Psalms") "Psalm" else verse.book
        fun limited(n: Int): String {
            var letters = 0
            return book.takeWhile { !it.isLetter() || ++letters <= n }.trimEnd()
        }
        val display = when (options.bookNameDisplay) {
            BookName.FULL -> book
            BookName.SHORT -> abbreviations[bookKey(book)] ?: limited(3)
            BookName.LIMIT -> limited(options.bookNameMaxLetters.coerceAtLeast(1))
        }
        return "$display ${verse.chapter}:${verse.number}"
    }

    fun front(index: Int): List<Run> = card(if (independent) CardContent.VERSE_REFERENCE else options.cardFrontContent, index, numbered = true)

    fun card(content: CardContent, index: Int, numbered: Boolean = false): List<Run> =
        card(content, index, null, if (numbered) index + 1 else null)

    fun card(content: CardContent, flashcard: Flashcard, numbered: Boolean = false): List<Run> {
        if (flashcard.number == 0) return titleRuns()
        val result = if (numbered && options.numberVerses) mutableListOf(Run("${flashcard.number}. ", bold = options.boldNumbers)) else mutableListOf()
        val word = flashcard.focusWord
        if ((content == CardContent.RARE || content.wordFrequency != null) && word != null) {
            result += wordRuns(listOf(word), comparison.counts[word.key] ?: 0)
            return result
        }
        val phrase = flashcard.focusPhrase
        if ((content == CardContent.SHARED || content.phraseCounts != null) && phrase != null) {
            result += phraseRuns(listOf(phrase))
            return result
        }
        flashcard.verseIndices.forEachIndexed { position, index ->
            if (position > 0) result += Run(if (content == CardContent.VERSE_REFERENCE) "\n" else "\n\n")
            result += card(content, index, null, null)
        }
        return result
    }

    private fun card(content: CardContent, index: Int, uniqueWord: Word?, number: Int?): List<Run> {
        val result = if (number != null && options.numberVerses) mutableListOf(Run("$number. ", bold = options.boldNumbers)) else mutableListOf()
        val row = comparison.verses[index]
        when (content) {
            CardContent.RARE -> row.words.filter { comparison.counts[it.key] in options.cardWordCounts }.forEachIndexed { i, word ->
                if (i > 0) result += Run(" ")
                result += wordRuns(listOf(word), comparison.counts.getValue(word.key))
            }
            CardContent.SHARED -> result += phraseRuns(comparison.wholePhrases.getOrNull(index).orEmpty()
                .filter { it.mark.count in options.cardPhraseCounts }.mapNotNull { FocusPhrase.of(it, row) })
            CardContent.UNIQUE_WORDS, CardContent.WORDS_USED_TWICE, CardContent.WORDS_USED_THREE_TIMES -> {
                val frequency = content.wordFrequency!!
                val words = uniqueWord?.let { listOf(it) } ?: row.words.filter { comparison.counts[it.key] == frequency }
                result += wordRuns(words, frequency)
            }
            CardContent.PHRASES_USED_TWICE, CardContent.PHRASES_USED_THREE_TIMES, CardContent.PHRASES_USED_FOUR_TIMES, CardContent.ALL_PHRASES -> {
                val counts = content.phraseCounts ?: 2..Int.MAX_VALUE
                val phrases = comparison.sharedRuns(index).filter { it.mark.count in counts }.mapNotNull { FocusPhrase.of(it, row) }
                result += phraseRuns(phrases)
            }
            CardContent.VERSE_TEXT -> result += verse(index, cardVersesCountWords)
            CardContent.WHOLE_VERSE -> {
                result += Run(reference(index), bold = true)
                result += Run(" ")
                result += verse(index, cardVersesCountWords)
            }
            CardContent.UNIQUE_BEGINNING -> {
                if (row.prefix <= 0) return result
                val last = row.words.take(row.prefix).lastOrNull() ?: return result
                result += if (independent) marking.edge(row.verse.text.substring(0, last.end), true) else Run(row.verse.text.substring(0, last.end), underline = options.underlineUniqueBeginnings)
            }
            CardContent.VERSE_REFERENCE -> result += Run(reference(index), bold = true)
            CardContent.UNIQUE_ENDING -> {
                if (row.suffix <= 0) return result
                val first = row.words.takeLast(row.suffix).firstOrNull() ?: return result
                result += if (independent) marking.edge(row.verse.text.substring(first.start), false) else Run(row.verse.text.substring(first.start), underline = options.underlineUniqueEndings)
            }
        }
        return result
    }

    /** The bold/italic/underline for a word used `count` times (once to three times); independent of colors. */
    fun countStyle(count: Int): CountStyle = when (count) {
        1 -> options.styleOnce
        2 -> options.styleTwice
        3 -> options.styleThreeTimes
        else -> CountStyle.PLAIN
    }

    /** The style for a shared phrase used `count` times (two to four times). */
    fun phraseStyle(count: Int): CountStyle = when {
        count !in COLORED_PHRASE_COUNTS -> CountStyle.PLAIN
        count == 4 -> options.styleFourTimes
        else -> countStyle(count)
    }

    /** The color for a word used `count` times, or black when word colors are off. */
    fun countColor(count: Int): RunColor {
        if (!options.colorWords) return RunColor.BLACK
        return when (count) {
            1 -> if (options.colorOnce) RunColor.BLUE else RunColor.BLACK
            2 -> if (options.colorTwice) RunColor.GREEN else RunColor.BLACK
            3 -> if (options.colorThreeTimes) RunColor.RED else RunColor.BLACK
            else -> RunColor.BLACK
        }
    }

    /** Phrases used two to four times are colored; unshared phrases and those used five or more times stay black. */
    fun phraseColor(count: Int): RunColor {
        if (!options.colorWords || count !in COLORED_PHRASE_COUNTS) return RunColor.BLACK
        return if (count == 4) (if (options.colorFourTimes) RunColor.PURPLE else RunColor.BLACK) else countColor(count)
    }

    private fun wordRuns(words: List<Word>, frequency: Int): List<Run> {
        val color = countColor(frequency)
        val result = mutableListOf<Run>()
        words.forEachIndexed { position, word ->
            if (position > 0) result += Run(" ")
            if (independent) {
                result += marking.sample(word.text, frequency, false, list = list(word.form))
                return@forEachIndexed
            }
            result += Run(word.text, color, list = list(word.form)).styled(countStyle(frequency))
            if (options.countMarkers) result += Run(frequency.toString(), color, superscripted = true)
        }
        return result
    }

    /** Phrases on their own, one per line, in their phrase color. */
    private fun phraseRuns(phrases: List<FocusPhrase>): List<Run> {
        val result = mutableListOf<Run>()
        phrases.forEachIndexed { position, phrase ->
            if (position > 0) result += Run("\n")
            if (independent) {
                val forms = Comparison.keys(phrase.text)
                val list = listKeys.firstOrNull { forms in it.third }?.first
                result += marking.sample(phrase.text, phrase.count, true, list = list)
                return@forEachIndexed
            }
            val color = phraseColor(phrase.count)
            result += Run(phrase.text, color).styled(phraseStyle(phrase.count))
            if (options.countMarkers) result += Run(phrase.count.toString(), color, superscripted = true)
        }
        return result
    }

    /** Whether verses on flash cards are colored by word counts even though the comparison counts phrases. */
    private val cardVersesCountWords get() = options.flashcardVerseColoring == FlashcardVerseColoring.WORDS

    /**
     * A verse, marked: counts by color (or highlight) and style, unique beginnings and endings underlined
     * and split off with "/", count markers, and cross-references. With `countingWords`, a phrase
     * comparison's verse is marked as in a word comparison instead.
     */
    fun verse(index: Int, countingWords: Boolean = false): List<Run> {
        val row = comparison.verses[index]
        if (independent) return marking.verse(index, countingWords)
        val text = row.verse.text
        val beginning = if (options.underlineUniqueBeginnings) row.prefix else 0
        val ending = if (options.underlineUniqueEndings) row.words.size - row.suffix else row.words.size
        // "/" marks where the unique beginning ends and the unique ending starts, for the options that are on.
        val boundaries = HashSet<Int>()
        if (options.underlineUniqueBeginnings) boundaries.add(row.prefix)
        if (options.underlineUniqueEndings) boundaries.add(row.words.size - row.suffix)
        val result = mutableListOf<Run>()
        var previous = 0
        // When highlighting phrases, the spaces inside a shared phrase are highlighted too, so it reads as one band.
        var continuingColor: RunColor? = null
        var continuingStyle = CountStyle.PLAIN
        val (lists, continues) = listMarks(row)
        // In phrase mode, each word's phrase: its most preferred one whose color is on, so switching a color
        // off falls back to another shared phrase rather than leaving the word black.
        val marks: List<PhraseMark>? = if (comparison.phraseCandidates.isEmpty() || countingWords) null else
            comparison.phraseCandidates[index].map { candidates ->
                candidates.firstOrNull { phraseColor(it.count) != RunColor.BLACK } ?: candidates.firstOrNull() ?: PhraseMark.unshared
            }.takeIf { it.isNotEmpty() }
        row.words.forEachIndexed { i, word ->
            val gap = text.substring(previous, word.start)
            if (i in boundaries) {
                result += Run(gap.trimEnd())
                result += Run("/ ", underline = true)
            } else {
                result += Run(gap, continuingColor ?: RunColor.BLACK, list = if (continues[i]) lists[i] else null).styled(continuingStyle)
            }
            // In phrase mode a word is colored by the phrase it belongs to, and its marker and references come
            // once, after the last word of each run sharing the same phrase mark.
            val count = marks?.get(i)?.count ?: comparison.counts[word.key] ?: 0
            val endsRun = marks?.let { i + 1 == it.size || it[i + 1] != it[i] } ?: true
            val color = if (marks != null) phraseColor(count) else countColor(count)
            val style = if (marks != null) phraseStyle(count) else countStyle(count)
            result += Run(word.text, color, underline = i < beginning || i >= ending, list = lists[i]).styled(style)
            // Count markers repeat the color's meaning as a number, for color-blind readers and black-and-white printing.
            if (endsRun && options.countMarkers && (if (marks == null) count in 1..3 else count in COLORED_PHRASE_COUNTS)) {
                result += Run(count.toString(), color, superscripted = true)
            }
            continuingColor = if (options.colorStyle == ColorStyle.HIGHLIGHT && marks != null && !endsRun && color.showsCount) color else null
            // A styled phrase is underlined (or italicized) across its spaces too, so it reads as one.
            continuingStyle = if (marks != null && !endsRun) style else CountStyle.PLAIN
            val referenceIsVisible = endsRun && options.showWordReferences &&
                (if (marks == null) count in 2..3 else count in COLORED_PHRASE_COUNTS) &&
                // Counts that would be colored are only black here when their color is switched off.
                !(options.referencesOnlyForColoredWords && color == RunColor.BLACK)
            val other = if (!referenceIsVisible) emptyList() else
                marks?.get(i)?.others ?: comparison.references[word.key].orEmpty().filter { it != index }
            if (other.isNotEmpty()) {
                result += Run("[", subscripted = true)
                other.forEachIndexed { j, target ->
                    if (j > 0) result += Run(", ", subscripted = true)
                    val direction = if (options.directions) (if (target < index) "< " else "> ") else ""
                    // Verses beyond the output limit aren't in the document, so they're named but not linked.
                    result += Run(direction + reference(target), RunColor.DARK_GRAY, subscripted = true,
                        target = if (target in comparison.shown) target else null)
                }
                result += Run("]", subscripted = true)
            }
            previous = word.end
        }
        result += Run(text.substring(previous))
        if (row.words.size in boundaries) result += Run("/", underline = true)
        return result
    }

    /** The front (reference, numbered when that's on) then the marked verse. */
    fun full(index: Int): List<Run> = front(index) + Run(" ") + verse(index) + noteRuns(index)

    /**
     * Explains the count markers. Shown above HTML, RTF and normal PDF exports when markers are on, but not
     * on flash cards or Anki cards, where it would break the one-verse-per-card layout.
     */
    fun legend(): List<Run> {
        if (independent) return marking.key()
        // In phrase mode the counts are of phrases, and unshared phrases (most of the text) stay black and unmarked.
        val phrases = comparison.unit != ComparisonUnit.Words
        val runs = mutableListOf(Run(if (phrases) "Key (phrases): " else "Key: "))
        if (!phrases) runs += listOf(Run("once", countColor(1)).styled(countStyle(1)), Run("1", countColor(1), superscripted = true), Run(" · "))
        runs += listOf(
            Run("twice", countColor(2)).styled(countStyle(2)), Run("2", countColor(2), superscripted = true), Run(" · "),
            Run("three times", countColor(3)).styled(countStyle(3)), Run("3", countColor(3), superscripted = true),
        )
        if (phrases) runs += listOf(Run(" · "), Run("four times", phraseColor(4)).styled(phraseStyle(4)), Run("4", phraseColor(4), superscripted = true))
        runs += Run(when {
            phrases -> " · unshared or five or more times: ${if (options.colorWords) "black, " else ""}unmarked"
            options.colorWords -> " · four or more times: black, unmarked"
            else -> " · four or more times: unmarked"
        })
        return runs
    }

    /** The verses as styled paragraphs: the legend (when markers are on), then each shown verse. */
    fun previewBlocks(isCancelled: () -> Boolean = { false }): List<StyledBlock> {
        val blocks = mutableListOf<StyledBlock>()
        if (options.titlePage) blocks += StyledBlock(titleRuns(), spacingAfter = 1.0)
        if (showLegend || options.titlePage) blocks += StyledBlock(legend(), spacingAfter = 1.0)
        for (index in comparison.shown) {
            if (isCancelled()) break
            blocks += StyledBlock(full(index), spacingAfter = 1.0)
        }
        return blocks
    }

    // HTML

    fun htmlRuns(runs: List<Run>, links: Boolean): String = runs.joinToString("") { run ->
        var value = escapeHTML(run.text).replace("\n", "<br>")
        if (run.thickUnderline) value = "<span style=\"text-decoration:underline;text-decoration-thickness:.14em\">$value</span>"
        if (run.bold) value = "<strong>$value</strong>"
        if (run.italic) value = "<em>$value</em>"
        if (run.doubleUnderline) value = "<span style=\"text-decoration:underline double\">$value</span>"
        if (run.underline) value = "<u>$value</u>"
        val background = background(run)?.let { ";background-color:${it.css}" } ?: ""
        value = "<span style=\"color:${color(run).hex}$background\">$value</span>"
        if (links && run.target != null) value = "<a href=\"#verse-${run.target}\">$value</a>"
        if (run.subscripted) value = "<sub>$value</sub>"
        if (run.superscripted) value = "<sup>$value</sup>"
        value
    }

    /** Rendering stops early once `isCancelled` (a superseded preview) returns true. */
    fun html(isCancelled: () -> Boolean = { false }): String {
        var body = comparison.shown.asSequence().takeWhile { !isCancelled() }
            .joinToString("\n") { "<p id=\"verse-$it\">${htmlRuns(full(it), options.htmlLinks)}</p>" }
        if (showLegend || options.titlePage) body = "<p class=\"legend\">${htmlRuns(legend(), false)}</p>\n$body"
        if (options.titlePage) body = "<header>${htmlRuns(titleRuns(), false)}</header>\n$body"
        return htmlPage(escapeHTML(title),
            "body{font-family:Georgia,serif;font-size:${options.htmlSize}pt;line-height:1.65;max-width:60em;margin:2em auto;padding:0 1em;color:black;background:white}sub,sup{font-size:58%}sup{line-height:0}.legend{font-size:85%}header+.legend{break-after:page}a{color:inherit}p{margin:0 0 1em}p:target{outline:2px solid #9bbbaa} @media print{body{margin:0;max-width:none}}",
            body)
    }

    // RTF

    /** The RTF header and the color table's indices: text colors, then count highlights, then word lists (each blended with white). */
    private inner class RtfWriter(private val links: Boolean) {
        private val highlightIndex = HashMap<Int, Int>()
        private val listBase: Int
        val out = StringBuilder()
        private val extra = linkedMapOf<RgbColor, Int>()
        private var insertAt = 0
        private fun index(color: RgbColor) = extra.getOrPut(color) { listBase + listColors.size + extra.size }

        init {
            highlights.forEachIndexed { color, highlight -> if (highlight != null) highlightIndex[color] = palette.size + highlightIndex.size + 1 }
            listBase = palette.size + highlightIndex.size + 1
            val table = (palette + highlights.filterNotNull().map { it.onWhite() } + listColors.map { it.onWhite() })
                .joinToString("") { "\\red${RgbColor.byte(it.red)}\\green${RgbColor.byte(it.green)}\\blue${RgbColor.byte(it.blue)};" }
            out.append("{\\rtf1\\ansi\\deff0{\\fonttbl{\\f0 Georgia;}}{\\colortbl;$table}\\uc1\n")
            insertAt = out.lastIndexOf("}\\uc1")
        }

        fun runs(runs: List<Run>, size: Double) {
            for (run in runs) {
                var value = escape(run.text)
                if (links && run.target != null) value = "{\\field{\\*\\fldinst HYPERLINK \\\\l \"verse${run.target}\"}{\\fldrslt $value}}"
                val script = if (run.subscripted) "\\sub" else if (run.superscripted) "\\super" else ""
                // \cb is the background TextEdit and Cocoa read; \chcbpat is the shading Word reads.
                val shade = (run.fill?.onWhite()?.let(::index) ?: run.list?.let { listBase + it } ?: highlightIndex[run.color.ordinal])?.let { "\\cb$it\\chcbpat$it" } ?: ""
                val underline = if (run.thickUnderline) "\\ulth" else if (run.doubleUnderline) "\\uldb" else if (run.underline) "\\ul" else ""
                out.append("{\\f0\\fs${Math.round(run.fontSize(size) * 2)}\\cf${run.ink?.let(::index) ?: (run.color.ordinal + 1)}$shade")
                    .append(if (run.bold) "\\b" else "").append(if (run.italic) "\\i" else "").append(underline).append(script)
                    .append(' ').append(value).append('}')
            }
        }

        fun finish(): String {
            if (extra.isNotEmpty()) out.insert(insertAt, extra.keys.joinToString("") {
                "\\red${RgbColor.byte(it.red)}\\green${RgbColor.byte(it.green)}\\blue${RgbColor.byte(it.blue)};"
            })
            return out.append('}').toString()
        }

        private fun escape(text: String): String {
            val result = StringBuilder(text.length)
            for (unit in text) {
                when (unit.code) {
                    92 -> result.append("\\\\")
                    123 -> result.append("\\{")
                    125 -> result.append("\\}")
                    10 -> result.append("\\line ")
                    in 0..127 -> result.append(unit)
                    else -> result.append("\\u").append(unit.code.toShort()).append('?')
                }
            }
            return result.toString()
        }
    }

    fun rtf(isCancelled: () -> Boolean = { false }): String {
        val writer = RtfWriter(options.rtfLinks)
        if (options.titlePage) {
            writer.runs(titleRuns(), options.rtfSize)
            writer.out.append("\\par ")
        }
        if (showLegend || options.titlePage) {
            writer.out.append("\\pard\\sa180 ")
            writer.runs(legend(), options.rtfSize)
            writer.out.append("\\par\n")
        }
        if (options.titlePage) writer.out.append("\\page ")
        for (index in comparison.shown) {
            if (isCancelled()) break
            writer.out.append("\\pard\\sa180 {\\*\\bkmkstart verse$index}{\\*\\bkmkend verse$index}")
            writer.runs(full(index), options.rtfSize)
            writer.out.append("\\par\n")
        }
        return writer.finish()
    }

    // Concordance

    /** Where an entry's word occurs: "John 3:16; Romans 5:8 (×2)". */
    fun concordanceReferences(entry: ConcordanceEntry): String =
        entry.verses.joinToString("; ") { if (it.times > 1) "${reference(it.verse)} (×${it.times})" else reference(it.verse) }

    /** One entry: the word in bold and in its count color (as in the verse exports), then its count and references. */
    fun concordanceRuns(entry: ConcordanceEntry): List<Run> {
        // Phrases take the phrase colors (shared twice to four times), as in the verse exports.
        if (independent) return buildList {
            addAll(marking.sample(entry.word, entry.count, indexPhrases, index = true).map {
                if (it.text == entry.word) it.copy(wordKey = entry.comparisonKey ?: entry.word.lowercase().takeIf { !indexPhrases }) else it
            })
            add(Run(" (${entry.count}): "))
            entry.verses.forEachIndexed { i, occurrence ->
                if (i > 0) add(Run("; "))
                add(Run(reference(occurrence.verse), target = occurrence.verse))
                if (occurrence.times > 1) add(Run(" (×${occurrence.times})"))
            }
        }
        val words = comparison.unit == ComparisonUnit.Words
        val color = if (words) countColor(entry.count) else phraseColor(entry.count)
        val style = if (words) countStyle(entry.count) else phraseStyle(entry.count)
        return listOf(Run(entry.word, color, bold = true).styled(style), Run(" (${entry.count}): " + concordanceReferences(entry)))
    }

    /** Title, summary, letter headings and entries as styled paragraphs, for previews, RTF and PDF. */
    fun concordanceBlocks(concordance: Concordance = index(), isCancelled: () -> Boolean = { false }): List<StyledBlock> {
        val blocks = mutableListOf(
            StyledBlock(listOf(Run(concordance.title, bold = true)), scale = 1.8, spacingAfter = 0.2),
            StyledBlock(listOf(Run(concordance.summary(locale), RunColor.DARK_GRAY)), spacingAfter = 0.6),
        )
        for (section in concordance.sections) {
            if (isCancelled()) break
            blocks += StyledBlock(listOf(Run(section.title, bold = true)), scale = 1.4, spacingBefore = 0.6, spacingAfter = 0.3)
            for (entry in section.entries) blocks += StyledBlock(concordanceRuns(entry), spacingAfter = 0.25, hangingIndent = true)
        }
        return blocks
    }

    fun concordanceHtml(isCancelled: () -> Boolean = { false }): String {
        val concordance = index()
        val sections = concordance.sections
        val body = StringBuilder("<h1>${concordance.title}</h1>\n<p class=\"summary\">${escapeHTML(concordance.summary(locale))}</p>\n")
        body.append("<nav>").append(sections.indices.joinToString(" ") { "<a href=\"#section-$it\">${escapeHTML(sections[it].title)}</a>" }).append("</nav>\n")
        sections.forEachIndexed { i, section ->
            body.append("<h2 id=\"section-$i\">${escapeHTML(section.title)}</h2>\n")
            for (entry in section.entries) {
                if (isCancelled()) break
                body.append("<p>${htmlRuns(concordanceRuns(entry), false)}</p>\n")
            }
        }
        return htmlPage(concordance.title,
            "body{font-family:Georgia,serif;font-size:${options.htmlSize}pt;line-height:1.5;max-width:60em;margin:2em auto;padding:0 1em;color:black;background:white}h1{font-size:180%;margin:0 0 .2em}h2{font-size:140%;margin:1.2em 0 .3em;border-bottom:1px solid #ccc}.summary{color:#555}nav{margin:.5em 0 1em}nav a{margin-right:.4em}a{color:inherit}p{margin:0 0 .4em;padding-left:1.5em;text-indent:-1.5em} @media print{body{margin:0;max-width:none}nav{display:none}}",
            body.toString())
    }

    /** The concordance's paragraphs as RTF, at the RTF text size. */
    fun concordanceRtf(isCancelled: () -> Boolean = { false }): String {
        val size = options.rtfSize
        val writer = RtfWriter(links = false)
        fun twips(points: Double) = Math.round(points * 20)
        for (block in concordanceBlocks(isCancelled = isCancelled)) {
            writer.out.append("\\pard\\sb${twips(size * block.spacingBefore)}\\sa${twips(size * block.spacingAfter)}")
            if (block.hangingIndent) writer.out.append("\\li${twips(size * 1.5)}\\fi-${twips(size * 1.5)}")
            writer.out.append(' ')
            writer.runs(block.runs, size * block.scale)
            writer.out.append("\\par\n")
        }
        return writer.finish()
    }

    /**
     * One row per word: Word, Occurrences, Verses, References. UTF-8 with a byte-order mark so Excel reads
     * curly apostrophes correctly; Windows line endings per RFC 4180.
     */
    fun concordanceCsv(): ByteArray {
        val concordance = index()
        val rows = mutableListOf((if (concordance.phrases) "Phrase" else "Word") + ",Occurrences,Verses,References")
        for (entry in concordance.entries) {
            rows += listOf(entry.word, entry.count.toString(), entry.verses.size.toString(), concordanceReferences(entry)).joinToString(",", transform = ::csvField)
        }
        return ("\uFEFF" + rows.joinToString("\r\n") + "\r\n").toByteArray(Charsets.UTF_8)
    }

    companion object {
        private fun htmlPage(title: String, style: String, body: String) =
            "<!doctype html><html lang=\"en\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"><title>$title</title><style>\n" +
                "$style\n</style></head><body>$body</body></html>"

        /** Phrase comparisons color shared phrases used two to four times. */
        val COLORED_PHRASE_COUNTS = 2..PhraseMark.MOST_LISTED

        /**
         * Quotes a CSV field when needed. Spreadsheet apps treat cells starting with = + - @ as formulas;
         * book names come from Bible files, which may be untrusted, so such cells get a leading apostrophe.
         */
        fun csvField(value: String): String {
            var result = value
            if (result.isNotEmpty() && result[0] in "=+-@\t\r") result = "'$result"
            if (result.any { it in ",\"\r\n" }) result = "\"" + result.replace("\"", "\"\"") + "\""
            return result
        }
    }
}
