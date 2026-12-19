package org.versecomparer.core

import java.util.Locale
import java.util.UUID
import kotlin.math.pow

/** An error whose message is shown to the user as is. */
class AppFailure(message: String, cause: Throwable? = null) : Exception(message, cause)

/** An sRGB color with components from 0 to 1, replacing NSColor in the platform-independent core. */
data class RgbColor(val red: Double, val green: Double, val blue: Double, val alpha: Double = 1.0) {
    fun withAlpha(alpha: Double) = copy(alpha = alpha)

    /** "#rrggbb", ignoring alpha. */
    val hex: String get() = String.format(Locale.ROOT, "#%02x%02x%02x", byte(red), byte(green), byte(blue))

    /** A CSS color: hex when solid, rgba() when partly transparent. */
    val css: String get() = if (alpha >= 1) hex else
        String.format(Locale.ROOT, "rgba(%d,%d,%d,%.2f)", byte(red), byte(green), byte(blue), alpha)

    /** RTF has no transparency, so a partly transparent color is blended with white, which looks the same on a white page. */
    fun onWhite() = RgbColor(red * alpha + 1 - alpha, green * alpha + 1 - alpha, blue * alpha + 1 - alpha)

    /** As a packed Android color int (0xAARRGGBB). */
    val argb: Int get() = (Math.round(alpha.coerceIn(0.0, 1.0) * 255).toInt() shl 24) or
        (byte(red) shl 16) or (byte(green) shl 8) or byte(blue)

    companion object {
        fun byte(component: Double): Int = Math.round(component * 255).toInt().coerceIn(0, 255)
        fun rgb255(red: Int, green: Int, blue: Int) = RgbColor(red / 255.0, green / 255.0, blue / 255.0)
        val black = RgbColor(0.0, 0.0, 0.0)
        val white = RgbColor(1.0, 1.0, 1.0)
        /** NSColor.darkGray: one-third white. */
        val darkGray = RgbColor(1.0 / 3, 1.0 / 3, 1.0 / 3)
    }
}

/** An enum saved under a display name, as the Swift app's String raw values. */
interface RawValued { val rawValue: String }

inline fun <reified T> rawValueOf(raw: String): T? where T : Enum<T>, T : RawValued =
    enumValues<T>().firstOrNull { it.rawValue == raw }

enum class FlashcardScaling(override val rawValue: String) : RawValued {
    OFF("Off"), FRONT("Front only"), BACK("Back only"), BOTH("Front and back");
    val scalesFront get() = this == FRONT || this == BOTH
    val scalesBack get() = this == BACK || this == BOTH
}

enum class ColorStyle(override val rawValue: String) : RawValued { TEXT("Text color"), HIGHLIGHT("Highlight") }

enum class ShadowColorMode(override val rawValue: String) : RawValued {
    CUSTOM("Custom color"),
    /** Black or white, whichever contrasts more with each piece of text (so dark text gets a light shadow). */
    CONTRASTING("Contrast with text");

    companion object {
        /** Black or white, whichever has the higher WCAG contrast ratio against `text`. */
        fun contrasting(text: RgbColor): RgbColor {
            fun linear(c: Double) = if (c <= 0.04045) c / 12.92 else ((c + 0.055) / 1.055).pow(2.4)
            val luminance = 0.2126 * linear(text.red) + 0.7152 * linear(text.green) + 0.0722 * linear(text.blue)
            // Contrast against black is (L + 0.05) / 0.05, against white 1.05 / (L + 0.05).
            return if ((luminance + 0.05) / 0.05 >= 1.05 / (luminance + 0.05)) RgbColor.black else RgbColor.white
        }
    }
}

enum class BackgroundFit(override val rawValue: String) : RawValued {
    /** The image's real size: cropped by the page edges when bigger, with blank margins when smaller. */
    ACTUAL_SIZE("Actual size"),
    /** As large as possible while showing the whole image; proportions kept. */
    SCALE_TO_FIT("Scale to fit"),
    /** Exactly the page's size; proportions change if they don't match the page. */
    STRETCH_TO_FIT("Stretch to fit"),
    /** The page's width or height; proportions kept, so the other direction may be cropped or have margins. */
    FIT_WIDTH("Fit width"), FIT_HEIGHT("Fit height");

