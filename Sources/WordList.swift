import AppKit

/// A named list of words and phrases (one per entry) highlighted in one color wherever they occur.
struct WordList: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var entries: [String]
    @SRGBColor var color: NSColor
    var opacity = 1.0
    var enabled = true
    // Optional so lists saved before custom markers still decode.
    var superscriptText: String?
    var subscriptText: String?

    struct Bookends: Codable, Hashable, Sendable {
        var enabled = false
        // Square brackets by default. Bookends saved switched on keep their own characters; the Print
        // preset sets parentheses itself.
        var opening = "["
        var closing = "]"
    }

    // Older lists have no saved bookends. Disabling them preserves the chosen text.
    private var savedBookends: Bookends?
    var bookends: Bookends {
        get { savedBookends ?? Bookends() }
        set { savedBookends = newValue == Bookends() ? nil : newValue }
    }

    var markers: CustomMarkers {
        get { CustomMarkers(bookends: bookends, superscriptText: superscriptText, subscriptText: subscriptText) }
        set {
            bookends = newValue.bookends
            superscriptText = newValue.superscriptText
            subscriptText = newValue.subscriptText
        }
    }

    var hasMarkers: Bool { markers.isActive }

    /// How a list's words are marked besides their color and markers, like a count's on the Style tab:
    /// bold, italic, a dotted underline, their other verses as references, and an occurrence number.
    struct Style: Codable, Hashable, Sendable {
        var bold = false, italic = false, underline = false
        /// After each list word or phrase, the other verses it's in (placed as Marking places references).
        var references = false
        /// After each list word or phrase, how many times it occurs in the verses (¹ ² ³ or A B C).
        var occurrences = false
        /// Whether the style changes anything.
        var isActive: Bool { self != Style() }
    }
    /// Whether the list colors its words (highlights them, or colors their text). Off, a list that's on
    /// still marks its words with its other settings (B I U, markers, numbers, references). Older lists
    /// have none: colored.
    private var savedColored: Bool?
    var colored: Bool {
        get { savedColored ?? true }
        set { savedColored = newValue ? nil : false }
    }
    /// Whether the list marks anything visible: its color (with colors on), markers or style.
    func marksWords(useColors: Bool) -> Bool { (useColors && colored) || hasMarkers || style.isActive }

    /// Whether the list matches other forms of its words too ("love" also marks loved, loveth, loving),
    /// by their stems as Same word: Word forms finds them. Older lists have none: off, exact spelling.
    private var savedMatchesForms: Bool?
    var matchesForms: Bool {
        get { savedMatchesForms ?? false }
        set { savedMatchesForms = newValue ? true : nil }
    }

    /// Whether the list only marks the verses, left out of the word index and Word lists flash cards
    /// (a list that's on is in both otherwise). Older lists have none: off.
    private var savedStyleOnly: Bool?
    var styleOnly: Bool {
        get { savedStyleOnly ?? false }
        set { savedStyleOnly = newValue ? true : nil }
    }

    // Older lists have no style; a plain one is saved as nil so they still decode the same.
    private var savedStyle: Style?
    var style: Style {
        get { savedStyle ?? Style() }
        set { savedStyle = newValue == Style() ? nil : newValue }
    }
    /// Another list whose color (and opacity) this one shares, so several lists highlight in one color.
    var sharesColorWith: UUID? = nil
    /// The built-in list this came from, if any (its resource name).
    var builtIn: String? = nil
    /// Whether the list colors its words (`.text`) or highlights them (`.highlight`, also nil: lists saved
    /// before the choice existed). Optional so those lists still load. Lists sharing a color share this too.
    var colorStyle: ColorStyle? = nil

    /// Shown with the built-in lists, which were sorted by software and so aren't authoritative.
    static let builtInNote = "The built-in lists were sorted automatically from the KJV, so some words may be missing or in the wrong list (about 580 rare names are only in Proper Nouns). Edit them freely."

    /// The lists that ship with the app, generated from the KJV (see Tools/make-word-lists.swift).
    static let builtInNames = ["Place Names", "Nouns", "Proper Nouns", "Verbs", "Names of People", "Names of Things", "Body Parts", "Animals"]
    /// The lists version 1.0 came with: every later one is new to someone who started with 1.0.
    static let firstBuiltInNames = ["Place Names", "Nouns", "Proper Nouns", "Verbs", "Names of People", "Names of Things"]

    /// Entries the built-in lists shipped with by mistake: "I." matched every "I" as a place or proper
    /// noun, and "O" every "O LORD" as a noun. They're left out of lists saved before the fix.
    static let strayBuiltInEntries: [String: Set<String>] = ["Place Names": ["I."], "Proper Nouns": ["I."], "Nouns": ["O"]]

    /// The lists without the stray built-in entries (only in lists that came from the built-in ones).
    static func removingStrayEntries(_ lists: [WordList]) -> [WordList] {
        lists.map { list in
            guard let name = list.builtIn, let stray = strayBuiltInEntries[name] else { return list }
            var fixed = list
            fixed.entries.removeAll(where: stray.contains)
            return fixed
        }
    }

    /// A built-in list from the app's resources, switched off until chosen.
    static func builtInList(_ name: String, color: NSColor, bundle: Bundle = .main) -> WordList? {
        guard let url = bundle.url(forResource: name, withExtension: "txt", subdirectory: "Word Lists"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var list = WordList(name: name, entries: entries(from: text), color: color)
        list.enabled = false
        list.builtIn = name
        return list
    }

    /// Standard highlighter colors for new lists, in turn: yellow, orange, aqua, rose, mint, sand.
    static let defaultColors: [NSColor] = [
        NSColor(srgbRed: 255/255, green: 236/255, blue: 105/255, alpha: 1),
        NSColor(srgbRed: 255/255, green: 196/255, blue: 120/255, alpha: 1),
        NSColor(srgbRed: 140/255, green: 226/255, blue: 222/255, alpha: 1),
        NSColor(srgbRed: 255/255, green: 168/255, blue: 168/255, alpha: 1),
        NSColor(srgbRed: 174/255, green: 240/255, blue: 202/255, alpha: 1),
        NSColor(srgbRed: 236/255, green: 214/255, blue: 170/255, alpha: 1),
    ]
    static let maximumFileSize = 5_000_000

    init(name: String, entries: [String], color: NSColor) {
        self.name = name
        self.entries = entries
        _color = SRGBColor(wrappedValue: color)
    }

    /// Entries from a text file or typed text: one per line, or separated by commas, semicolons or tabs.
    /// Blank and duplicate entries are dropped; the original spelling is kept for display.
    static func entries(from text: String) -> [String] {
        var seen = Set<String>()
        return text.components(separatedBy: CharacterSet(charactersIn: "\n\r,;\t"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !Comparison.keys(in: $0).isEmpty && seen.insert(Comparison.keys(in: $0).joined(separator: " ")).inserted }
    }

    /// The list's entries as comparison keys: single words, and phrases of two or more words. Cached by
    /// entries, since previews rebuild documents often and the built-in lists have thousands of entries.
    var keys: (words: Set<String>, phrases: [[String]]) {
        if let cached = Self.keyCache.withLock({ $0[entries] }) { return cached }
        var words = Set<String>(), phrases = [[String]]()
        for entry in entries {
            let keys = Comparison.keys(in: entry)
            if keys.count == 1 { words.insert(keys[0]) } else if keys.count > 1 { phrases.append(keys) }
        }
        Self.keyCache.withLock { cache in
            if cache.count > 64 { cache.removeAll() }
            cache[entries] = (words, phrases)
        }
        return (words, phrases)
    }
    private static let keyCache = Locked([[String]: (words: Set<String>, phrases: [[String]])]())

    /// The keys a verse's words are matched against: the list's keys, stemmed when it matches word forms.
    var matchKeys: (words: Set<String>, phrases: [[String]]) {
        guard matchesForms else { return keys }
        if let cached = Self.stemCache.withLock({ $0[entries] }) { return cached }
        let plain = keys
        let stemmed = (Set(plain.words.map(WordForms.stem)), plain.phrases.map { $0.map(WordForms.stem) })
        Self.stemCache.withLock { cache in
            if cache.count > 64 { cache.removeAll() }
            cache[entries] = stemmed
        }
        return stemmed
    }
    private static let stemCache = Locked([[String]: (words: Set<String>, phrases: [[String]])]())
}
