package org.versecomparer.core

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlinx.serialization.json.*

enum class Translation(val title: String) {
    KJV("King James Version"), ASV("American Standard Version"),
    YLT("Young’s Literal Translation"), BSB("Berean Standard Bible");
    val folder get() = if (this == KJV) "Bible Books" else "Translations/$name"
}

enum class WordMatching(override val rawValue: String, val label: String) : RawValued {
    EXACT("exact", "Exact spelling"), FORMS("forms", "Word forms"), STRONGS("strongs", "Strong’s numbers")
}

class Strongs(tagsJson: String, dictionaryJson: String) {
    private val tags = Json.parseToJsonElement(tagsJson).jsonObject
    private val dictionary = Json.parseToJsonElement(dictionaryJson).jsonObject

    fun numbers(verse: Verse, size: Int) = tags[verse.reference]?.jsonPrimitive?.content?.split(' ')?.takeIf { it.size == size }
    fun display(key: String, definition: Boolean = false) = key.split('+').joinToString(if (definition) "\n" else ", ") { id ->
        val fields = dictionary[id]?.jsonArray ?: return@joinToString id
        (listOf(id) + fields.take(2).map { it.jsonPrimitive.content }).filter(String::isNotBlank).joinToString(" ") +
            if (definition) "\n" + fields[2].jsonPrimitive.content else ""
    }
}

object WordForms {
    private val irregular = mapOf(
        "am" to "be", "is" to "be", "are" to "be", "was" to "be", "were" to "be", "been" to "be", "being" to "be", "art" to "be", "wast" to "be", "wert" to "be",
        "has" to "have", "hath" to "have", "had" to "have", "hast" to "have", "hadst" to "have", "having" to "have",
        "does" to "do", "doth" to "do", "did" to "do", "didst" to "do", "doest" to "do", "doeth" to "do", "done" to "do", "doing" to "do",
        "says" to "say", "saith" to "say", "said" to "say", "saidst" to "say", "sayest" to "say", "saying" to "say",
        "goes" to "go", "goeth" to "go", "went" to "go", "gone" to "go", "going" to "go", "goest" to "go",
        "came" to "come",
        "spake" to "speak", "spoke" to "speak", "spoken" to "speak",
        "gave" to "give", "given" to "give",
        "took" to "take", "taken" to "take",
        "made" to "make",
        "knew" to "know", "known" to "know",
        "saw" to "see", "seen" to "see", "seeth" to "see", "seest" to "see", "seeing" to "see",
        "brought" to "bring",
        "thought" to "think",
        "sought" to "seek",
        "ate" to "eat", "eaten" to "eat",
        "wrote" to "write", "written" to "write",
        "smote" to "smite", "smitten" to "smite",
        "arose" to "arise", "arisen" to "arise",
        "bare" to "bear", "born" to "bear", "borne" to "bear",
        "began" to "begin", "begun" to "begin",
        "fell" to "fall", "fallen" to "fall",
        "found" to "find",
        "stood" to "stand",
        "understood" to "understand",
        "sat" to "sit",
        "heard" to "hear",
        "told" to "tell",
        "sold" to "sell",
        "kept" to "keep",
        "slept" to "sleep",
        "sent" to "send",
        "built" to "build",
        "held" to "hold",
        "fled" to "flee",
        "met" to "meet",
        "sang" to "sing", "sung" to "sing",
        "drank" to "drink", "drunk" to "drink",
        "ran" to "run",
        "shalt" to "shall",
        "wilt" to "will",
        "canst" to "can",
        "slew" to "slay", "slain" to "slay",
        "fought" to "fight",
        "caught" to "catch",
        "taught" to "teach",
        "bought" to "buy",
        "forsook" to "forsake", "forsaken" to "forsake",
        "chose" to "choose", "chosen" to "choose",
        "forgot" to "forget", "forgotten" to "forget",
        "begat" to "beget", "begotten" to "beget",
        "brake" to "break", "broke" to "break", "broken" to "break",
        "drove" to "drive", "driven" to "drive",
        "rode" to "ride", "ridden" to "ride",
        "grew" to "grow", "grown" to "grow",
        "threw" to "throw", "thrown" to "throw",
        "drew" to "draw", "drawn" to "draw",
        "flew" to "fly", "flown" to "fly",
        "hid" to "hide", "hidden" to "hide",
        "won" to "win",
        "sware" to "swear", "sworn" to "swear",
        "wore" to "wear", "worn" to "wear",
        "laid" to "lay",
        "paid" to "pay",
        "blest" to "bless",
        "men" to "man",
        "women" to "woman",
        "children" to "child",
        "brethren" to "brother",
        "feet" to "foot",
        "teeth" to "tooth",
        "oxen" to "ox",
        "died" to "die", "dieth" to "die", "diest" to "die", "dying" to "die",
        "lied" to "lie", "lieth" to "lie", "liest" to "lie", "lying" to "lie"
    )
    private val unchanged = setOf(
        "priest", "beast", "feast", "east", "west", "least", "forest", "harvest", "honest", "interest", "request",
        "guest", "breast", "chest", "conquest", "manifest", "earnest", "tempest", "wrest", "arrest", "unrest",
        "suggest", "digest", "molest", "modest", "protest", "contest", "behest", "crest", "quest", "invest",
        "morning", "evening", "nothing", "anything", "something", "everything", "king", "thing", "ring", "wing",
        "sing", "spring", "string", "bring", "sling", "swing", "sting", "cling", "during",
    )
    private val endings = listOf("iedst", "edst", "iest", "ieth", "ied", "eth", "est", "ing", "ed")
    fun stem(key: String): String {
        var word = key.removeSuffix("'s")
        irregular[word]?.let { return finish(it) }
        if (word.length <= 3 || word in unchanged || !word.all(Char::isLetter)) return word
        word = when {
            word.endsWith("ies") && word.length >= 5 -> word.dropLast(3) + "y"
            word.endsWith('s') && word[word.lastIndex - 1] !in "sui" -> word.dropLast(1)
            else -> word
        }
        irregular[word]?.let { return finish(it) }
        if (word in unchanged) return word
        for (suffix in endings) {
            if (!word.endsWith(suffix) || suffix == "ed" && word.endsWith("eed")) continue
            val rest = word.dropLast(suffix.length)
            if (rest.length < 2) continue
            if (suffix.startsWith("ie")) return finish(rest + "y")
            if (rest.length == 2 && suffix != "eth" && suffix != "est") continue
            if (rest.any { it in "aeiouy" }) return finish(rest)
        }
        return finish(word)
    }