    /** The rectangle, centered on the page, an image of the given natural size is drawn into. */
    fun rect(naturalWidth: Double, naturalHeight: Double, pageWidth: Double, pageHeight: Double): PdfRect {
        val factor = when (this) {
            ACTUAL_SIZE -> 1.0
            FIT_WIDTH -> pageWidth / naturalWidth
            FIT_HEIGHT -> pageHeight / naturalHeight
            SCALE_TO_FIT -> minOf(pageWidth / naturalWidth, pageHeight / naturalHeight)
            STRETCH_TO_FIT -> return PdfRect(0.0, 0.0, pageWidth, pageHeight)
        }
        val width = naturalWidth * factor
        val height = naturalHeight * factor
        return PdfRect((pageWidth - width) / 2, (pageHeight - height) / 2, width, height)
    }
}

enum class FlashcardVerseColoring(override val rawValue: String) : RawValued { PHRASES("Shared phrases"), WORDS("Words") }

/** How the words of one count are styled, on top of (or instead of) their color. */
data class CountStyle(val bold: Boolean = false, val italic: Boolean = false, val underline: Boolean = false,
                      val bookends: Boolean = false, val opening: String = "(", val closing: String = ")",
                      val superscript: String = "", val subscript: String = "") {
    companion object { val PLAIN = CountStyle() }
}

enum class CardContent(override val rawValue: String) : RawValued {
    RARE("Rare words"), SHARED("Shared phrases"),
    UNIQUE_WORDS("Unique words"),
    WORDS_USED_TWICE("Words used twice"),
    WORDS_USED_THREE_TIMES("Words used three times"),
    VERSE_TEXT("Verse text"),
    /** The verse text after its reference. */
    WHOLE_VERSE("Whole verse"),
    UNIQUE_BEGINNING("Unique beginning"),
    VERSE_REFERENCE("Verse reference"),
    UNIQUE_ENDING("Unique ending"),
    /** Shared phrases, from a phrase comparison: one card per phrase, listing every verse it occurs in. */
    PHRASES_USED_TWICE("Phrases used twice"),
    PHRASES_USED_THREE_TIMES("Phrases used three times"),
    PHRASES_USED_FOUR_TIMES("Phrases used four times"),
    ALL_PHRASES("All shared phrases");

    /** The sides that show a whole verse. */
    val showsVerse get() = this == VERSE_TEXT || this == WHOLE_VERSE
    val wordFrequency: Int? get() = when (this) {
        UNIQUE_WORDS -> 1
        WORDS_USED_TWICE -> 2
        WORDS_USED_THREE_TIMES -> 3
        else -> null
    }
    /** How many times a phrase on this side occurs: exactly two, three or four, or any shared count. */
    val phraseCounts: IntRange? get() = when (this) {
        PHRASES_USED_TWICE -> 2..2
        PHRASES_USED_THREE_TIMES -> 3..3
        PHRASES_USED_FOUR_TIMES -> 4..4
        ALL_PHRASES -> 2..Int.MAX_VALUE
        else -> null
    }
    /** Whether this side makes one card per word or phrase rather than one per verse. */
    val isFocused get() = this == RARE || this == SHARED || wordFrequency != null || phraseCounts != null
}

