import Foundation

/// What counts as "the same word" when counting and comparing.
enum WordMatching: String, CaseIterable, Codable, Identifiable, Sendable {
    /// The same spelling (ignoring case): "love" and "loved" are different words.
    case exact
    /// The same word in any form: love, loved, lovest, loveth and loving are one word, and so are
    /// spake, speak and spoken.
    case forms
    /// The same Hebrew or Greek word behind the English, by its Strong's number (KJV only): "love" in
    /// John 21:15 (agapaō) and 21:17 (phileō) are different words, while "charity" and "love" in
    /// 1 Corinthians 13 and 1 John 4 can be the same.
    case strongs

    var id: Self { self }
    var title: String {
        switch self {
        case .exact: "Exact spelling"
        case .forms: "Word forms"
        case .strongs: "Original language (Strong’s)"
        }
    }
    var summary: String {
        switch self {
        case .exact: "love and loved are different words"
        case .forms: "love, loved, loveth and loving are one word"
        case .strongs: "words translating the same Hebrew or Greek word are one word"
        }
    }
}

/// Reduces a word to a stem shared by its forms, with the King James Version's endings in mind
/// (-eth, -est, -edst) as well as today's (-s, -ed, -ing), and its common irregular verbs and plurals.
/// The stem is only a matching key ("lov" for love, loved, loveth), never shown.
enum WordForms {
    /// Irregular forms and the word they're a form of.
    private static let irregular: [String: String] = {
        let groups: [String: [String]] = [
            "be": ["am", "is", "are", "was", "were", "been", "being", "art", "wast", "wert"],
            "have": ["has", "hath", "had", "hast", "hadst", "having"],
            "do": ["does", "doth", "did", "didst", "doest", "doeth", "done", "doing"],
            "say": ["says", "saith", "said", "saidst", "sayest", "saying"],
            "go": ["goes", "goeth", "went", "gone", "going", "goest"],
            "come": ["came"], "speak": ["spake", "spoke", "spoken"], "give": ["gave", "given"],
            "take": ["took", "taken"], "make": ["made"], "know": ["knew", "known"],
            "see": ["saw", "seen", "seeth", "seest", "seeing"], "bring": ["brought"], "think": ["thought"],
            "seek": ["sought"], "eat": ["ate", "eaten"], "write": ["wrote", "written"], "smite": ["smote", "smitten"],
            "arise": ["arose", "arisen"], "bear": ["bare", "born", "borne"], "begin": ["began", "begun"],
            "fall": ["fell", "fallen"], "find": ["found"], "stand": ["stood"], "understand": ["understood"],
            "sit": ["sat"], "hear": ["heard"], "tell": ["told"], "sell": ["sold"], "keep": ["kept"],
            "sleep": ["slept"], "send": ["sent"], "build": ["built"], "hold": ["held"], "flee": ["fled"],
            "meet": ["met"], "sing": ["sang", "sung"], "drink": ["drank", "drunk"], "run": ["ran"],
            "shall": ["shalt"], "will": ["wilt"], "can": ["canst"], "slay": ["slew", "slain"],
            "fight": ["fought"], "catch": ["caught"], "teach": ["taught"], "buy": ["bought"],
            "forsake": ["forsook", "forsaken"], "choose": ["chose", "chosen"], "forget": ["forgot", "forgotten"],
            "beget": ["begat", "begotten"], "break": ["brake", "broke", "broken"], "drive": ["drove", "driven"],
            "ride": ["rode", "ridden"], "grow": ["grew", "grown"], "throw": ["threw", "thrown"], "draw": ["drew", "drawn"],
            "fly": ["flew", "flown"], "hide": ["hid", "hidden"], "win": ["won"], "swear": ["sware", "sworn"],
            "wear": ["wore", "worn"], "lay": ["laid"], "pay": ["paid"], "bless": ["blest"],
            "man": ["men"], "woman": ["women"], "child": ["children"], "brother": ["brethren"],
            "foot": ["feet"], "tooth": ["teeth"], "ox": ["oxen"],
            "die": ["died", "dieth", "diest", "dying"], "lie": ["lied", "lieth", "liest", "lying"],
            // Nouns that are the same word as a verb: baptism and the Baptist are baptize's.
            "baptize": ["baptism", "baptisms", "baptist", "baptists"],
        ]
        var map = [String: String]()
        for (word, forms) in groups { for form in forms { map[form] = word } }
        return map
    }()
    /// Words that only look like they end in -est, -eth or -ing.
    private static let unchanged: Set<String> = [
        "priest", "beast", "feast", "east", "west", "least", "forest", "harvest", "honest", "interest", "request",
        "guest", "breast", "chest", "conquest", "manifest", "earnest", "tempest", "wrest", "arrest", "unrest",
        "suggest", "digest", "molest", "modest", "protest", "contest", "behest", "crest", "quest", "invest",
        "morning", "evening", "nothing", "anything", "something", "everything", "king", "thing", "ring", "wing",
        "sing", "spring", "string", "bring", "sling", "swing", "sting", "cling", "during",
    ]
    private static let vowels = Set("aeiouy")

