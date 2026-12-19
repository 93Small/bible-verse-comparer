package org.versecomparer.core

import java.util.Date
import kotlinx.serialization.json.*

private typealias Props = Map<String, Any>

/** Port of StudyFile.swift. Background names are identifiers, never paths to use when extracting. */
data class StudyFile(
    val references: String, val translation: String?, val customFolder: String?, val options: Options,
    val content: String, val format: String, val filename: String, val limitVerses: Boolean, val verseLimit: Int,
    val limitComparesWholeList: Boolean, val longestPhraseMinimum: Int, val backgrounds: Map<String, ByteArray>,
    val created: Date = Date()
) {
    fun encode(): ByteArray = BinaryPlist.write(buildMap {
        put("version", 1)
        put("created", created)
        put("modified", Date())
        put("references", references)
        translation?.let { put("translation", it) }
        customFolder?.let { put("customFolder", it) }
        put("options", StudyOptions.write(options))
        put("content", content)
        put("format", format)
        put("filename", filename)
        put("limitVerses", limitVerses)
        put("verseLimit", verseLimit)
        put("limitComparesWholeList", limitComparesWholeList)
        put("longestPhraseMinimum", longestPhraseMinimum)
        put("backgrounds", backgrounds)
    })

    companion object {
        fun read(bytes: ByteArray): StudyFile = try {
            val p = BinaryPlist.read(bytes)
            if (p["version"] != 1) throw AppFailure("This study needs another version of Bible Verse Comparer.")
            val o = StudyOptions.read(p.obj("options"))
            val images = p.obj("backgrounds").mapValues { (_, value) -> (value as ByteArray).also { require(it.size <= 50 * 1048576) } }
            require(o.wordLists.map { it.id }.distinct().size == o.wordLists.size)
            require(o.width in 2.0..24.0 && o.height in 2.0..24.0)
            require(o.pdfSize in Options.TEXT_SIZE_RANGE && o.htmlSize in Options.TEXT_SIZE_RANGE && o.rtfSize in Options.TEXT_SIZE_RANGE)
            require(listOfNotNull(o.backgroundImage, o.backBackgroundImage).all { it in images })
            val limit = p["verseLimit"] as Int
            val minimum = p["longestPhraseMinimum"] as Int
            require(limit in 1..AppDefaults.MAXIMUM_VERSE_LIMIT && minimum in 2..32)
            StudyFile(p["references"] as String, p["translation"] as? String, p["customFolder"] as? String, o,
                p["content"] as String, p["format"] as String, p["filename"] as String, p["limitVerses"] as Boolean,
                limit, p["limitComparesWholeList"] as Boolean, minimum, images, p["created"] as Date)
        } catch (e: AppFailure) { throw e }
        catch (e: Exception) { throw AppFailure("This is not a valid Verse Comparer study.", e) }
    }
}

@Suppress("UNCHECKED_CAST")
private fun Props.obj(key: String): Props = this[key] as? Props ?: emptyMap()

/** Map the flat Android preferences to the nested Codable structures used by the Mac app. */
private object StudyOptions {
    private val outline = mapOf(
        "textShadow" to "textOutline", "shadowTransparency" to "outlineTransparency",
        "shadowSize" to "outlineThickness", "shadowFade" to "outlineSoftness", "shadowColorMode" to "outlineColorMode",
        "shadowColor" to "outlineColor", "outlineResolution" to "outlineSoftnessResolution",
        "backResolution" to "backOutlineSoftnessResolution", "backTransparency" to "backOutlineTransparency",
        "backThickness" to "backOutlineThickness", "backSoftness" to "backOutlineSoftness",
        "backColor" to "backOutlineColor", "backColorMode" to "backOutlineColorMode",
        "pngBackground" to "savedPNGBackground", "svgBackground" to "savedSVGBackground"
    )
    private val phrase = mapOf(
        "phraseOrange" to "twice", "phraseTeal" to "threeTimes", "phrasePurple" to "fourTimes",
        "phrasePeach" to "highlightTwice", "phraseMint" to "highlightThreeTimes", "phraseLavender" to "highlightFourTimes",
        "phraseOpacity" to "opacity", "separatePhraseOpacity" to "separateOpacities", "phraseTwoOpacity" to "twiceOpacity",
        "phraseThreeOpacity" to "threeTimesOpacity", "phraseFourOpacity" to "fourTimesOpacity", "phraseTwo" to "colorTwice",
        "phraseThree" to "colorThreeTimes", "phraseFour" to "colorFourTimes", "phraseMarkers" to "countMarkers",
        "phraseReferences" to "showReferences", "phraseColoredOnly" to "referencesOnlyForColored",
        "phraseStyleTwo" to "styleTwice", "phraseStyleThree" to "styleThreeTimes", "phraseStyleFour" to "styleFourTimes"
    )
    private val countNames = listOf("", "once", "twice", "threeTimes", "fourTimes", "fiveTimes", "sixTimes", "sevenTimes", "eightTimes")
    private val sides = mapOf("Whole verse" to "Verse with reference", "Unique beginning" to "Opening words", "Unique ending" to "Closing words")
    private val ranks = listOf("lists", "opening", "closing", "phrasesTwice", "phrasesThreeTimes", "phrasesFourTimes", "wordsOnce", "wordsTwice", "wordsThreeTimes")
    private val labels = Options(splitCountPriorities = true).priority
    private val styles = listOf("styleOnce", "styleTwice", "styleThreeTimes", "styleFourTimes", "phraseStyleTwo", "phraseStyleThree", "phraseStyleFour")

