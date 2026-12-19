package org.versecomparer.core

/** A count's independent color, emphasis, and custom annotations. */
data class CountMark(val enabled: Boolean, val ink: RgbColor, val fill: RgbColor, val opacity: Double, val style: CountStyle)

fun Options.countMark(n: Int, phrase: Boolean): CountMark = if (phrase) when (n) {
    2 -> CountMark(phraseTwo, phraseOrange, phrasePeach, phraseTwoOpacity, phraseStyleTwo)
    3 -> CountMark(phraseThree, phraseTeal, phraseMint, phraseThreeOpacity, phraseStyleThree)
    else -> CountMark(phraseFour, phrasePurple, phraseLavender, phraseFourOpacity, phraseStyleFour)
} else when (n) {
    1 -> CountMark(colorOnce, blue, highlightOnce, highlightOnceOpacity, styleOnce)
    2 -> CountMark(colorTwice, green, highlightTwice, highlightTwiceOpacity, styleTwice)
    else -> CountMark(colorThreeTimes, red, highlightThreeTimes, highlightThreeTimesOpacity, styleThreeTimes)
}

fun Options.withCount(n: Int, phrase: Boolean, m: CountMark): Options = with(m) {
    if (phrase) when (n) {
        2 -> this@withCount.copy(phraseTwo = enabled, phraseOrange = ink, phrasePeach = fill, phraseTwoOpacity = opacity, phraseStyleTwo = style)
        3 -> this@withCount.copy(phraseThree = enabled, phraseTeal = ink, phraseMint = fill, phraseThreeOpacity = opacity, phraseStyleThree = style)
        else -> this@withCount.copy(phraseFour = enabled, phrasePurple = ink, phraseLavender = fill, phraseFourOpacity = opacity, phraseStyleFour = style)
    } else when (n) {
        1 -> this@withCount.copy(colorOnce = enabled, blue = ink, highlightOnce = fill, highlightOnceOpacity = opacity, styleOnce = style)
        2 -> this@withCount.copy(colorTwice = enabled, green = ink, highlightTwice = fill, highlightTwiceOpacity = opacity, styleTwice = style)
        else -> this@withCount.copy(colorThreeTimes = enabled, red = ink, highlightThreeTimes = fill, highlightThreeTimesOpacity = opacity, styleThreeTimes = style)
    }
}

private fun RgbColor.over(bottom: RgbColor?): RgbColor {
    if (bottom == null || alpha >= 1) return this
    val under = bottom.alpha * (1 - alpha)
    val a = alpha + under
    if (a == 0.0) return this
    return RgbColor((red * alpha + bottom.red * under) / a, (green * alpha + bottom.green * under) / a,
        (blue * alpha + bottom.blue * under) / a, a)
}

private fun RgbColor.readable(): RgbColor {
    var c = onWhite()
    while (ShadowColorMode.contrasting(c) == RgbColor.black)
        c = RgbColor(c.red * .94, c.green * .94, c.blue * .94)
    return c
}

private data class Layer(val rank: Int, val style: CountStyle, val ink: RgbColor?, val fill: RgbColor?, val lines: Int)

/** Resolve each visual attribute independently. Lower-ranked translucent backgrounds remain visible. */
class Marking(private val docs: Documents) {
    private val o = docs.options
    private val comparison = docs.comparison
    private val order = o.priority
    private fun rank(group: Int, count: Int = 0) = order.indexOf(priorityGroups[group] +
        if (o.splitCountPriorities && count != 0) " · ${count}×" else "")

    private fun layer(rank: Int, style: CountStyle, color: RgbColor?, mode: ColorStyle, lines: Int = 1) =
        Layer(rank, style, color?.takeIf { o.useColors && mode == ColorStyle.TEXT },
            color?.takeIf { o.useColors && mode == ColorStyle.HIGHLIGHT }, lines)

    private fun counted(n: Int, phrase: Boolean): Layer {
        val m = o.countMark(n, phrase)
        val mode = if (phrase) o.phraseColorStyle else o.colorStyle
        val opacity = if (phrase) (if (o.separatePhraseOpacity) m.opacity else o.phraseOpacity) else o.opacity(m.opacity)
        val color = if (mode == ColorStyle.TEXT) m.ink else m.fill.withAlpha(opacity.coerceIn(.1, 1.0))
        return layer(rank(if (phrase) 3 else 4, n), m.style, color.takeIf { m.enabled }, mode, if (phrase) 3 else 2)
    }