/** A named list of words and phrases (one per entry) highlighted in one color wherever they occur. */
data class WordList(
    val name: String,
    val entries: List<String>,
    val color: RgbColor,
    val opacity: Double = 1.0,
    val enabled: Boolean = true,
    /** Another list whose color (and opacity) this one shares, so several lists highlight in one color. */
    val sharesColorWith: String? = null,
    /** The built-in list this came from, if any (its resource name). */
    val builtIn: String? = null,
    val id: String = UUID.randomUUID().toString().uppercase(Locale.ROOT),
    val colorStyle: ColorStyle = ColorStyle.HIGHLIGHT,
    val markers: CountStyle = CountStyle.PLAIN,
) {
    /** The entries as comparison keys: single words, and phrases of two or more words. */
    val keys: Keys by lazy {
        val words = mutableSetOf<String>()
        val phrases = mutableListOf<List<String>>()
        for (entry in entries) {
            val keys = Comparison.keys(entry)
            if (keys.size == 1) words.add(keys[0]) else if (keys.size > 1) phrases.add(keys)
        }
        Keys(words, phrases)
    }
    data class Keys(val words: Set<String>, val phrases: List<List<String>>)

    companion object {
        /** Shown with the built-in lists, which were sorted by software and so aren't authoritative. */
        const val BUILT_IN_NOTE = "The built-in lists were sorted automatically from the KJV, so some words may be missing or in the wrong list (about 580 rare names are only in Proper Nouns). Edit them freely."
        /** The lists that ship with the app (Resources/Word Lists/<name>.txt). */
        val builtInNames = listOf("Place Names", "Nouns", "Proper Nouns", "Verbs", "Names of People", "Names of Things", "Animals", "Body Parts")
        /** Standard highlighter colors for new lists, in turn: yellow, orange, aqua, rose, mint, sand. */
        val defaultColors = listOf(
            RgbColor.rgb255(255, 236, 105), RgbColor.rgb255(255, 196, 120), RgbColor.rgb255(140, 226, 222),
            RgbColor.rgb255(255, 168, 168), RgbColor.rgb255(174, 240, 202), RgbColor.rgb255(236, 214, 170),
        )
        const val MAXIMUM_FILE_SIZE = 5_000_000

        /** A built-in list from its resource text, switched off until chosen. */
        fun builtInList(name: String, text: String, color: RgbColor) =
            WordList(name, entries(text), color, enabled = false, builtIn = name)

        /**
         * Entries from a text file or typed text: one per line, or separated by commas, semicolons or tabs.
         * Blank and duplicate entries are dropped; the original spelling is kept for display.
         */
        fun entries(text: String): List<String> {
            val seen = mutableSetOf<String>()
            return text.split('\n', '\r', ',', ';', '\t')
                .map { it.trim { c -> c == '\t' || Character.getType(c) == Character.SPACE_SEPARATOR.toInt() } }
                .filter { val keys = Comparison.keys(it); keys.isNotEmpty() && seen.add(keys.joinToString(" ")) }
        }
    }
}

