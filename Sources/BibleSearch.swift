import Foundation

/// The 66 books in Bible order, by `bookKey`, for ordering search results and choosing a testament.
enum Canon {
    static let books = [
        "genesis", "exodus", "leviticus", "numbers", "deuteronomy", "joshua", "judges", "ruth", "1samuel", "2samuel",
        "1kings", "2kings", "1chronicles", "2chronicles", "ezra", "nehemiah", "esther", "job", "psalms", "proverbs",
        "ecclesiastes", "songofsolomon", "isaiah", "jeremiah", "lamentations", "ezekiel", "daniel", "hosea", "joel", "amos",
        "obadiah", "jonah", "micah", "nahum", "habakkuk", "zephaniah", "haggai", "zechariah", "malachi",
        "matthew", "mark", "luke", "john", "acts", "romans", "1corinthians", "2corinthians", "galatians", "ephesians",
        "philippians", "colossians", "1thessalonians", "2thessalonians", "1timothy", "2timothy", "titus", "philemon", "hebrews", "james",
        "1peter", "2peter", "1john", "2john", "3john", "jude", "revelation",
    ]
    static let oldTestamentCount = 39
    private static let positions = Dictionary(uniqueKeysWithValues: books.enumerated().map { ($1, $0) })
    /// Where a book comes in the Bible (0 for Genesis), or nil for a book that isn't one of the 66.
    static func position(ofBook key: String) -> Int? { positions[key] }
}

/// Finds verses anywhere in the Bible by their words, so they can be added to the verse list. Words are
/// matched by the same rules as the comparison (case and punctuation ignored), and a word ending in `*`
/// matches every word starting that way ("lov*": love, loved, loveth, lovingkindness).
final class BibleSearch: Sendable {
    enum Match: String, CaseIterable, Identifiable, Sendable {
        case allWords = "All words", phrase = "Exact phrase", anyWord = "Any word"
        var id: Self { self }
    }
    enum Scope: Hashable, Sendable {
        case wholeBible, oldTestament, newTestament
        /// One book, by its `bookKey`.
        case book(String)
    }
    struct Hit: Identifiable, Sendable {
        let verse: Verse
        /// Where the matching words are in the verse's text, for showing them in bold.
        let matched: [NSRange]
        var id: String { verse.reference }
    }
    /// The first verses found (up to the limit asked for) and how many there are in all.
    struct Result: Sendable {
        let hits: [Hit]
        let total: Int
        static let empty = Result(hits: [], total: 0)
    }
    /// The most verses a search lists; the total is still counted beyond it.
    static let shownLimit = 2_000

    private struct Row: Sendable {
        let verse: Verse
        let book: String
        /// The book's place in the Bible, nil for a book that isn't one of the 66.
        let position: Int?
        let words: [Word]
        /// Each word's stem, for matching word forms.
        let stems: [String]
    }
    private let rows: [Row]
    /// The loaded books in Bible order (then any others alphabetically), for choosing one to search.
    let books: [(key: String, name: String)]

    init(_ bible: Bible) {
        let keys = bible.books.keys.sorted {
            (Canon.position(ofBook: $0) ?? Int.max, $0) < (Canon.position(ofBook: $1) ?? Int.max, $1)
        }
        books = keys.compactMap { key in bible.books[key]?.first.map { (key, $0.book) } }
        // Each spelling is stemmed once (the Bible has about 13,000).
        var stems = [String: String]()
        rows = keys.flatMap { key in
            let position = Canon.position(ofBook: key)
            return (bible.books[key] ?? []).map { verse in
                let words = Comparison.words(in: verse.text)
                let wordStems = words.map { word in
                    if let stem = stems[word.form] { return stem }
                    let stem = WordForms.stem(word.form)
                    stems[word.form] = stem
                    return stem
                }
                return Row(verse: verse, book: key, position: position, words: words, stems: wordStems)
            }
        }
    }

