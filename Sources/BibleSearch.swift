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
    /// plus a compact inverted posting list (distinct verse indices per spelling) for sub-millisecond search.
    private let verses: [Verse]
    /// Each book's contiguous verse range in `verses` (matching `bookKeys`), and testament boundaries.
    private let bookRanges: [String: Range<Int>]
    private let oldTestamentRange: Range<Int>
    private let newTestamentRange: Range<Int>
    /// Verse `i`'s words are `wordStarts[i]..<wordStarts[i + 1]` in the arrays below.
    private let wordStarts: [Int32]
    /// Each word's spelling (an index into `spellings`) and its range in its verse's text.
    private let wordSpellings: [Int32]
    private let wordLocations: [UInt16]
    private let wordLengths: [UInt16]
    /// Inverted index: spelling `s` appears in ascending verses `postingVerses[postingStarts[s]..<postingStarts[s + 1]]`.
    private let postingStarts: [Int32]
    private let postingVerses: [Int32]
    /// The distinct spellings (lowercased, as comparison keys), each stem's spellings, and lookups.
    private let spellings: [String]
    private let stemSpellingStarts: [Int32]
    private let stemSpellings: [Int32]
    private let spellingIndex: [String: Int32]
    private let stemIndex: [String: Int32]
    /// The loaded books in Bible order (then any others alphabetically), for choosing one to search.
    let books: [(key: String, name: String)]

    /// About how many bytes the index keeps, not counting the Bible's own verses (for the tests'
    /// check that it stays small): its arrays, plus each string and table entry at a typical cost.
    var storedBytes: Int {
        func size<T>(_ array: [T]) -> Int { array.count * MemoryLayout<T>.stride }
        let strings = spellings.reduce(0) { $0 + 16 + $1.utf8.count } + stemIndex.keys.reduce(0) { $0 + 16 + $1.utf8.count }
        return size(verses) + size(wordStarts) + size(wordSpellings) + size(wordLocations)
            + size(wordLengths) + size(postingStarts) + size(postingVerses)
            + size(stemSpellingStarts) + size(stemSpellings)
            + strings + (spellingIndex.count + stemIndex.count) * 40
    }

    init(_ bible: Bible) {
        let keys = bible.books.keys.sorted {
            (Canon.position(ofBook: $0) ?? Int.max, $0) < (Canon.position(ofBook: $1) ?? Int.max, $1)
        }
        books = keys.compactMap { key in bible.books[key]?.first.map { (key, $0.book) } }

        /// One book's words, split on a core of its own: its own spellings, and its words as indices into them.
        struct Chunk {
            var spellings = [String](), index = [String: Int32]()
            var words = [Int32](), locations = [UInt16](), lengths = [UInt16](), counts = [Int32]()
        }
        let bookVerses = keys.map { bible.books[$0] ?? [] }
        let chunks = Locked([Chunk?](repeating: nil, count: bookVerses.count))
        DispatchQueue.concurrentPerform(iterations: bookVerses.count) { book in
            autoreleasepool {
                let list = bookVerses[book]
                var chunk = Chunk()
                chunk.counts.reserveCapacity(list.count)
                let estWords = list.count * 25
                chunk.words.reserveCapacity(estWords)
                chunk.locations.reserveCapacity(estWords)
                chunk.lengths.reserveCapacity(estWords)
                chunk.index.reserveCapacity(min(estWords / 8, 4_000))
                for verse in list {
                    var wordCount: Int32 = 0
                    Comparison.forEachWord(in: verse.text) { form, range in
                        let id: Int32
                        if let known = chunk.index[form] {
                            id = known
                        } else {
                            id = Int32(chunk.spellings.count)
                            chunk.spellings.append(form)
                            chunk.index[form] = id
                        }
                        chunk.words.append(id)
                        // Verses are far shorter than 65,536 UTF-16 units.
                        chunk.locations.append(UInt16(clamping: range.location))
                        chunk.lengths.append(UInt16(clamping: range.length))
                        wordCount += 1
                    }
                    chunk.counts.append(wordCount)
                }
                chunks.withLock { $0[book] = chunk }
            }
        }

        // Pre-compute total counts so every merged array allocates once.
        let completedChunks = chunks.withLock { $0 }
        var totalVerses = 0, totalWords = 0
        for (book, chunk) in completedChunks.enumerated() {
            totalVerses += bookVerses[book].count
            totalWords += chunk?.words.count ?? 0
        }

        // Join the books' spellings into one list, renumbering each book's words.
        var spellings = [String](), spellingIndex = [String: Int32]()
        spellings.reserveCapacity(16_000)
        spellingIndex.reserveCapacity(16_000)
        var verses = [Verse]()
        verses.reserveCapacity(totalVerses)
        var starts = [Int32]()
        starts.reserveCapacity(totalVerses + 1)
        starts.append(0)
        var wordSpellings = [Int32](), locations = [UInt16](), lengths = [UInt16]()
        wordSpellings.reserveCapacity(totalWords)
        locations.reserveCapacity(totalWords)
        lengths.reserveCapacity(totalWords)

        var bookRanges = [String: Range<Int>](minimumCapacity: keys.count)
        var otStart = Int.max, otEnd = 0, ntStart = Int.max, ntEnd = 0
        for (book, chunk) in completedChunks.enumerated() {
            guard let chunk else { continue }
            let verseStart = verses.count
            let verseEnd = verseStart + bookVerses[book].count
            bookRanges[keys[book]] = verseStart..<verseEnd
            if let position = Canon.position(ofBook: keys[book]) {
                if position < Canon.oldTestamentCount {
                    if otStart == Int.max { otStart = verseStart }
                    otEnd = verseEnd
                } else {
                    if ntStart == Int.max { ntStart = verseStart }
                    ntEnd = verseEnd
                }
            }
            var global = [Int32]()
            global.reserveCapacity(chunk.spellings.count)
            for spelling in chunk.spellings {
                if let known = spellingIndex[spelling] {
                    global.append(known)
                } else {
                    let id = Int32(spellings.count)
                    spellings.append(spelling)
                    spellingIndex[spelling] = id
                    global.append(id)
                }
            }
            for localID in chunk.words { wordSpellings.append(global[Int(localID)]) }
            locations.append(contentsOf: chunk.locations)
            lengths.append(contentsOf: chunk.lengths)
            verses.append(contentsOf: bookVerses[book])
            var running = starts[starts.count - 1]
            for count in chunk.counts {
                running += count
                starts.append(running)
            }
        }

        // Build compact inverted posting list (distinct ascending verse indices per spelling) in two flat passes.
        let spellingCount = spellings.count
        var lastVerse = [Int32](repeating: -1, count: spellingCount)
        var docCounts = [Int32](repeating: 0, count: spellingCount)
        for v in 0..<verses.count {
            let v32 = Int32(v)
            let begin = Int(starts[v]), end = Int(starts[v + 1])
            for w in begin..<end {
                let s = Int(wordSpellings[w])
                if lastVerse[s] != v32 {
                    lastVerse[s] = v32
                    docCounts[s] += 1
                }
            }
        }
        var postingStarts = [Int32](repeating: 0, count: spellingCount + 1)
        var totalPostings: Int32 = 0
        for s in 0..<spellingCount {
            postingStarts[s] = totalPostings
            totalPostings += docCounts[s]
        }
        postingStarts[spellingCount] = totalPostings
        var postingVerses = [Int32](repeating: 0, count: Int(totalPostings))
        var writePos = postingStarts
        for s in 0..<spellingCount { lastVerse[s] = -1 }
        for v in 0..<verses.count {
            let v32 = Int32(v)
            let begin = Int(starts[v]), end = Int(starts[v + 1])
            for w in begin..<end {
                let s = Int(wordSpellings[w])
                if lastVerse[s] != v32 {
                    lastVerse[s] = v32
                    let pos = Int(writePos[s])
                    postingVerses[pos] = v32
                    writePos[s] = Int32(pos + 1)
                }
            }
        }

        // Each spelling is stemmed once, and grouped by stem for O(forms) lookup when matching word forms.
        var stemIndex = [String: Int32]()
        stemIndex.reserveCapacity(spellingCount)
        var spellingStems = [Int32]()
        spellingStems.reserveCapacity(spellingCount)
        var stemCounts = [Int32]()
        stemCounts.reserveCapacity(spellingCount)
        for spelling in spellings {
            let stem = WordForms.stem(spelling)
            if let known = stemIndex[stem] {
                spellingStems.append(known)
                stemCounts[Int(known)] += 1
            } else {
                let id = Int32(stemCounts.count)
                stemIndex[stem] = id
                spellingStems.append(id)
                stemCounts.append(1)
            }
        }
        var stemSpellingStarts = [Int32](repeating: 0, count: stemCounts.count + 1)
        var runningStem: Int32 = 0
        for i in 0..<stemCounts.count {
            stemSpellingStarts[i] = runningStem
            runningStem += stemCounts[i]
        }
        stemSpellingStarts[stemCounts.count] = runningStem
        var stemSpellings = [Int32](repeating: 0, count: spellingCount)
        var stemWrite = stemSpellingStarts
        for s in 0..<spellingCount {
            let st = Int(spellingStems[s])
            let pos = Int(stemWrite[st])
            stemSpellings[pos] = Int32(s)
            stemWrite[st] = Int32(pos + 1)
        }

        self.verses = verses
        self.bookRanges = bookRanges
        self.oldTestamentRange = otStart <= otEnd ? otStart..<otEnd : 0..<0
        self.newTestamentRange = ntStart <= ntEnd ? ntStart..<ntEnd : 0..<0
        self.wordStarts = starts
        self.wordSpellings = wordSpellings
        self.wordLocations = locations
        self.wordLengths = lengths
        self.postingStarts = postingStarts
        self.postingVerses = postingVerses
        self.spellings = spellings
        self.stemSpellingStarts = stemSpellingStarts
        self.stemSpellings = stemSpellings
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
        let range = scopeRange(scope)
        guard !range.isEmpty else { return .empty }
        let termSpellings = terms.map(matchingSpellings)

        // A single term needs no adjacency check. The posting list already gives the exact total.
        switch terms.count == 1 ? Match.anyWord : match {
        case .anyWord:
            // Union all terms' matched spellings into one deduplicated candidate verse list.
            var allSpellings = [Int32]()
            for ids in termSpellings { allSpellings.append(contentsOf: ids) }
            guard !allSpellings.isEmpty else { return .empty }
            let candidates = unionPostings(for: allSpellings, in: range)
            guard !candidates.isEmpty else { return .empty }
            let matcher = SpellingMatcher(spellings: allSpellings, spellingCount: spellings.count)
            let hitCount = min(limit, candidates.count)
            var hits = [Hit]()
            hits.reserveCapacity(hitCount)
            for i in 0..<hitCount {
                let verse = Int(candidates[i])
                hits.append(Hit(verse: verses[verse], matched: matchedRanges(inVerse: verse, matcher: matcher)))
            }
            return Result(hits: hits, total: candidates.count)

        case .allWords:
            if termSpellings.contains(where: \.isEmpty) { return .empty }
            let candidates = intersectTerms(termSpellings, in: range)
            guard !candidates.isEmpty else { return .empty }
            var allSpellings = [Int32]()
            for ids in termSpellings { allSpellings.append(contentsOf: ids) }
            let matcher = SpellingMatcher(spellings: allSpellings, spellingCount: spellings.count)
            let hitCount = min(limit, candidates.count)
            var hits = [Hit]()
            hits.reserveCapacity(hitCount)
            for i in 0..<hitCount {
                let verse = Int(candidates[i])
                hits.append(Hit(verse: verses[verse], matched: matchedRanges(inVerse: verse, matcher: matcher)))
            }
            return Result(hits: hits, total: candidates.count)

        case .phrase:
            if termSpellings.contains(where: \.isEmpty) { return .empty }
            let candidates = intersectTerms(termSpellings, in: range)
            guard !candidates.isEmpty else { return .empty }
            let termMatchers = termSpellings.map { SpellingMatcher(spellings: $0, spellingCount: spellings.count) }
            var hits = [Hit]()
            hits.reserveCapacity(min(limit, candidates.count))
            var total = 0
            for v32 in candidates {
                let verse = Int(v32)
                guard let matched = phraseMatches(termMatchers, inVerse: verse, collectRanges: hits.count < limit) else { continue }
                total += 1
                if hits.count < limit { hits.append(Hit(verse: verses[verse], matched: matched)) }
            }
            return Result(hits: hits, total: total)
        }
    }

    /// Fast membership check for a spelling ID: inline comparison for 1–4 spellings, flat `[Bool]` table otherwise.
    private struct SpellingMatcher {
        private let count: Int
        private let s0: Int32, s1: Int32, s2: Int32, s3: Int32
        private let mask: [Bool]?

        init(spellings: [Int32], spellingCount: Int) {
            if spellings.count <= 4 {
                count = spellings.count
                s0 = spellings.count > 0 ? spellings[0] : -1
                s1 = spellings.count > 1 ? spellings[1] : -1
                s2 = spellings.count > 2 ? spellings[2] : -1
                s3 = spellings.count > 3 ? spellings[3] : -1
                mask = nil
            } else {
                count = spellings.count
                s0 = -1; s1 = -1; s2 = -1; s3 = -1
                var table = [Bool](repeating: false, count: spellingCount)
                for id in spellings { table[Int(id)] = true }
                mask = table
            }
        }

        @inline(__always) func matches(_ id: Int32) -> Bool {
            if let mask { return mask[Int(id)] }
            if count == 1 { return id == s0 }
            return id == s0 || id == s1 || id == s2 || id == s3
        }
    }

    private func scopeRange(_ scope: Scope) -> Range<Int> {
        switch scope {
        case .wholeBible: 0..<verses.count
        case .oldTestament: oldTestamentRange
        case .newTestament: newTestamentRange
        case .book(let key): bookRanges[key] ?? 0..<0
        }
    }

    private func matchingSpellings(_ term: Term) -> [Int32] {
        switch term {
        case .word(let spelling):
            return spellingIndex[spelling].map { [$0] } ?? []
        case .prefix(let start):
            var result = [Int32]()
            for (id, spelling) in spellings.enumerated() where spelling.hasPrefix(start) {
                result.append(Int32(id))
            }
            return result
        case .stem(let stem):
            guard let wanted = stemIndex[stem] else { return [] }
            let begin = Int(stemSpellingStarts[Int(wanted)]), end = Int(stemSpellingStarts[Int(wanted) + 1])
            return Array(stemSpellings[begin..<end])
        }
    }

    /// The sorted slice of `postingVerses` for `spelling` that falls within `range`.
    private func postingSlice(for spelling: Int32, in range: Range<Int>) -> ArraySlice<Int32> {
        let start = Int(postingStarts[Int(spelling)]), end = Int(postingStarts[Int(spelling) + 1])
        guard start < end else { return postingVerses[0..<0] }
        let lo = Int32(range.lowerBound), hi = Int32(range.upperBound)
        if postingVerses[end - 1] < lo || postingVerses[start] >= hi { return postingVerses[0..<0] }
        var low = start, high = end
        if postingVerses[start] < lo {
            while low < high {
                let mid = (low + high) >> 1
                if postingVerses[mid] < lo { low = mid + 1 } else { high = mid }
            }
        }
        let sliceStart = low
        var highEnd = end
        if postingVerses[end - 1] >= hi {
            low = sliceStart
            while low < highEnd {
                let mid = (low + highEnd) >> 1
                if postingVerses[mid] < hi { low = mid + 1 } else { highEnd = mid }
            }
        }
        return postingVerses[sliceStart..<highEnd]
    }

    /// Sorted, deduplicated verse indices in `range` containing any of `spellingIDs`.
    private func unionPostings(for spellingIDs: [Int32], in range: Range<Int>) -> [Int32] {
        if spellingIDs.count == 1 {
            return Array(postingSlice(for: spellingIDs[0], in: range))
        }
        var total = 0
        for id in spellingIDs { total += postingSlice(for: id, in: range).count }
        guard total > 0 else { return [] }
        if total <= 256 {
            var collected = [Int32]()
            collected.reserveCapacity(total)
            for id in spellingIDs { collected.append(contentsOf: postingSlice(for: id, in: range)) }
            collected.sort()
            var write = 1
            for read in 1..<collected.count where collected[read] != collected[write - 1] {
                collected[write] = collected[read]
                write += 1
            }
            collected.removeLast(collected.count - write)
            return collected
        }
        let base = range.lowerBound
        let wordCount = (range.count + 63) >> 6
        var bits = [UInt64](repeating: 0, count: wordCount)
        for id in spellingIDs {
            for v in postingSlice(for: id, in: range) {
                let offset = Int(v) - base
                bits[offset >> 6] |= 1 &<< (offset & 63)
            }
        }
        var result = [Int32]()
        result.reserveCapacity(min(total, range.count))
        for w in 0..<wordCount {
            var word = bits[w]
            while word != 0 {
                let bit = word.trailingZeroBitCount
                result.append(Int32(base + (w << 6) + bit))
                word &= word - 1
            }
        }
        return result
    }

    /// Sorted verse indices in `range` that match every term's spelling set, starting from the rarest term.
    private func intersectTerms(_ termSpellings: [[Int32]], in range: Range<Int>) -> [Int32] {
        if termSpellings.count == 1 {
            return unionPostings(for: termSpellings[0], in: range)
        }
        // Order terms by estimated posting count so the smallest set seeds the intersection.
        let ordered = termSpellings.indices.sorted { a, b in
            let ca = termSpellings[a].reduce(0) { $0 + Int(postingStarts[Int($1) + 1] - postingStarts[Int($1)]) }
            let cb = termSpellings[b].reduce(0) { $0 + Int(postingStarts[Int($1) + 1] - postingStarts[Int($1)]) }
            return ca < cb
        }
        var candidates = unionPostings(for: termSpellings[ordered[0]], in: range)
        for index in ordered.dropFirst() {
            if candidates.isEmpty { return [] }
            let ids = termSpellings[index]
            if ids.count == 1 {
                let slice = postingSlice(for: ids[0], in: range)
                if slice.isEmpty { return [] }
                candidates = intersectSorted(candidates, slice)
            } else {
                let other = unionPostings(for: ids, in: range)
                if other.isEmpty { return [] }
                candidates = intersectSorted(candidates, other[...])
            }
        }
        return candidates
    }

    /// Intersects two sorted ascending arrays of verse indices, using binary search when one side is much smaller.
    private func intersectSorted(_ a: [Int32], _ b: ArraySlice<Int32>) -> [Int32] {
        var result = [Int32]()
        result.reserveCapacity(min(a.count, b.count))
        if a.count * 8 < b.count {
            var low = b.startIndex
            let end = b.endIndex
            for target in a {
                var lo = low, hi = end
                while lo < hi {
                    let mid = (lo + hi) >> 1
                    if b[mid] < target { lo = mid + 1 } else { hi = mid }
                }
                if lo < end && b[lo] == target {
                    result.append(target)
                    low = lo + 1
                } else {
                    low = lo
                }
            }
            return result
        }
        var i = 0, j = b.startIndex
        let aCount = a.count, bEnd = b.endIndex
        while i < aCount && j < bEnd {
            let va = a[i], vb = b[j]
            if va == vb {
                result.append(va)
                i += 1; j += 1
            } else if va < vb {
                i += 1
            } else {
                j += 1
            }
        }
        return result
    }

    private func matchedRanges(inVerse verse: Int, matcher: SpellingMatcher) -> [NSRange] {
        let begin = Int(wordStarts[verse]), end = Int(wordStarts[verse + 1])
        var ranges = [NSRange]()
        for word in begin..<end where matcher.matches(wordSpellings[word]) {
            ranges.append(NSRange(location: Int(wordLocations[word]), length: Int(wordLengths[word])))
        }
        return ranges
    }

    private func phraseMatches(_ matchers: [SpellingMatcher], inVerse verse: Int, collectRanges: Bool) -> [NSRange]? {
        let begin = Int(wordStarts[verse]), end = Int(wordStarts[verse + 1])
        let count = matchers.count
        guard end - begin >= count else { return nil }
        var ranges = [NSRange]()
        let first = matchers[0]
        let lastStart = end - count
        var start = begin
        while start <= lastStart {
            if first.matches(wordSpellings[start]) {
                var ok = true
                for offset in 1..<count {
                    if !matchers[offset].matches(wordSpellings[start + offset]) {
                        ok = false
                        break
                    }
                }
                if ok {
                    // Beyond the display limit, the first match is enough to count this verse.
                    if !collectRanges { return [] }
                    for offset in 0..<count {
                        let w = start + offset
                        ranges.append(NSRange(location: Int(wordLocations[w]), length: Int(wordLengths[w])))
                    }
                }
            }
            start += 1
        }
        return ranges.isEmpty ? nil : ranges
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