    private val words = (1..3).associateWith { counted(it, false) }
    private val phrases = (2..4).associateWith { counted(it, true) }
    private val lists = o.wordLists.indices.map {
        val list = o.listLeader(it)
        val c = list.color.withAlpha(list.opacity.coerceIn(.1, 1.0))
        layer(rank(0), o.wordLists[it].markers, if (list.colorStyle == ColorStyle.TEXT) c.readable() else c, list.colorStyle)
    }
    private val opening = layer(rank(1), o.openingStyle, o.openingColor.takeIf { o.openingColored }, o.openingMode)
    private val closing = if (o.uniqueEndingMatchesBeginning) opening.copy(rank = rank(2)) else
        layer(rank(2), o.closingStyle, o.closingColor.takeIf { o.closingColored }, o.closingMode)

    private fun styled(text: String, vararg layers: Layer?): Run {
        val ordered = layers.filterNotNull().sortedByDescending { it.rank }
        val line = ordered.lastOrNull { it.style.underline }?.lines
        var fill: RgbColor? = null
        for (item in ordered) item.fill?.let { fill = it.over(fill) }
        return Run(text, bold = ordered.any { it.style.bold }, italic = ordered.any { it.style.italic },
            underline = line == 1, doubleUnderline = line == 2, thickUnderline = line == 3,
            ink = ordered.lastOrNull { it.ink != null }?.ink, fill = fill)
    }

    private fun MutableList<Run>.open(style: CountStyle?) {
        if (style?.bookends == true && style.opening.isNotEmpty()) add(Run(style.opening))
    }
    private fun MutableList<Run>.close(style: CountStyle?) {
        if (style == null) return
        if (style.bookends && style.closing.isNotEmpty()) add(Run(style.closing))
        if (style.superscript.isNotEmpty()) add(Run(style.superscript, superscripted = true))
        if (style.subscript.isNotEmpty()) add(Run(style.subscript, subscripted = true))
    }

    private fun marker(count: Int, phrase: Boolean): Run? {
        if (!(if (phrase) o.phraseMarkers else o.countMarkers)) return null
        val layer = (if (phrase) phrases else words)[count] ?: return null
        val below = if (phrase) o.phraseBelow else o.markerBelow
        val letters = if (phrase) o.phraseLetters else o.markerLetters
        return Run(if (letters) "ABCD"[count - 1].toString() else count.toString(),
            subscripted = below, superscripted = !below, ink = layer.ink, fill = layer.fill)
    }

    fun sample(text: String, count: Int, phrase: Boolean, index: Boolean = false, list: Int? = null): List<Run> = buildList {
        val layer = if (phrase) phrases[count]?.takeIf { o.markPhrases == true } else words[count]?.takeIf { o.markWords }
        val item = list?.let { lists[it] }
        open(item?.style)
        open(layer?.style)
        val run = styled(text, layer, item)
        add(if (index) run.copy(bold = true) else run)
        close(layer?.style)
        if (layer != null && !index) marker(count, phrase)?.let(::add)
        close(item?.style)
    }

    fun edge(text: String, first: Boolean) = styled(text, if (first) opening.takeIf { o.underlineUniqueBeginnings }
        else closing.takeIf { o.underlineUniqueEndings })

    fun key(): List<Run> = buildList {
        if (o.markWords) {
            add(Run("Word frequency  ", bold = true))
            for (n in 1..3) { addAll(sample("${n}×", n, false)); add(Run("  ")) }
        }
        if (o.markPhrases == true) {
            add(Run("Shared phrases  ", bold = true))
            for (n in 2..4) { addAll(sample("${n}×", n, true)); add(Run("  ")) }
        }
        if (o.underlineUniqueBeginnings) { add(edge("Opening words" + o.openingDivider, true)); add(Run("  ")) }
        if (o.underlineUniqueEndings) { add(edge((if (o.uniqueEndingMatchesBeginning) o.openingDivider else o.closingDivider) + "Closing words", false)); add(Run("  ")) }
        if (o.markWords && o.showWordReferences || o.markPhrases == true && o.phraseReferences)
            add(Run("[Other verses]  ", RunColor.DARK_GRAY))
        o.wordLists.indices.filter { o.wordLists[it].enabled }.groupBy { o.listLeader(it).id }.values.forEach { group ->
            add(styled(group.joinToString(" + ") { o.wordLists[it].name }, lists[group.first()]))
            add(Run("  "))
        }
    }