    private fun finish(word: String): String {
        val root = if (word.length > 3) word.removeSuffix("e") else word
        return if (root.length > 3 && root.last() == root[root.lastIndex - 1] && root.last() !in "lszaeiouy") root.dropLast(1) else root
    }
}

val canon = listOf(
    "genesis", "exodus", "leviticus", "numbers", "deuteronomy", "joshua", "judges", "ruth", "1samuel", "2samuel",
        "1kings", "2kings", "1chronicles", "2chronicles", "ezra", "nehemiah", "esther", "job", "psalms", "proverbs",
        "ecclesiastes", "songofsolomon", "isaiah", "jeremiah", "lamentations", "ezekiel", "daniel", "hosea", "joel", "amos",
        "obadiah", "jonah", "micah", "nahum", "habakkuk", "zephaniah", "haggai", "zechariah", "malachi",
        "matthew", "mark", "luke", "john", "acts", "romans", "1corinthians", "2corinthians", "galatians", "ephesians",
        "philippians", "colossians", "1thessalonians", "2thessalonians", "1timothy", "2timothy", "titus", "philemon", "hebrews", "james",
        "1peter", "2peter", "1john", "2john", "3john", "jude", "revelation",
)
val abbreviations = mapOf(
    "genesis" to "Gen", "exodus" to "Ex", "leviticus" to "Lev", "numbers" to "Num", "deuteronomy" to "Deut",
        "joshua" to "Josh", "judges" to "Judg", "ruth" to "Ruth", "1samuel" to "1 Sam", "2samuel" to "2 Sam",
        "1kings" to "1 Kgs", "2kings" to "2 Kgs", "1chronicles" to "1 Chr", "2chronicles" to "2 Chr",
        "ezra" to "Ezra", "nehemiah" to "Neh", "esther" to "Est", "job" to "Job", "psalm" to "Ps", "psalms" to "Ps",
        "proverbs" to "Prov", "ecclesiastes" to "Eccl", "songofsolomon" to "Song", "isaiah" to "Isa",
        "jeremiah" to "Jer", "lamentations" to "Lam", "ezekiel" to "Ezek", "daniel" to "Dan", "hosea" to "Hos",
        "joel" to "Joel", "amos" to "Amos", "obadiah" to "Obad", "jonah" to "Jonah", "micah" to "Mic",
        "nahum" to "Nah", "habakkuk" to "Hab", "zephaniah" to "Zeph", "haggai" to "Hag",
        "zechariah" to "Zech", "malachi" to "Mal", "matthew" to "Matt", "mark" to "Mark", "luke" to "Luke",
        "john" to "Jn", "acts" to "Acts", "romans" to "Rom", "1corinthians" to "1 Cor", "2corinthians" to "2 Cor",
        "galatians" to "Gal", "ephesians" to "Eph", "philippians" to "Phil", "colossians" to "Col",
        "1thessalonians" to "1 Thess", "2thessalonians" to "2 Thess", "1timothy" to "1 Tim", "2timothy" to "2 Tim",
        "titus" to "Titus", "philemon" to "Phlm", "hebrews" to "Heb", "james" to "Jas", "1peter" to "1 Pet",
        "2peter" to "2 Pet", "1john" to "1 Jn", "2john" to "2 Jn", "3john" to "3 Jn", "jude" to "Jude",
        "revelation" to "Rev",

)
enum class SearchMatch(val label: String) { ALL("All words"), PHRASE("Exact phrase"), ANY("Any word") }