/** Settings, with the macOS app's defaults. Load saved settings with [OptionsJson.decodingWithDefaults]. */
data class Options(
    val markWords: Boolean = true,
    val useColors: Boolean = true,
    val includeNotes: Boolean = true,
    val flashcardCustomPage: Boolean = true,
    val uniqueEndingMatchesBeginning: Boolean = true,
    val sameOutlineBothSides: Boolean = true,
    val markPhrases: Boolean? = null,
    val concordanceOfPhrases: Boolean? = null,
    val endReferences: Boolean = false,
    val titlePage: Boolean = false,
    val markerLetters: Boolean = false,
    val markerBelow: Boolean = false,
    val phraseLetters: Boolean = false,
    val phraseBelow: Boolean = false,
    val phraseMarkers: Boolean = false,
    val splitCountPriorities: Boolean = false,
    val pngBackground: Boolean = false,
    val svgBackground: Boolean = false,
    val backTextOutline: Boolean = false,
    val phraseReferences: Boolean = true,
    val phraseColoredOnly: Boolean = true,
    val phraseTwo: Boolean = true,
    val phraseThree: Boolean = true,
    val phraseFour: Boolean = true,
    val wordMatching: WordMatching = WordMatching.EXACT,
    val bookNameDisplay: BookName = BookName.FULL,
    val bookNameMaxLetters: Int = 4,
    val concordanceFilter: String = "",
    val title: String = "",
    val pdfFont: String = "serif",
    val verseNotes: Map<String, String> = emptyMap(),
    val cardWordCounts: Set<Int> = setOf(1, 2, 3),
    val cardPhraseCounts: Set<Int> = setOf(2, 3, 4),
    val priorityOrder: List<String> = priorityGroups,
    val detailedPriorityOrder: List<String> = emptyList(),
    val phraseColorStyle: ColorStyle = ColorStyle.HIGHLIGHT,
    val phraseOrange: RgbColor = RgbColor.rgb255(178, 94, 0),
    val phraseTeal: RgbColor = RgbColor.rgb255(0, 122, 122),
    val phrasePurple: RgbColor = RgbColor.rgb255(124, 58, 160),
    val phrasePeach: RgbColor = RgbColor.rgb255(255, 214, 165),
    val phraseMint: RgbColor = RgbColor.rgb255(160, 226, 215),
    val phraseLavender: RgbColor = RgbColor.rgb255(215, 187, 255),
    val openingColor: RgbColor = RgbColor.rgb255(255, 214, 102),
    val closingColor: RgbColor = RgbColor.rgb255(150, 220, 235),
    val phraseStyleTwo: CountStyle = CountStyle.PLAIN,
    val phraseStyleThree: CountStyle = CountStyle.PLAIN,
    val phraseStyleFour: CountStyle = CountStyle.PLAIN,
    val openingStyle: CountStyle = CountStyle(underline = true),
    val closingStyle: CountStyle = CountStyle(underline = true),
    val openingDivider: String = "/",
    val closingDivider: String = "/",
    val openingColored: Boolean = false,
    val closingColored: Boolean = false,
    val separatePhraseOpacity: Boolean = false,
    val openingMode: ColorStyle = ColorStyle.HIGHLIGHT,
    val closingMode: ColorStyle = ColorStyle.HIGHLIGHT,
    val phraseOpacity: Double = 1.0,
    val phraseTwoOpacity: Double = 1.0,
    val phraseThreeOpacity: Double = 1.0,
    val phraseFourOpacity: Double = 1.0,
    val outlineResolution: Double = 2.5,
    val backResolution: Double = 2.5,
    val backTransparency: Double = 0.4,
    val backThickness: Double = 0.0,
    val backSoftness: Double = 3.0,
    val backColor: RgbColor = RgbColor.white,
    val backColorMode: ShadowColorMode = ShadowColorMode.CUSTOM,
    val numberVerses: Boolean = false,
    val boldNumbers: Boolean = false,
    val singularPsalm: Boolean = true,
    val directions: Boolean = false,
    val showWordReferences: Boolean = true,
    /** Adds ¹ ² ³ after colored words (and a key) so counts are readable without color. */
    val countMarkers: Boolean = false,
    /** Color words blue, green or red by how often they occur; off, every word is black. */
    val colorWords: Boolean = true,
    /** Underline (and mark with "/") the words that set each verse apart at its start and end. */
    val underlineUniqueBeginnings: Boolean = true,
    val underlineUniqueEndings: Boolean = true,
    val blue: RgbColor = RgbColor.rgb255(21, 89, 179),
    val green: RgbColor = RgbColor.rgb255(24, 129, 74),
    val red: RgbColor = RgbColor.rgb255(197, 42, 49),
    /** Phrases used four times; word comparisons leave four-time words black. */
    val fourTimes: RgbColor = RgbColor.rgb255(124, 58, 160),
    val colorOnce: Boolean = true,
    val colorTwice: Boolean = true,
    val colorThreeTimes: Boolean = true,
    val colorFourTimes: Boolean = true,
    val styleOnce: CountStyle = CountStyle.PLAIN,
    val styleTwice: CountStyle = CountStyle.PLAIN,
    val styleThreeTimes: CountStyle = CountStyle.PLAIN,
    val styleFourTimes: CountStyle = CountStyle.PLAIN,
    /** Whether counts are shown by coloring the text or by highlighting it (black text on a color). */
    val colorStyle: ColorStyle = ColorStyle.TEXT,
    val highlightOnce: RgbColor = RgbColor.rgb255(166, 211, 255),
    val highlightTwice: RgbColor = RgbColor.rgb255(182, 235, 165),
    val highlightThreeTimes: RgbColor = RgbColor.rgb255(255, 179, 203),
    val highlightFourTimes: RgbColor = RgbColor.rgb255(215, 187, 255),
    /** One opacity covers every highlight unless [separateHighlightOpacities] is on. */
    val highlightOpacity: Double = 1.0,
    val separateHighlightOpacities: Boolean = false,
    val highlightOnceOpacity: Double = 1.0,
    val highlightTwiceOpacity: Double = 1.0,
    val highlightThreeTimesOpacity: Double = 1.0,
    val highlightFourTimesOpacity: Double = 1.0,
    /** Words and phrases to highlight, each list in its own color. The first list containing a word wins. */
    val wordLists: List<WordList> = emptyList(),
    /** Leave out the cross-references of words whose count color is switched off (one color, or all). */
    val referencesOnlyForColoredWords: Boolean = true,
    val htmlSize: Double = 12.0,
    val pdfSize: Double = 12.0,
    val rtfSize: Double = 12.0,
    val pdfFrontSize: Double = 12.0,
    val pdfBackSize: Double = 12.0,
    val ankiFrontSize: Double = 22.0,
    val ankiBackSize: Double = 22.0,
    /** With a phrase comparison, how verses on flash cards are colored: by shared phrases or by word counts. */
    val flashcardVerseColoring: FlashcardVerseColoring = FlashcardVerseColoring.PHRASES,
    val cardFrontContent: CardContent = CardContent.VERSE_REFERENCE,
    val cardBackContent: CardContent = CardContent.VERSE_TEXT,
    val htmlLinks: Boolean = false,
    val pdfLinks: Boolean = false,
    val rtfLinks: Boolean = true,
    val customPage: Boolean = false,
    val width: Double = 5.0,
    val height: Double = 3.0,
    val flashcards: Boolean = false,
    val centerFlashcards: Boolean = true,
    val flashcardScaling: FlashcardScaling = FlashcardScaling.OFF,
    val ignoreSizesWhenScaling: Boolean = false,
    val allowBreaks: Boolean = false,
    /** PDF background images, by name: on every page (flash-card fronts too), and on backs when they differ. */
    val backgroundImage: String? = null,
    val backBackgroundImage: String? = null,
    val sameBackgroundBothSides: Boolean = true,
    val backgroundFit: BackgroundFit = BackgroundFit.ACTUAL_SIZE,
    /** A shadow behind PDF text: transparency 0 is solid; size and fade are in points. */
    val textShadow: Boolean = false,
    val shadowTransparency: Double = 0.4,
    val shadowSize: Double = 0.0,
    val shadowFade: Double = 3.0,
    val shadowColorMode: ShadowColorMode = ShadowColorMode.CUSTOM,
    val shadowColor: RgbColor = RgbColor.white,
) {
    /** The opacity a count's highlight actually uses (unclamped). */
    fun opacity(separate: Double) = if (separateHighlightOpacities) separate else highlightOpacity

    /** The side that decides what each card is about: a word- or phrase-based side (the front, when both are), otherwise the front. */
    val cardFocus: CardContent get() = when {
        cardFrontContent.isFocused -> cardFrontContent
        cardBackContent.isFocused -> cardBackContent
        else -> cardFrontContent
    }

    /** The PDF page size in points. */
    val usesCustomPage get() = if (flashcards) flashcardCustomPage else customPage
    val pageWidth: Double get() = if (usesCustomPage) width * 72 else 612.0
    val pageHeight: Double get() = if (usesCustomPage) height * 72 else 792.0

    /** The color and opacity list `index` highlights in: its own, or the list it shares a color with. */
    fun highlightColor(ofList: Int): Pair<RgbColor, Double> {
        var list = wordLists[ofList]
        list.sharesColorWith?.let { leader -> wordLists.firstOrNull { it.id == leader }?.let { list = it } }
        return list.color to list.opacity
    }

    companion object {
        val HIGHLIGHT_OPACITY_RANGE = 0.1..1.0
        val SHADOW_SIZE_RANGE = 0.0..10.0
        val SHADOW_FADE_RANGE = 0.0..32.0
        val TEXT_SIZE_RANGE = 6.0..576.0
    }
}

enum class BookName(override val rawValue: String) : RawValued {
    FULL("Full names"), SHORT("Standard Abbreviations"), LIMIT("Limit by Letter Count")
}

val priorityGroups = listOf("Word lists", "Opening words", "Closing words", "Shared phrases", "Word frequency")
val Options.priority: List<String> get() {
    val groups = (priorityOrder + priorityGroups).filter { it in priorityGroups }.distinct()
    if (!splitCountPriorities) return groups
    val all = groups.flatMap { group ->
        when (group) {
            "Word frequency" -> (1..3).map { "$group · ${it}×" }
            "Shared phrases" -> (2..4).map { "$group · ${it}×" }
            else -> listOf(group)
        }
    }
    return (detailedPriorityOrder + all).filter { it in all }.distinct()
}

val Options.needsPhraseCards get() = listOf(cardFrontContent, cardBackContent).any { it == CardContent.SHARED || it.phraseCounts != null }
fun Options.listLeader(index: Int): WordList {
    val list = wordLists[index]
    return list.sharesColorWith?.let { id -> wordLists.firstOrNull { it.id == id } } ?: list
}