    fun verse(index: Int, countingWords: Boolean): List<Run> = buildList {
        val row = comparison.verses[index]
        val text = row.verse.text
        val start = if (o.underlineUniqueBeginnings) row.prefix else 0
        val end = row.words.size - if (o.underlineUniqueEndings) row.suffix else 0
        val (listed, continues) = docs.listMarks(row)
        val marks = comparison.phraseCandidates.getOrNull(index)?.takeIf { o.markPhrases == true && !countingWords }?.map { candidates ->
            candidates.firstOrNull { it.count in 2..4 && o.countMark(it.count, true).enabled } ?: candidates.firstOrNull()
        }
        var prev = 0
        var phraseStart = 0
        val gathered = linkedMapOf<String, List<Int>>()
        fun refs(targets: List<Int>) {
            add(Run("[", subscripted = true))
            targets.forEachIndexed { j, target ->
                if (j > 0) add(Run(", ", subscripted = true))
                val arrow = if (!o.directions) "" else if (target < index) "< " else "> "
                add(Run(arrow + docs.reference(target), RunColor.DARK_GRAY, subscripted = true, target = target.takeIf { it in comparison.shown }))
            }
            add(Run("]", subscripted = true))
        }
        fun divider(i: Int): String = listOfNotNull(
            o.openingDivider.takeIf { i == start && o.underlineUniqueBeginnings },
            (if (o.uniqueEndingMatchesBeginning) o.openingDivider else o.closingDivider).takeIf { i == end && o.underlineUniqueEndings }
        ).distinct().joinToString("")
        row.words.forEachIndexed { i, word ->
            val count = comparison.counts.getValue(word.key)
            val w = words[count]?.takeIf { o.markWords }
            val mark = marks?.get(i)
            val p = mark?.let { phrases[it.count] }
            val last = mark != null && mark != marks.getOrNull(i + 1)
            if (mark == null || mark != marks.getOrNull(i - 1)) phraseStart = i
            val item = listed[i]?.let { lists[it] }
            val gap = text.substring(prev, word.start)
            val div = divider(i)
            if (div.isNotEmpty()) {
                add(Run(gap.trimEnd()))
                add(Run("$div ", underline = true))
            } else if (gap.isNotEmpty()) {
                add(styled(gap, p?.takeIf { phraseStart < i }, item?.takeIf { continues[i] },
                    opening.takeIf { i in 1 until start }, closing.takeIf { i > end }))
            }
            if (phraseStart == i) open(p?.style)
            if (!continues[i] || listed.getOrNull(i - 1) != listed[i]) open(item?.style)
            open(w?.style)
            add(styled(word.text, w, p, item, opening.takeIf { i < start }, closing.takeIf { i >= end }).copy(wordKey = word.key))
            close(w?.style)
            val wm = w?.let { marker(count, false) }
            val pm = if (last && p != null) marker(mark.count, true) else null
            val wordWins = w != null && (p == null || w.rank < p.rank)
            val phraseWins = pm != null && (!wordWins || wm == null)
            if (!phraseWins) wm?.let(::add)
            if (continues.getOrNull(i + 1) != true || listed.getOrNull(i + 1) != listed[i]) close(item?.style)
            if (last) close(p?.style)
            if (phraseWins) pm?.let(::add)
            val wr = if (w != null && count >= 2 && o.showWordReferences && (!o.referencesOnlyForColoredWords || o.countMark(count, false).enabled))
                comparison.references[word.key].orEmpty().filter { it != index } else emptyList()
            val pr = if (last && p != null && o.phraseReferences && (!o.phraseColoredOnly || o.countMark(mark.count, true).enabled)) mark.others else emptyList()
            val useWord = pr.isEmpty() || wordWins && wr.isNotEmpty()
            val targets = if (useWord) wr else pr
            if (targets.isNotEmpty()) {
                val label = if (useWord) word.text else text.substring(row.words[phraseStart].start, word.end)
                if (o.endReferences) gathered[label] = targets else refs(targets)
            }
            prev = word.end
        }
        add(Run(text.substring(prev)))
        divider(row.words.size).takeIf { it.isNotEmpty() }?.let { add(Run(it, underline = true)) }
        gathered.forEach { (label, targets) -> add(Run("\n$label ", italic = true)); refs(targets) }
    }
}