/** Keep one integer per token. Only tokenize matching rows again to recover highlight offsets. */
class BibleSearch(bible: Bible, input: java.io.DataInputStream? = null) {
    private val ids = mutableMapOf<String, Int>()
    private val rows = bible.books.keys.sortedWith(compareBy<String> { canon.indexOf(it).let { n -> if (n < 0) 66 else n } }.thenBy { it })
        .flatMap { bible.books.getValue(it) }
    private val words = if (input != null) {
        repeat(input.readInt()) { ids[input.readUTF()] = it }
        require(input.readInt() == rows.size)
        rows.map { IntArray(input.readUnsignedShort()) { input.readUnsignedShort() } }
    } else rows.map { verse -> Comparison.tokenize(verse.text).map { ids.getOrPut(it.key) { ids.size } }.toIntArray() }
    internal fun write(out: java.io.DataOutputStream) {
        require(ids.size <= 65536)
        out.writeInt(ids.size)
        ids.keys.forEach(out::writeUTF)
        out.writeInt(words.size)
        words.forEach { row ->
            require(row.size <= 65535)
            out.writeShort(row.size)
            row.forEach(out::writeShort)
        }
    }

    private val stems by lazy { ids.keys.map(WordForms::stem) }
    data class Hit(val verse: Verse, val matched: List<IntRange>)
    data class Result(val hits: List<Hit>, val total: Int)

    fun search(query: String, match: SearchMatch = SearchMatch.ALL, scope: String = "", forms: Boolean = false, limit: Int = 2000): Result {
        val terms = query.split(Regex("\\s+")).flatMap { piece ->
            val keys = Comparison.keys(piece)
            keys.mapIndexed { i, key -> key to (piece.endsWith('*') && i == keys.lastIndex) }
        }
        if (terms.isEmpty()) return Result(emptyList(), 0)
        if (terms.size > 64) throw AppFailure("Search for up to 64 words at once.")
        val masks = LongArray(ids.size)
        terms.forEachIndexed { index, (term, prefix) ->
            val bit = 1L shl index
            val stem = WordForms.stem(term)
            for ((key, id) in ids) {
                if (when { prefix -> key.startsWith(term); forms -> stems[id] == stem; else -> key == term })
                    masks[id] = masks[id] or bit
            }
        }
        val all = if (terms.size == 64) -1L else (1L shl terms.size) - 1
        val hits = mutableListOf<Hit>()
        var total = 0
        rows.forEachIndexed { i, verse ->
            if (scope.isNotEmpty()) {
                val key = bookKey(verse.book)
                if (when (scope) { "OT" -> canon.indexOf(key) !in 0..38; "NT" -> canon.indexOf(key) !in 39..65; else -> key != scope }) return@forEachIndexed
            }
            val row = words[i]
            var found = 0L
            for (id in row) found = found or masks[id]
            if (found == 0L || match != SearchMatch.ANY && found != all) return@forEachIndexed
            val matched = BooleanArray(row.size)
            if (match == SearchMatch.PHRASE) {
                for (start in 0..row.size - terms.size) {
                    if (terms.indices.all { (masks[row[start + it]] and (1L shl it)) != 0L })
                        matched.fill(true, start, start + terms.size)
                }
                if (matched.none { it }) return@forEachIndexed
            } else row.indices.forEach { matched[it] = masks[row[it]] != 0L }
            total++
            if (hits.size < limit) hits += Hit(verse, Comparison.tokenize(verse.text).mapIndexedNotNull { j, word ->
                if (matched[j]) word.start until word.end else null
            })
        }
        return Result(hits, total)
    }
}

