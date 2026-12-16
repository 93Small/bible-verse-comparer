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

    /// The index keeps each distinct spelling once and, for every word of the Bible, only its spelling's
    /// number and where it is in its verse: about 13,000 strings and 8 bytes a word (some 790,000 words),
    /// instead of three strings per word.
    private let verses: [Verse]
    /// Each verse's book, as an index into `bookKeys` (whose places in the Bible are in `bookPositions`).
    private let verseBooks: [UInt16]
    private let bookKeys: [String]
    private let bookPositions: [Int?]
    /// Verse `i`'s words are `wordStarts[i]..<wordStarts[i + 1]` in the arrays below.
    private let wordStarts: [Int32]
    /// Each word's spelling (an index into `spellings`) and its range in its verse's text.
    private let wordSpellings: [Int32]
    private let wordLocations: [UInt16]
    private let wordLengths: [UInt16]
    /// The distinct spellings (lowercased, as comparison keys), each one's stem's number, and lookups.
    private let spellings: [String]
    private let spellingStems: [Int32]
    private let spellingIndex: [String: Int32]
    private let stemIndex: [String: Int32]
    /// The loaded books in Bible order (then any others alphabetically), for choosing one to search.
    let books: [(key: String, name: String)]

    /// About how many bytes the index keeps, not counting the Bible's own verses (for the tests'
    /// check that it stays small): its arrays, plus each string and table entry at a typical cost.
    var storedBytes: Int {
        func size<T>(_ array: [T]) -> Int { array.count * MemoryLayout<T>.stride }
        let strings = spellings.reduce(0) { $0 + 16 + $1.utf8.count } + stemIndex.keys.reduce(0) { $0 + 16 + $1.utf8.count }
        return size(verses) + size(verseBooks) + size(wordStarts) + size(wordSpellings) + size(wordLocations)
            + size(wordLengths) + size(spellingStems) + strings + (spellingIndex.count + stemIndex.count) * 40
    }

    init(_ bible: Bible) {
        let keys = bible.books.keys.sorted {
            (Canon.position(ofBook: $0) ?? Int.max, $0) < (Canon.position(ofBook: $1) ?? Int.max, $1)
        }
        books = keys.compactMap { key in bible.books[key]?.first.map { (key, $0.book) } }
        bookKeys = keys
        bookPositions = keys.map(Canon.position(ofBook:))

        /// One book's words, split on a core of its own: its own spellings, and its words as indices into them.
        struct Chunk {
            var spellings = [String](), index = [String: Int32]()
            var words = [Int32](), locations = [UInt16](), lengths = [UInt16](), counts = [Int32]()
        }
        let books = keys.map { bible.books[$0] ?? [] }
        let chunks = Locked([Chunk?](repeating: nil, count: books.count))
        DispatchQueue.concurrentPerform(iterations: books.count) { book in
            var chunk = Chunk()
            for verse in books[book] {
                // Splitting a verse makes temporary Objective-C strings; free them as each verse is done.
                let words = autoreleasepool { Comparison.words(in: verse.text) }
                chunk.counts.append(Int32(words.count))
                for word in words {
                    let id: Int32
                    if let known = chunk.index[word.form] { id = known } else {
                        id = Int32(chunk.spellings.count)
                        chunk.spellings.append(word.form)
                        chunk.index[word.form] = id
                    }
                    chunk.words.append(id)
                    // Verses are far shorter than 65,536 UTF-16 units.
                    chunk.locations.append(UInt16(clamping: word.range.location))
                    chunk.lengths.append(UInt16(clamping: word.range.length))
                }
            }
            chunks.withLock { $0[book] = chunk }
        }

        // Join the books' spellings into one list, renumbering each book's words.
        var spellings = [String](), spellingIndex = [String: Int32]()
        var verses = [Verse](), verseBooks = [UInt16](), starts: [Int32] = [0]
        var wordSpellings = [Int32](), locations = [UInt16](), lengths = [UInt16]()
        for (book, chunk) in chunks.withLock({ $0 }).enumerated() {
            guard let chunk else { continue }
            let global = chunk.spellings.map { spelling -> Int32 in
                if let known = spellingIndex[spelling] { return known }
                let id = Int32(spellings.count)
                spellings.append(spelling)
                spellingIndex[spelling] = id
                return id
            }
            wordSpellings += chunk.words.map { global[Int($0)] }
            locations += chunk.locations
            lengths += chunk.lengths
            verses += books[book]
            verseBooks += Array(repeating: UInt16(book), count: books[book].count)
            for count in chunk.counts { starts.append(starts[starts.count - 1] + count) }
        }
        // Each spelling is stemmed once, for matching word forms.
        var stemIndex = [String: Int32]()
        spellingStems = spellings.map { spelling in
            let stem = WordForms.stem(spelling)
            if let known = stemIndex[stem] { return known }
            let id = Int32(stemIndex.count)
            stemIndex[stem] = id
            return id
        }
        self.verses = verses
        self.verseBooks = verseBooks
        self.wordStarts = starts
        self.wordSpellings = wordSpellings
        self.wordLocations = locations
        self.wordLengths = lengths
        self.spellings = spellings
        self.spellingIndex = spellingIndex
        self.stemIndex = stemIndex
    }

    /// One word of a query: a whole word, the start of words (typed with a trailing `*`), or any form
    /// of a word (by its stem, when matching word forms).
    enum Term: Equatable, Sendable {
        case word(String), prefix(String), stem(String)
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
        // Which spellings each term matches, worked out once, so checking a word is a lookup.
        let masks = terms.map(mask)
        var hits = [Hit](), total = 0
        for verse in verses.indices where isIn(verse, scope) {
            guard let matched = matches(masks, inVerse: verse, match: match) else { continue }
            total += 1
            if hits.count < limit { hits.append(Hit(verse: verses[verse], matched: matched)) }
        }
        return Result(hits: hits, total: total)
    }

    /// For each spelling, whether `term` matches it.
    private func mask(_ term: Term) -> [Bool] {
        var mask = [Bool](repeating: false, count: spellings.count)
        switch term {
        case .word(let spelling):
            if let id = spellingIndex[spelling] { mask[Int(id)] = true }
        case .prefix(let start):
            for (id, spelling) in spellings.enumerated() where spelling.hasPrefix(start) { mask[id] = true }
        case .stem(let stem):
            if let wanted = stemIndex[stem] {
                for (id, stemID) in spellingStems.enumerated() where stemID == wanted { mask[id] = true }
            }
        }
        return mask
    }

    private func isIn(_ verse: Int, _ scope: Scope) -> Bool {
        switch scope {
        case .wholeBible: true
        case .oldTestament: bookPositions[Int(verseBooks[verse])].map { $0 < Canon.oldTestamentCount } ?? false
        case .newTestament: bookPositions[Int(verseBooks[verse])].map { $0 >= Canon.oldTestamentCount } ?? false
        case .book(let key): bookKeys[Int(verseBooks[verse])] == key
        }
    }

    /// The text ranges of the words that make a verse match, or nil when it doesn't.
    private func matches(_ masks: [[Bool]], inVerse verse: Int, match: Match) -> [NSRange]? {
        let words = Int(wordStarts[verse])..<Int(wordStarts[verse + 1])
        func range(_ word: Int) -> NSRange { NSRange(location: Int(wordLocations[word]), length: Int(wordLengths[word])) }
        func term(_ mask: [Bool], matches word: Int) -> Bool { mask[Int(wordSpellings[word])] }
        switch match {
        case .anyWord, .allWords:
            var found = [Bool](repeating: false, count: masks.count), ranges = [NSRange]()
            for word in words {
                var matched = false
                for (i, mask) in masks.enumerated() where term(mask, matches: word) { found[i] = true; matched = true }
                if matched { ranges.append(range(word)) }
            }
            let enough = match == .anyWord ? found.contains(true) : !found.contains(false)
            return enough ? ranges : nil
        case .phrase:
            guard words.count >= masks.count else { return nil }
            var ranges = [NSRange]()
            for start in words.lowerBound...(words.upperBound - masks.count)
            where masks.indices.allSatisfy({ term(masks[$0], matches: start + $0) }) {
                ranges += (start..<start + masks.count).map(range)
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