    /// One word of a query: a whole word, the start of words (typed with a trailing `*`), or any form
    /// of a word (by its stem, when matching word forms).
    enum Term: Equatable, Sendable {
        case word(String), prefix(String), stem(String)
        func matches(_ word: Word, stem: String) -> Bool {
            switch self {
            case .word(let spelling): word.form == spelling
            case .prefix(let start): word.form.hasPrefix(start)
            case .stem(let wanted): stem == wanted
            }
        }
        /// The term matching every form of its word.
        var anyForm: Term {
            if case .word(let spelling) = self { return .stem(WordForms.stem(spelling)) }
            return self
        }
    }

    /// The words of a query, keyed like the verses' words. Punctuation is ignored, so "God’s, love!" is
    /// two words; a `*` right after a word makes it a prefix.
    static func terms(_ query: String) -> [Term] {
        query.split(whereSeparator: \.isWhitespace).flatMap { piece -> [Term] in
            let keys = Comparison.keys(in: String(piece))
            guard piece.hasSuffix("*"), let last = keys.last else { return keys.map(Term.word) }
            return keys.dropLast().map(Term.word) + [.prefix(last)]
        }
    }

    /// With `wordForms`, a word matches its other forms too ("love" finds loved, loveth, loving).
    func search(_ query: String, match: Match, scope: Scope, wordForms: Bool = false, limit: Int = shownLimit) -> Result {
        let terms = wordForms ? Self.terms(query).map(\.anyForm) : Self.terms(query)
        guard !terms.isEmpty else { return .empty }
        var hits = [Hit](), total = 0
        for row in rows where Self.row(row, isIn: scope) {
            guard let matched = Self.matches(terms, in: row.words, stems: row.stems, match: match) else { continue }
            total += 1
            if hits.count < limit { hits.append(Hit(verse: row.verse, matched: matched)) }
        }
        return Result(hits: hits, total: total)
    }

    private static func row(_ row: Row, isIn scope: Scope) -> Bool {
        switch scope {
        case .wholeBible: true
        case .oldTestament: row.position.map { $0 < Canon.oldTestamentCount } ?? false
        case .newTestament: row.position.map { $0 >= Canon.oldTestamentCount } ?? false
        case .book(let key): row.book == key
        }
    }

    /// The text ranges of the words that make a verse match, or nil when it doesn't.
    private static func matches(_ terms: [Term], in words: [Word], stems: [String], match: Match) -> [NSRange]? {
        switch match {
        case .anyWord, .allWords:
            var found = [Bool](repeating: false, count: terms.count), ranges = [NSRange]()
            for (position, word) in words.enumerated() {
                var matched = false
                for (i, term) in terms.enumerated() where term.matches(word, stem: stems[position]) { found[i] = true; matched = true }
                if matched { ranges.append(word.range) }
            }
            let enough = match == .anyWord ? found.contains(true) : !found.contains(false)
            return enough ? ranges : nil
        case .phrase:
            guard words.count >= terms.count else { return nil }
            var ranges = [NSRange]()
            for start in 0...(words.count - terms.count)
            where terms.indices.allSatisfy({ terms[$0].matches(words[start + $0], stem: stems[start + $0]) }) {
                ranges += words[start..<start + terms.count].map(\.range)
            }
            return ranges.isEmpty ? nil : ranges
        }
    }

    /// References for the verse list, one per line, with verses that follow one another in a chapter
    /// joined into a range: John 3:16, John 3:17 and John 3:18 become "John 3:16–18".
    static func referenceLines(_ verses: [Verse]) -> [String] {
        var lines = [String]()
        var start: Verse?, end: Verse?
        func flush() {
            guard let start, let end else { return }
            lines.append(start.number == end.number ? start.reference : "\(start.reference)–\(end.number)")
        }
        for verse in verses {
            if let last = end, last.book == verse.book, last.chapter == verse.chapter, last.number + 1 == verse.number {
                end = verse
            } else {
                flush()
                start = verse
                end = verse
            }
        }
        flush()
        return lines
    }
}