fun Bible.appendVerses(input: String, additions: List<Verse>): String {
    val seen = select(input).verses.mapTo(hashSetOf()) { it.reference }
    val rows = additions.filter { seen.add(it.reference) }
    if (rows.isEmpty()) return input
    return buildString {
        append(input.trimEnd())
        var i = 0
        while (i < rows.size) {
            val first = rows[i++]
            var last = first
            while (i < rows.size && rows[i].book == first.book && rows[i].chapter == first.chapter && rows[i].number == last.number + 1)
                last = rows[i++]
            if (isNotEmpty()) append('\n')
            append(first.reference)
            if (last != first) append("–${last.number}")
        }
    }
}

/** Treasury of Scripture Knowledge, packed little-endian TSK2 data supplied with the app. */
class Treasury(bytes: ByteArray) {
    private val codes: IntArray
    private val starts: IntArray
    private val labels: IntArray
    private val offsets: IntArray
    private val links: IntArray
    private val words: List<String>
    init {
        val data = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
        fun ints(n: Int): IntArray {
            require(n in 0..data.remaining() / 4)
            return IntArray(n) { data.int }
        }
        fun lines(n: Int) = ByteArray(n).also { data.get(it) }.decodeToString().split('\n')
        require(lines(4).single() == "TSK2")
        val sizes = ints(5)
        codes = ints(sizes[0])
        starts = ints(sizes[0] + 1)
        labels = ints(sizes[1])
        offsets = ints(sizes[1] + 1)
        links = ints(sizes[2])
        words = lines(sizes[3])
        require(lines(sizes[4]).size == 66 && !data.hasRemaining())
    }

    data class Suggestion(val reference: String, val verses: List<Verse>, val sources: MutableMap<String, String>) {
        val reason get() = "Linked from " + sources.entries.joinToString(" and ") { "“${it.value}” in ${it.key}" }
    }

    fun suggestions(list: List<Verse>, bible: Bible): List<Suggestion> {
        val listed = list.mapTo(hashSetOf()) { it.reference }
        val found = mutableMapOf<Int, Suggestion>()
        for (v in list) {
            if (v.chapter !in 1..255 || v.number !in 1..255) continue
            val index = codes.binarySearch((canon.indexOf(bookKey(v.book)) shl 24) or (v.chapter shl 16) or (v.number * 257))
            if (index < 0) continue
            for (e in starts[index] until starts[index + 1]) for (r in offsets[e] until offsets[e + 1]) {
                val code = links[r]
                val suggestion = found[code] ?: run {
                    val book = bible.books[canon[code ushr 24]] ?: return@run null
                    val chapter = code ushr 16 and 255
                    val first = code ushr 8 and 255
                    val last = code and 255
                    val pos = book.binarySearch { if (it.chapter != chapter) it.chapter.compareTo(chapter) else it.number.compareTo(first) }
                    if (pos < 0) return@run null
                    val group = book.asSequence().drop(pos).takeWhile { it.chapter == chapter && it.number <= last }.toList()
                    if (group.lastOrNull()?.number != last || group.all { it.reference in listed }) return@run null
                    Suggestion(group.first().reference + if (last == first) "" else "–$last", group, linkedMapOf()).also { found[code] = it }
                } ?: continue
                suggestion.sources.putIfAbsent(v.reference, words[labels[e]])
            }
        }
        return found.entries.sortedWith(compareByDescending<Map.Entry<Int, Suggestion>> { it.value.sources.size }.thenBy { it.key }).map { it.value }
    }
}
