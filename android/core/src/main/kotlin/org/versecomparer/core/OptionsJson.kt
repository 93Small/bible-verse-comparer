package org.versecomparer.core

import kotlinx.serialization.json.*

/**
 * Saves and loads [Options] in the macOS app's JSON shape (the same keys; colors as `[red, green, blue]`;
 * enums by display name), so older and newer versions stay compatible: a missing setting keeps its
 * default, unknown settings are ignored, and a damaged entry falls back to its default without losing
 * the others.
 */
object OptionsJson {
    private interface Codec<T> {
        fun encode(value: T): JsonElement
        /** Null when the saved value is the wrong type or malformed. */
        fun decode(element: JsonElement): T?
        /** Whether JSON null is a valid saved value (an absent optional). */
        val acceptsNull: Boolean get() = false
    }
    private class Field<T>(val name: String, val get: (Options) -> T, val set: (Options, T) -> Options, val codec: Codec<T>)

    private val bool = object : Codec<Boolean> {
        override fun encode(value: Boolean) = JsonPrimitive(value)
        override fun decode(element: JsonElement) = (element as? JsonPrimitive)?.takeIf { !it.isString }?.booleanOrNull
    }
    private val double = object : Codec<Double> {
        override fun encode(value: Double) = JsonPrimitive(value)
        override fun decode(element: JsonElement) = (element as? JsonPrimitive)?.takeIf { !it.isString && it !is JsonNull }?.doubleOrNull
    }
    private val string = object : Codec<String> {
        override fun encode(value: String) = JsonPrimitive(value)
        override fun decode(element: JsonElement) = (element as? JsonPrimitive)?.takeIf { it.isString }?.content
    }
    /** Optional values are written as null and accept null; any other wrong type is damage. */
    private fun <T : Any> optional(codec: Codec<T>) = object : Codec<T?> {
        override fun encode(value: T?) = value?.let(codec::encode) ?: JsonNull
        override fun decode(element: JsonElement): T? = if (element is JsonNull) null else codec.decode(element)
        override val acceptsNull get() = true
    }
    private val color = object : Codec<RgbColor> {
        override fun encode(value: RgbColor) = JsonArray(listOf(value.red, value.green, value.blue).map(::JsonPrimitive))
        override fun decode(element: JsonElement): RgbColor? {
            val rgb = (element as? JsonArray)?.map { double.decode(it) ?: return null } ?: return null
            return if (rgb.size == 3) RgbColor(rgb[0], rgb[1], rgb[2]) else null
        }
    }
    private val countStyle = object : Codec<CountStyle> {
        override fun encode(value: CountStyle) = buildJsonObject {
            put("bold", value.bold); put("italic", value.italic); put("underline", value.underline)
            put("bookends", value.bookends); put("opening", value.opening); put("closing", value.closing)
            put("superscript", value.superscript); put("subscript", value.subscript)
        }
        override fun decode(element: JsonElement): CountStyle? {
            val obj = element as? JsonObject ?: return null
            // A missing flag is off; a damaged one damages the style.
            fun flag(key: String): Boolean? = obj[key]?.let { bool.decode(it) } ?: if (key in obj) null else false
            return CountStyle(flag("bold") ?: return null, flag("italic") ?: return null, flag("underline") ?: return null,
                flag("bookends") ?: false, obj["opening"]?.let(string::decode) ?: "(", obj["closing"]?.let(string::decode) ?: ")",
                obj["superscript"]?.let(string::decode).orEmpty(), obj["subscript"]?.let(string::decode).orEmpty())
        }
    }
    private inline fun <reified T> enumCodec(): Codec<T> where T : Enum<T>, T : RawValued = object : Codec<T> {
        override fun encode(value: T) = JsonPrimitive(value.rawValue)
        override fun decode(element: JsonElement) = string.decode(element)?.let { rawValueOf<T>(it) }
    }
    private val wordList = object : Codec<WordList> {
        override fun encode(value: WordList) = buildJsonObject {
            put("id", value.id)
            put("markers", countStyle.encode(value.markers))
            put("colorStyle", value.colorStyle.rawValue)
            put("name", value.name)
            put("entries", JsonArray(value.entries.map(::JsonPrimitive)))
            put("color", color.encode(value.color))
            put("opacity", value.opacity)
            put("enabled", value.enabled)
            value.sharesColorWith?.let { put("sharesColorWith", it) }
            value.builtIn?.let { put("builtIn", it) }
        }
        override fun decode(element: JsonElement): WordList? {
            val obj = element as? JsonObject ?: return null
            val entries = (obj["entries"] as? JsonArray)?.map { string.decode(it) ?: return null } ?: return null
            val list = WordList(
                colorStyle = obj["colorStyle"]?.let(string::decode)?.let { rawValueOf<ColorStyle>(it) } ?: ColorStyle.HIGHLIGHT,
                markers = obj["markers"]?.let(countStyle::decode) ?: CountStyle.PLAIN,
                name = obj["name"]?.let(string::decode) ?: return null,
                entries = entries,
                color = obj["color"]?.let(color::decode) ?: return null,
                opacity = obj["opacity"]?.let { double.decode(it) ?: return null } ?: 1.0,
                enabled = obj["enabled"]?.let { bool.decode(it) ?: return null } ?: true,
                sharesColorWith = obj["sharesColorWith"]?.let { optional(string).decode(it) },
                builtIn = obj["builtIn"]?.let { optional(string).decode(it) },
            )
            return obj["id"]?.let(string::decode)?.let { list.copy(id = it) } ?: list
        }
    }
    private val wordLists = object : Codec<List<WordList>> {
        override fun encode(value: List<WordList>) = JsonArray(value.map(wordList::encode))
        override fun decode(element: JsonElement): List<WordList>? = (element as? JsonArray)?.map { wordList.decode(it) ?: return null }
    }