    private fun native(value: JsonElement): Any = when (value) {
        is JsonArray -> value.map(::native)
        is JsonObject -> value.mapValues { native(it.value) }
        is JsonPrimitive -> if (value.isString) value.content else value.booleanOrNull ?: value.intOrNull ?: value.double
    }
    private fun json(value: Any?): JsonElement = when (value) {
        is String -> JsonPrimitive(value)
        is Boolean -> JsonPrimitive(value)
        is Number -> JsonPrimitive(value)
        is Map<*, *> -> JsonObject(value.entries.associate { it.key.toString() to json(it.value) })
        is List<*> -> JsonArray(value.map(::json))
        else -> JsonNull
    }
    private fun mode(v: Any?) = if (v == ColorStyle.TEXT.rawValue) "Text" else "Background"
    private fun androidMode(v: Any?) = if (v == "Text") ColorStyle.TEXT.rawValue else ColorStyle.HIGHLIGHT.rawValue

    private fun markers(style: Props, list: Boolean): Props = buildMap {
        put(if (list) "savedBookends" else "bookends", mapOf("enabled" to (style["bookends"] == true),
            "opening" to (style["opening"] ?: "("), "closing" to (style["closing"] ?: ")")))
        for (key in listOf("superscript", "subscript")) style[key]?.let { put(key + "Text", it) }
    }
    private fun readStyle(style: Props): Props {
        val saved = style.obj("savedMarkers").ifEmpty { style }
        val ends = style.obj("savedBookends").ifEmpty { saved.obj("bookends") }
        return style + mapOf("bookends" to (ends["enabled"] == true), "opening" to (ends["opening"] ?: "("),
            "closing" to (ends["closing"] ?: ")"), "superscript" to (saved["superscriptText"] ?: ""),
            "subscript" to (saved["subscriptText"] ?: ""))
    }