val builtInStyles by lazy {
    val print = CountStyle(bookends = true)
    mapOf(
        "Standard" to Options(),
        "Easy reading" to Options(showWordReferences = false, phraseReferences = false, openingDivider = "", closingDivider = ""),
        "References at end" to Options(endReferences = true),
        "Highlighter" to Options(colorStyle = ColorStyle.HIGHLIGHT),
        "Print" to Options(useColors = false, countMarkers = true, phraseMarkers = true,
            phraseStyleTwo = print, phraseStyleThree = print, phraseStyleFour = print)
    )
}

fun Options.withMarking(style: Options): Options = copy(
    markWords = style.markWords,
    useColors = style.useColors,
    uniqueEndingMatchesBeginning = style.uniqueEndingMatchesBeginning,
    endReferences = style.endReferences,
    markerLetters = style.markerLetters,
    markerBelow = style.markerBelow,
    phraseLetters = style.phraseLetters,
    phraseBelow = style.phraseBelow,
    phraseMarkers = style.phraseMarkers,
    splitCountPriorities = style.splitCountPriorities,
    phraseReferences = style.phraseReferences,
    phraseColoredOnly = style.phraseColoredOnly,
    phraseTwo = style.phraseTwo,
    phraseThree = style.phraseThree,
    phraseFour = style.phraseFour,
    priorityOrder = style.priorityOrder,
    detailedPriorityOrder = style.detailedPriorityOrder,
    phraseColorStyle = style.phraseColorStyle,
    phraseOrange = style.phraseOrange,
    phraseTeal = style.phraseTeal,
    phrasePurple = style.phrasePurple,
    phrasePeach = style.phrasePeach,
    phraseMint = style.phraseMint,
    phraseLavender = style.phraseLavender,
    openingColor = style.openingColor,
    closingColor = style.closingColor,
    phraseStyleTwo = style.phraseStyleTwo,
    phraseStyleThree = style.phraseStyleThree,
    phraseStyleFour = style.phraseStyleFour,
    openingStyle = style.openingStyle,
    closingStyle = style.closingStyle,
    openingDivider = style.openingDivider,
    closingDivider = style.closingDivider,
    openingColored = style.openingColored,
    closingColored = style.closingColored,
    openingMode = style.openingMode,
    closingMode = style.closingMode,
    phraseOpacity = style.phraseOpacity,
    phraseTwoOpacity = style.phraseTwoOpacity,
    phraseThreeOpacity = style.phraseThreeOpacity,
    phraseFourOpacity = style.phraseFourOpacity,
    directions = style.directions,
    showWordReferences = style.showWordReferences,
    countMarkers = style.countMarkers,
    colorWords = style.colorWords,
    underlineUniqueBeginnings = style.underlineUniqueBeginnings,
    underlineUniqueEndings = style.underlineUniqueEndings,
    blue = style.blue,
    green = style.green,
    red = style.red,
    colorOnce = style.colorOnce,
    colorTwice = style.colorTwice,
    colorThreeTimes = style.colorThreeTimes,
    styleOnce = style.styleOnce,
    styleTwice = style.styleTwice,
    styleThreeTimes = style.styleThreeTimes,
    styleFourTimes = style.styleFourTimes,
    colorStyle = style.colorStyle,
    highlightOnce = style.highlightOnce,
    highlightTwice = style.highlightTwice,
    highlightThreeTimes = style.highlightThreeTimes,
    highlightFourTimes = style.highlightFourTimes,
    highlightOpacity = style.highlightOpacity,
    separateHighlightOpacities = style.separateHighlightOpacities,
    highlightOnceOpacity = style.highlightOnceOpacity,
    highlightTwiceOpacity = style.highlightTwiceOpacity,
    highlightThreeTimesOpacity = style.highlightThreeTimesOpacity,
    highlightFourTimesOpacity = style.highlightFourTimesOpacity,
    referencesOnlyForColoredWords = style.referencesOnlyForColoredWords,
)