    private val integer = object : Codec<Int> {
        override fun encode(value: Int) = JsonPrimitive(value)
        override fun decode(element: JsonElement) = (element as? JsonPrimitive)?.intOrNull
    }
    private val counts = object : Codec<Set<Int>> {
        override fun encode(value: Set<Int>) = JsonArray(value.map(::JsonPrimitive))
        override fun decode(element: JsonElement) = (element as? JsonArray)?.mapNotNull(integer::decode)?.toSet()
    }
    private val strings = object : Codec<List<String>> {
        override fun encode(value: List<String>) = JsonArray(value.map(::JsonPrimitive))
        override fun decode(element: JsonElement) = (element as? JsonArray)?.mapNotNull(string::decode)
    }
    private val notes = object : Codec<Map<String, String>> {
        override fun encode(value: Map<String, String>) = JsonObject(value.mapValues { JsonPrimitive(it.value) })
        override fun decode(element: JsonElement) = (element as? JsonObject)?.mapNotNull { (key, v) ->
            string.decode(v)?.let { key to it }
        }?.toMap()
    }
    private val fields: List<Field<*>> = listOf(
        Field("markWords", Options::markWords, { o, v -> o.copy(markWords = v) }, bool),
        Field("useColors", Options::useColors, { o, v -> o.copy(useColors = v) }, bool),
        Field("includeNotes", Options::includeNotes, { o, v -> o.copy(includeNotes = v) }, bool),
        Field("flashcardCustomPage", Options::flashcardCustomPage, { o, v -> o.copy(flashcardCustomPage = v) }, bool),
        Field("uniqueEndingMatchesBeginning", Options::uniqueEndingMatchesBeginning, { o, v -> o.copy(uniqueEndingMatchesBeginning = v) }, bool),
        Field("sameOutlineBothSides", Options::sameOutlineBothSides, { o, v -> o.copy(sameOutlineBothSides = v) }, bool),
        Field("markPhrases", Options::markPhrases, { o, v -> o.copy(markPhrases = v) }, optional(bool)),
        Field("concordanceOfPhrases", Options::concordanceOfPhrases, { o, v -> o.copy(concordanceOfPhrases = v) }, optional(bool)),
        Field("endReferences", Options::endReferences, { o, v -> o.copy(endReferences = v) }, bool),
        Field("titlePage", Options::titlePage, { o, v -> o.copy(titlePage = v) }, bool),
        Field("markerLetters", Options::markerLetters, { o, v -> o.copy(markerLetters = v) }, bool),
        Field("markerBelow", Options::markerBelow, { o, v -> o.copy(markerBelow = v) }, bool),
        Field("phraseLetters", Options::phraseLetters, { o, v -> o.copy(phraseLetters = v) }, bool),
        Field("phraseBelow", Options::phraseBelow, { o, v -> o.copy(phraseBelow = v) }, bool),
        Field("phraseMarkers", Options::phraseMarkers, { o, v -> o.copy(phraseMarkers = v) }, bool),
        Field("splitCountPriorities", Options::splitCountPriorities, { o, v -> o.copy(splitCountPriorities = v) }, bool),
        Field("pngBackground", Options::pngBackground, { o, v -> o.copy(pngBackground = v) }, bool),
        Field("svgBackground", Options::svgBackground, { o, v -> o.copy(svgBackground = v) }, bool),
        Field("backTextOutline", Options::backTextOutline, { o, v -> o.copy(backTextOutline = v) }, bool),
        Field("phraseReferences", Options::phraseReferences, { o, v -> o.copy(phraseReferences = v) }, bool),
        Field("phraseColoredOnly", Options::phraseColoredOnly, { o, v -> o.copy(phraseColoredOnly = v) }, bool),
        Field("phraseTwo", Options::phraseTwo, { o, v -> o.copy(phraseTwo = v) }, bool),
        Field("phraseThree", Options::phraseThree, { o, v -> o.copy(phraseThree = v) }, bool),
        Field("phraseFour", Options::phraseFour, { o, v -> o.copy(phraseFour = v) }, bool),
        Field("wordMatching", Options::wordMatching, { o, v -> o.copy(wordMatching = v) }, enumCodec()),
        Field("bookNameDisplay", Options::bookNameDisplay, { o, v -> o.copy(bookNameDisplay = v) }, enumCodec()),
        Field("bookNameMaxLetters", Options::bookNameMaxLetters, { o, v -> o.copy(bookNameMaxLetters = v) }, integer),
        Field("concordanceFilter", Options::concordanceFilter, { o, v -> o.copy(concordanceFilter = v) }, string),
        Field("title", Options::title, { o, v -> o.copy(title = v) }, string),
        Field("pdfFont", Options::pdfFont, { o, v -> o.copy(pdfFont = v) }, string),
        Field("verseNotes", Options::verseNotes, { o, v -> o.copy(verseNotes = v) }, notes),
        Field("cardWordCounts", Options::cardWordCounts, { o, v -> o.copy(cardWordCounts = v) }, counts),
        Field("cardPhraseCounts", Options::cardPhraseCounts, { o, v -> o.copy(cardPhraseCounts = v) }, counts),
        Field("priorityOrder", Options::priorityOrder, { o, v -> o.copy(priorityOrder = v) }, strings),
        Field("detailedPriorityOrder", Options::detailedPriorityOrder, { o, v -> o.copy(detailedPriorityOrder = v) }, strings),
        Field("phraseColorStyle", Options::phraseColorStyle, { o, v -> o.copy(phraseColorStyle = v) }, enumCodec()),
        Field("phraseOrange", Options::phraseOrange, { o, v -> o.copy(phraseOrange = v) }, color),
        Field("phraseTeal", Options::phraseTeal, { o, v -> o.copy(phraseTeal = v) }, color),
        Field("phrasePurple", Options::phrasePurple, { o, v -> o.copy(phrasePurple = v) }, color),
        Field("phrasePeach", Options::phrasePeach, { o, v -> o.copy(phrasePeach = v) }, color),
        Field("phraseMint", Options::phraseMint, { o, v -> o.copy(phraseMint = v) }, color),
        Field("phraseLavender", Options::phraseLavender, { o, v -> o.copy(phraseLavender = v) }, color),
        Field("openingColor", Options::openingColor, { o, v -> o.copy(openingColor = v) }, color),
        Field("closingColor", Options::closingColor, { o, v -> o.copy(closingColor = v) }, color),
        Field("phraseStyleTwo", Options::phraseStyleTwo, { o, v -> o.copy(phraseStyleTwo = v) }, countStyle),
        Field("phraseStyleThree", Options::phraseStyleThree, { o, v -> o.copy(phraseStyleThree = v) }, countStyle),
        Field("phraseStyleFour", Options::phraseStyleFour, { o, v -> o.copy(phraseStyleFour = v) }, countStyle),
        Field("openingStyle", Options::openingStyle, { o, v -> o.copy(openingStyle = v) }, countStyle),
        Field("closingStyle", Options::closingStyle, { o, v -> o.copy(closingStyle = v) }, countStyle),
        Field("openingDivider", Options::openingDivider, { o, v -> o.copy(openingDivider = v) }, string),
        Field("closingDivider", Options::closingDivider, { o, v -> o.copy(closingDivider = v) }, string),
        Field("openingColored", Options::openingColored, { o, v -> o.copy(openingColored = v) }, bool),
        Field("closingColored", Options::closingColored, { o, v -> o.copy(closingColored = v) }, bool),
        Field("separatePhraseOpacity", Options::separatePhraseOpacity, { o, v -> o.copy(separatePhraseOpacity = v) }, bool),
        Field("openingMode", Options::openingMode, { o, v -> o.copy(openingMode = v) }, enumCodec()),
        Field("closingMode", Options::closingMode, { o, v -> o.copy(closingMode = v) }, enumCodec()),
        Field("phraseOpacity", Options::phraseOpacity, { o, v -> o.copy(phraseOpacity = v) }, double),
        Field("phraseTwoOpacity", Options::phraseTwoOpacity, { o, v -> o.copy(phraseTwoOpacity = v) }, double),
        Field("phraseThreeOpacity", Options::phraseThreeOpacity, { o, v -> o.copy(phraseThreeOpacity = v) }, double),
        Field("phraseFourOpacity", Options::phraseFourOpacity, { o, v -> o.copy(phraseFourOpacity = v) }, double),
        Field("outlineResolution", Options::outlineResolution, { o, v -> o.copy(outlineResolution = v) }, double),
        Field("backResolution", Options::backResolution, { o, v -> o.copy(backResolution = v) }, double),
        Field("backTransparency", Options::backTransparency, { o, v -> o.copy(backTransparency = v) }, double),
        Field("backThickness", Options::backThickness, { o, v -> o.copy(backThickness = v) }, double),
        Field("backSoftness", Options::backSoftness, { o, v -> o.copy(backSoftness = v) }, double),
        Field("backColor", Options::backColor, { o, v -> o.copy(backColor = v) }, color),
        Field("backColorMode", Options::backColorMode, { o, v -> o.copy(backColorMode = v) }, enumCodec()),
        Field("numberVerses", Options::numberVerses, { o, v -> o.copy(numberVerses = v) }, bool),
        Field("boldNumbers", Options::boldNumbers, { o, v -> o.copy(boldNumbers = v) }, bool),
        Field("singularPsalm", Options::singularPsalm, { o, v -> o.copy(singularPsalm = v) }, bool),
        Field("directions", Options::directions, { o, v -> o.copy(directions = v) }, bool),
        Field("showWordReferences", Options::showWordReferences, { o, v -> o.copy(showWordReferences = v) }, bool),
        Field("countMarkers", Options::countMarkers, { o, v -> o.copy(countMarkers = v) }, bool),
        Field("colorWords", Options::colorWords, { o, v -> o.copy(colorWords = v) }, bool),
        Field("underlineUniqueBeginnings", Options::underlineUniqueBeginnings, { o, v -> o.copy(underlineUniqueBeginnings = v) }, bool),
        Field("underlineUniqueEndings", Options::underlineUniqueEndings, { o, v -> o.copy(underlineUniqueEndings = v) }, bool),
        Field("blue", Options::blue, { o, v -> o.copy(blue = v) }, color),
        Field("green", Options::green, { o, v -> o.copy(green = v) }, color),
        Field("red", Options::red, { o, v -> o.copy(red = v) }, color),
        Field("fourTimes", Options::fourTimes, { o, v -> o.copy(fourTimes = v) }, color),
        Field("colorOnce", Options::colorOnce, { o, v -> o.copy(colorOnce = v) }, bool),
        Field("colorTwice", Options::colorTwice, { o, v -> o.copy(colorTwice = v) }, bool),
        Field("colorThreeTimes", Options::colorThreeTimes, { o, v -> o.copy(colorThreeTimes = v) }, bool),
        Field("colorFourTimes", Options::colorFourTimes, { o, v -> o.copy(colorFourTimes = v) }, bool),
        Field("styleOnce", Options::styleOnce, { o, v -> o.copy(styleOnce = v) }, countStyle),
        Field("styleTwice", Options::styleTwice, { o, v -> o.copy(styleTwice = v) }, countStyle),
        Field("styleThreeTimes", Options::styleThreeTimes, { o, v -> o.copy(styleThreeTimes = v) }, countStyle),
        Field("styleFourTimes", Options::styleFourTimes, { o, v -> o.copy(styleFourTimes = v) }, countStyle),
        Field("colorStyle", Options::colorStyle, { o, v -> o.copy(colorStyle = v) }, enumCodec()),
        Field("highlightOnce", Options::highlightOnce, { o, v -> o.copy(highlightOnce = v) }, color),
        Field("highlightTwice", Options::highlightTwice, { o, v -> o.copy(highlightTwice = v) }, color),
        Field("highlightThreeTimes", Options::highlightThreeTimes, { o, v -> o.copy(highlightThreeTimes = v) }, color),
        Field("highlightFourTimes", Options::highlightFourTimes, { o, v -> o.copy(highlightFourTimes = v) }, color),
        Field("highlightOpacity", Options::highlightOpacity, { o, v -> o.copy(highlightOpacity = v) }, double),
        Field("separateHighlightOpacities", Options::separateHighlightOpacities, { o, v -> o.copy(separateHighlightOpacities = v) }, bool),
        Field("highlightOnceOpacity", Options::highlightOnceOpacity, { o, v -> o.copy(highlightOnceOpacity = v) }, double),
        Field("highlightTwiceOpacity", Options::highlightTwiceOpacity, { o, v -> o.copy(highlightTwiceOpacity = v) }, double),
        Field("highlightThreeTimesOpacity", Options::highlightThreeTimesOpacity, { o, v -> o.copy(highlightThreeTimesOpacity = v) }, double),
        Field("highlightFourTimesOpacity", Options::highlightFourTimesOpacity, { o, v -> o.copy(highlightFourTimesOpacity = v) }, double),
        Field("wordLists", Options::wordLists, { o, v -> o.copy(wordLists = v) }, wordLists),
        Field("referencesOnlyForColoredWords", Options::referencesOnlyForColoredWords, { o, v -> o.copy(referencesOnlyForColoredWords = v) }, bool),
        Field("htmlSize", Options::htmlSize, { o, v -> o.copy(htmlSize = v) }, double),
        Field("pdfSize", Options::pdfSize, { o, v -> o.copy(pdfSize = v) }, double),
        Field("rtfSize", Options::rtfSize, { o, v -> o.copy(rtfSize = v) }, double),
        Field("pdfFrontSize", Options::pdfFrontSize, { o, v -> o.copy(pdfFrontSize = v) }, double),
        Field("pdfBackSize", Options::pdfBackSize, { o, v -> o.copy(pdfBackSize = v) }, double),
        Field("ankiFrontSize", Options::ankiFrontSize, { o, v -> o.copy(ankiFrontSize = v) }, double),
        Field("ankiBackSize", Options::ankiBackSize, { o, v -> o.copy(ankiBackSize = v) }, double),
        Field("flashcardVerseColoring", Options::flashcardVerseColoring, { o, v -> o.copy(flashcardVerseColoring = v) }, enumCodec()),
        Field("cardFrontContent", Options::cardFrontContent, { o, v -> o.copy(cardFrontContent = v) }, enumCodec()),
        Field("cardBackContent", Options::cardBackContent, { o, v -> o.copy(cardBackContent = v) }, enumCodec()),
        Field("htmlLinks", Options::htmlLinks, { o, v -> o.copy(htmlLinks = v) }, bool),
        Field("pdfLinks", Options::pdfLinks, { o, v -> o.copy(pdfLinks = v) }, bool),
        Field("rtfLinks", Options::rtfLinks, { o, v -> o.copy(rtfLinks = v) }, bool),
        Field("customPage", Options::customPage, { o, v -> o.copy(customPage = v) }, bool),
        Field("width", Options::width, { o, v -> o.copy(width = v) }, double),
        Field("height", Options::height, { o, v -> o.copy(height = v) }, double),
        Field("flashcards", Options::flashcards, { o, v -> o.copy(flashcards = v) }, bool),
        Field("centerFlashcards", Options::centerFlashcards, { o, v -> o.copy(centerFlashcards = v) }, bool),
        Field("flashcardScaling", Options::flashcardScaling, { o, v -> o.copy(flashcardScaling = v) }, enumCodec()),
        Field("ignoreSizesWhenScaling", Options::ignoreSizesWhenScaling, { o, v -> o.copy(ignoreSizesWhenScaling = v) }, bool),
        Field("allowBreaks", Options::allowBreaks, { o, v -> o.copy(allowBreaks = v) }, bool),
        Field("backgroundImage", Options::backgroundImage, { o, v -> o.copy(backgroundImage = v) }, optional(string)),
        Field("backBackgroundImage", Options::backBackgroundImage, { o, v -> o.copy(backBackgroundImage = v) }, optional(string)),
        Field("sameBackgroundBothSides", Options::sameBackgroundBothSides, { o, v -> o.copy(sameBackgroundBothSides = v) }, bool),
        Field("backgroundFit", Options::backgroundFit, { o, v -> o.copy(backgroundFit = v) }, enumCodec()),
        Field("textShadow", Options::textShadow, { o, v -> o.copy(textShadow = v) }, bool),
        Field("shadowTransparency", Options::shadowTransparency, { o, v -> o.copy(shadowTransparency = v) }, double),
        Field("shadowSize", Options::shadowSize, { o, v -> o.copy(shadowSize = v) }, double),
        Field("shadowFade", Options::shadowFade, { o, v -> o.copy(shadowFade = v) }, double),
        Field("shadowColorMode", Options::shadowColorMode, { o, v -> o.copy(shadowColorMode = v) }, enumCodec()),
        Field("shadowColor", Options::shadowColor, { o, v -> o.copy(shadowColor = v) }, color),
    )

    fun encode(options: Options): String = toJson(options).toString()

    fun toJson(options: Options): JsonObject = buildJsonObject {
        for (field in fields) {
            @Suppress("UNCHECKED_CAST")
            field as Field<Any?>
            val value = field.codec.encode(field.get(options))
            // Absent optionals are left out, as Swift's synthesized encoder does.
            if (value !is JsonNull) put(field.name, value)
        }
    }

    /**
     * Saved settings over the defaults. Null only when `json` isn't a JSON object at all (corrupt data),
     * in which case the caller uses `Options()`.
     */
    fun decodingWithDefaults(json: String): Options? {
        val saved = try { Json.parseToJsonElement(json) as? JsonObject } catch (_: Exception) { null } ?: return null
        var options = Options()
        for (field in fields) {
            @Suppress("UNCHECKED_CAST")
            field as Field<Any?>
            val element = saved[field.name] ?: continue
            // A null optional is a valid value; a null from anything else is damage.
            val value = field.codec.decode(element)
            if (value != null || (element is JsonNull && field.codec.acceptsNull)) options = field.set(options, value)
        }
        return options
    }
}