    fun write(o: Options): Props {
        val p = OptionsJson.toJson(o).mapValues { native(it.value) }.toMutableMap()
        for (k in styles) p[k] = p.obj(k) + ("savedMarkers" to markers(p.obj(k), false)) + markers(p.obj(k), true)
        p["wordLists"] = o.wordLists.zip((p["wordLists"] as List<*>)).map { (list, item) ->
            @Suppress("UNCHECKED_CAST") val entry = item as Props
            entry + markers(entry.obj("markers"), true) + ("colorStyle" to mode(list.colorStyle.rawValue))
        }
        p["markPhrases"] = o.markPhrases == true
        p["concordanceOfPhrases"] = o.concordanceOfPhrases == true
        p["colorStyle"] = mode(p["colorStyle"])
        p["referencePlacement"] = if (o.endReferences) "At the end of the verse" else "After each word"
        p["savedMarkerPosition"] = if (o.markerBelow) "subscript" else "superscript"
        if (o.markerLetters) p["savedMarkerStyle"] = "letters"
        p["detailedPriorityOrder"] = o.detailedPriorityOrder.mapNotNull { ranks.getOrNull(labels.indexOf(it)) }
        p["flashcardVerseColoring"] = if (o.flashcardVerseColoring == FlashcardVerseColoring.WORDS) "Hide" else "Show"
        for ((key, side) in listOf("cardFrontContent" to o.cardFrontContent, "cardBackContent" to o.cardBackContent)) {
            p[key] = when {
                side.wordFrequency != null -> "Rare words"
                side.phraseCounts != null -> "Shared phrases"
                else -> sides[side.rawValue] ?: side.rawValue
            }
        }
        p["cardPhraseCounts"] = (2..8).associate { countNames[it] to (it in o.cardPhraseCounts) }
        p["cardWordCounts"] = (1..3).associate { countNames[it] to (it in o.cardWordCounts) }
        for ((a, b) in outline) p[b] = p.getValue(a)
        p["phraseMarking"] = phrase.entries.associate { it.value to p.getValue(it.key) } + mapOf(
            "colorStyle" to mode(p["phraseColorStyle"]), "savedMarkerPosition" to if (o.phraseBelow) "subscript" else "superscript",
            "savedMarkerStyle" to "letters").filterKeys { it != "savedMarkerStyle" || o.phraseLetters }
        for ((name, edge) in listOf("uniqueBeginning" to "opening", "uniqueEnding" to "closing")) {
            val divider = p[edge + "Divider"] as String
            p[name] = p.obj(edge + "Style") + mapOf("enabled" to (if (edge == "opening") o.underlineUniqueBeginnings else o.underlineUniqueEndings),
                "colored" to p.getValue(edge + "Colored"), "color" to p.getValue(edge + "Color"), "colorStyle" to mode(p[edge + "Mode"]),
                "marker" to divider, "showMarker" to divider.isNotEmpty())
        }
        return p
    }

    fun read(saved: Props): Options {
        require("wordLists" in saved && "markWords" in saved)
        val p = saved.toMutableMap()
        val ph = p.obj("phraseMarking")
        for ((a,b) in outline) p[b]?.let { p[a] = it }
        for ((a,b) in phrase) ph[b]?.let { p[a] = it }
        p["phraseColorStyle"] = androidMode(ph["colorStyle"])
        p["colorStyle"] = androidMode(p["colorStyle"])
        p["endReferences"] = p["referencePlacement"] == "At the end of the verse"
        p["markerBelow"] = p["savedMarkerPosition"] == "subscript"
        p["markerLetters"] = p["savedMarkerStyle"] == "letters"
        p["phraseBelow"] = ph["savedMarkerPosition"] == "subscript"
        p["phraseLetters"] = ph["savedMarkerStyle"] == "letters"
        p["detailedPriorityOrder"] = (p["detailedPriorityOrder"] as? List<*>)?.mapNotNull { labels.getOrNull(ranks.indexOf(it)) }.orEmpty()
        p["flashcardVerseColoring"] = if (p["flashcardVerseColoring"] == "Hide") "Words" else "Shared phrases"
        for (key in listOf("cardFrontContent", "cardBackContent")) sides.entries.firstOrNull { it.value == p[key] }?.let { p[key] = it.key }
        for (key in listOf("cardPhraseCounts", "cardWordCounts")) p[key] = countNames.indices.filter { p.obj(key)[countNames[it]] == true }
        for (key in styles) p[key] = readStyle(p.obj(key))
        for ((name, edge) in listOf("uniqueBeginning" to "opening", "uniqueEnding" to "closing")) {
            val v = p.obj(name)
            p[if (edge == "opening") "underlineUniqueBeginnings" else "underlineUniqueEndings"] = v["enabled"] != false
            p[edge + "Style"] = v
            p[edge + "Colored"] = v["colored"] == true
            v["color"]?.let { p[edge + "Color"] = it }
            p[edge + "Mode"] = androidMode(v["colorStyle"])
            p[edge + "Divider"] = if (v["showMarker"] == false) "" else v["marker"] ?: "/"
        }
        p["wordLists"] = (p["wordLists"] as List<*>).map {
            @Suppress("UNCHECKED_CAST") val v = it as Props
            v + mapOf("colorStyle" to androidMode(v["colorStyle"]), "markers" to readStyle(v))
        }
        return OptionsJson.decodingWithDefaults(json(p).toString()) ?: throw AppFailure("Invalid study settings.")
    }
}