    /// The stem of a comparison key (lowercase, as `Comparison.keys(in:)` gives).
    static func stem(_ key: String) -> String {
        var word = key
        if word.hasSuffix("'s") { word.removeLast(2) }
        if let base = irregular[word] { return finish(base) }
        guard word.count > 3, word.allSatisfy(\.isLetter), !unchanged.contains(word) else { return word }
        // A plural or verb -s first, so "offerings" goes on to lose its -ing.
        if let single = singular(word) {
            word = single
            if let base = irregular[word] { return finish(base) }
            if unchanged.contains(word) { return word }
        }
        return finish(withoutVerbEnding(word))
    }

    /// "cities" → "city", "loves" → "love"; nil when the word doesn't end in a plural or verb -s
    /// (bless, Jesus, this).
    private static func singular(_ word: String) -> String? {
        if word.hasSuffix("ies"), word.count - 3 >= 2 { return word.dropLast(3) + "y" }
        guard word.hasSuffix("s"), !word.hasSuffix("ss"), !word.hasSuffix("us"), !word.hasSuffix("is"), word.count - 1 >= 3 else { return nil }
        return String(word.dropLast())
    }

    /// The word without one verb ending, longest first: -edst, -eth, -est, -ing, -ed, with -ied and its
    /// kin back to -y ("carried" → "carry"). An ending stays when too little (or no vowel) would be left.
    private static func withoutVerbEnding(_ word: String) -> String {
        let endings: [(suffix: String, keep: Int, replacement: String, needsVowel: Bool)] = [
            ("iedst", 2, "y", false), ("edst", 3, "", true), ("iest", 2, "y", false), ("ieth", 2, "y", false),
            ("ied", 2, "y", false), ("eth", 2, "", true), ("est", 2, "", true), ("ing", 3, "", true), ("ed", 3, "", true),
        ]
        for ending in endings where word.hasSuffix(ending.suffix) {
            // -eed is part of words like "need" and "seed".
            if ending.suffix == "ed" && word.hasSuffix("eed") { continue }
            let rest = word.dropLast(ending.suffix.count)
            guard rest.count >= ending.keep, !ending.needsVowel || rest.contains(where: vowels.contains) else { continue }
            return rest + ending.replacement
        }
        return word
    }

    /// A silent e goes, so "love" meets "lov(ed)", and a doubled final consonant is undoubled, so
    /// "sinn(ed)" meets "sin". Short words are left alone ("the", "add", "inn").
    private static func finish(_ word: String) -> String {
        var stem = word
        if stem.count > 3, stem.hasSuffix("e") { stem.removeLast() }
        if stem.count > 3, let last = stem.last, last == stem.dropLast().last, !"lsz".contains(last), !vowels.contains(last) {
            stem.removeLast()
        }
        return stem
    }
}
