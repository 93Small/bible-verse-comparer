import Foundation

struct Word: Sendable {
    let text: String
    /// What the comparison counts the word as: its spelling, lowercased, or when matching word forms or
    /// Strong's numbers, its stem or number.
    let key: String
    let range: NSRange
    /// Its spelling, lowercased: what word lists match, whatever the comparison counts.
    let form: String
    init(text: String, key: String, range: NSRange, form: String? = nil) {
        self.text = text
        self.key = key
        self.range = range
        self.form = form ?? key
    }
    /// The same word, counted as `key`.
    func keyed(_ key: String) -> Word { Word(text: text, key: key, range: range, form: form) }
}
struct ComparedVerse: Sendable {
    let verse: Verse
    let words: [Word]
    let prefix: Int
    let suffix: Int
}
/// What the comparison counts: single words, or the longest runs of words each verse shares with the
/// others. Only one applies at a time.
enum ComparisonUnit: Equatable, Hashable, Sendable {
    case words
    /// Shared runs shorter than `minimum` words are ignored.
    case longestPhrases(minimum: Int = 2)

    /// The range of the minimum-length slider.
    static let phraseLengths = 2...32
}

/// For one word in phrase mode: how often the phrase it belongs to occurs in the whole list, and the
/// other verses containing that phrase (in list order). Consecutive words with the same mark read as
/// one shared run.
struct PhraseMark: Equatable, Sendable {
    let count: Int
    let others: [Int]
    static let unshared = PhraseMark(count: 1, others: [])
    /// Only phrases shared two to four times are colored or list their other verses in the marking.
    static let mostListed = 4
    /// Phrase flash cards go up to phrases used eight times, so those keep their other verses too; a more
    /// common phrase keeps its count but not its (possibly thousands-long) list of verses.
    static let mostTracked = 8

    /// The mark for a phrase occurring in `occurrences` (a verse per occurrence), seen from `verse`.
    init(occurrences: [Int], from verse: Int) {
        count = occurrences.count
        others = count <= Self.mostTracked ? Comparison.others(occurrences, excluding: verse) : []
    }
    init(count: Int, others: [Int]) {
        self.count = count
        self.others = others
    }
}

struct Comparison: Sendable {
    /// Tells comparisons apart, so marking saved for one isn't reused for another.
    let id = UUID()
    let verses: [ComparedVerse]
    let counts: [String: Int]

    /// A short example for the key. Bound the lookup even for a whole-Bible comparison.
    func markingExample(count: Int, phrase: Bool) -> String? {
        for index in shown.prefix(20) {
            let words = verses[index].words
            if phrase {
                guard wholePhrases.indices.contains(index) else { return nil }
                for run in wholePhrases[index] where run.mark.count == count && run.words.count <= 4 {
                    let text = words[run.words].map(\.text).joined(separator: " ")
                    if text.count <= 14 { return text }
                }
            } else if let word = words.first(where: { counts[$0.key] == count && $0.text.count <= 10 }) {
                return word.text
            }
        }
        return nil
    }

    let references: [String: [Int]]
    /// The verses that go into the output: the first `shown.count`. The rest still count toward word
    /// frequencies and cross-references ("compare the whole list, output only the first N").
    let shown: Range<Int>
    let unit: ComparisonUnit
    /// What counts as the same word.
    let matching: WordMatching
    /// For each word of each verse when comparing phrases, the shared phrases it belongs to, most preferred
    /// first (empty when it shares none); empty when comparing words. Rendering picks the first whose
    /// count color is switched on, so turning one color off doesn't blank words that another phrase colors.
    let phraseCandidates: [[[PhraseMark]]]
    /// For each verse when comparing phrases, its shared phrases whole: every repeated run that is some
    /// word's preferred phrase, with all the words it covers, in reading order. Where phrases overlap,
    /// the marking gives the shared words to the longer one, but a phrase card needs the whole phrase.
    let wholePhrases: [[(words: Range<Int>, mark: PhraseMark)]]
    /// For each verse when comparing phrases, every shared phrase, overlapping or inside another: each run
    /// that no longer run in the same verses contains ("loved the world" in three verses, inside "loved the
    /// world, that he gave" in two), in reading order, longer first where two start together. For bookends
    /// and occurrence numbers on every phrase a word belongs to.
    let allPhrases: [[(words: Range<Int>, mark: PhraseMark)]]
    /// Each word's preferred mark, ignoring which colors are on: its first candidate, or unshared.
    var phraseMarks: [[PhraseMark]] { phraseCandidates.map { $0.map { $0.first ?? .unshared } } }
    private static let wordRegex = try! NSRegularExpression(pattern: #"[\p{L}\p{M}]+(?:[’'][\p{L}\p{M}]+)*|\p{N}+(?:[.,]\p{N}+)?"#)

    @inline(__always) private static func isASCIILetter(_ byte: UInt8) -> Bool {
        (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A)
    }

    @inline(__always) private static func isASCIIDigit(_ byte: UInt8) -> Bool {
        byte >= 0x30 && byte <= 0x39
    }

    @inline(__always) private static func asciiLowercased(_ slice: UnsafeBufferPointer<UInt8>) -> String {
        withUnsafeTemporaryAllocation(of: UInt8.self, capacity: slice.count) { buffer in
            for i in 0..<slice.count {
                let c = slice[i]
                buffer[i] = (c >= 0x41 && c <= 0x5A) ? (c | 0x20) : c
            }
            return String(decoding: buffer, as: UTF8.self)
        }
    }

    /// Scans pure-ASCII UTF-8 bytes using the exact same token rules as `wordRegex`. Returns false if
    /// any non-ASCII byte is present so the caller can fall back to `wordRegex`.
    @inline(__always) private static func scanASCII(_ text: String, _ body: (UnsafeBufferPointer<UInt8>, Int, Int, Bool) -> Void) -> Bool {
        var copy = text
        return copy.withUTF8 { bytes in
            let count = bytes.count
            for i in 0..<count where bytes[i] >= 0x80 { return false }
            var i = 0
            while i < count {
                let b = bytes[i]
                if isASCIILetter(b) {
                    let start = i
                    var hasUpper = b <= 0x5A
                    i += 1
                    while i < count {
                        let c = bytes[i]
                        if isASCIILetter(c) {
                            if c <= 0x5A { hasUpper = true }
                            i += 1
                        } else if c == 0x27 && i + 1 < count && isASCIILetter(bytes[i + 1]) {
                            if bytes[i + 1] <= 0x5A { hasUpper = true }
                            i += 2
                        } else {
                            break
                        }
                    }
                    body(bytes, start, i, hasUpper)
                } else if isASCIIDigit(b) {
                    let start = i
                    i += 1
                    while i < count && isASCIIDigit(bytes[i]) { i += 1 }
                    if i + 1 < count && (bytes[i] == 0x2E || bytes[i] == 0x2C) && isASCIIDigit(bytes[i + 1]) {
                        i += 2
                        while i < count && isASCIIDigit(bytes[i]) { i += 1 }
                    }
                    body(bytes, start, i, false)
                } else {
                    i += 1
                }
            }
            return true
        }
    }

    /// Streams each word's lowercased spelling (`form`) and UTF-16 range without allocating a `[Word]` array.
    static func forEachWord(in text: String, _ body: (String, NSRange) -> Void) {
        let handled = scanASCII(text) { bytes, start, end, hasUpper in
            let slice = UnsafeBufferPointer(rebasing: bytes[start..<end])
            let form = hasUpper ? asciiLowercased(slice) : String(decoding: slice, as: UTF8.self)
            body(form, NSRange(location: start, length: end - start))
        }
        if handled { return }
        let ns = text as NSString
        for match in wordRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let value = ns.substring(with: match.range)
            body(value.lowercased().replacingOccurrences(of: "’", with: "'"), match.range)
        }
    }

    /// The comparison keys of the words in `text`, by the same rules used for verses (so a word list's
    /// "God’s" or "LORD," matches the verse's words).
    static func keys(in text: String) -> [String] {
        var result = [String]()
        forEachWord(in: text) { form, _ in result.append(form) }
        return result
    }
    /// Each verse's words, keyed for `matching`.
    static func keyedWords(_ verses: [Verse], matching: WordMatching, strongs: StrongsIndex? = nil) -> [[Word]] {
        switch matching {
        case .exact:
            return verses.map { words(in: $0.text) }
        case .strongs:
            return verses.map { verse in
                let row = words(in: verse.text)
                guard let numbers = strongs?.numbers(for: verse, wordCount: row.count) else { return row }
                return zip(row, numbers).map { word, number in number.map(word.keyed) ?? word }
            }
        case .forms:
            // A verse list repeats its words a lot, so each spelling is stemmed once.
            var stems = [String: String]()
            stems.reserveCapacity(min(verses.count * 4, 16_000))
            return verses.map { verse in
                words(in: verse.text).map { word in
                    if let stem = stems[word.form] { return word.keyed(stem) }
                    let stem = WordForms.stem(word.form)
                    stems[word.form] = stem
                    return word.keyed(stem)
                }
            }
        }
    }

    /// The key the comparison counts a clicked word under: the key of that spelling in `verse` when
    /// known (with Strong's numbers the same spelling can stand for different words), else its first use.
    func key(of text: String, inVerse verse: Int? = nil) -> String? {
        guard let form = Comparison.keys(in: text).first else { return nil }
        if let verse, verses.indices.contains(verse), let word = verses[verse].words.first(where: { $0.form == form }) { return word.key }
        for row in verses { if let word = row.words.first(where: { $0.form == form }) { return word.key } }
        return nil
    }

    /// The words of a verse's text, each with its comparison key and where it is in the text.
    static func words(in text: String) -> [Word] {
        var result = [Word]()
        result.reserveCapacity(max(8, text.utf8.count / 5))
        let handled = scanASCII(text) { bytes, start, end, hasUpper in
            let slice = UnsafeBufferPointer(rebasing: bytes[start..<end])
            let value = String(decoding: slice, as: UTF8.self)
            let key = hasUpper ? asciiLowercased(slice) : value
            result.append(Word(text: value, key: key, range: NSRange(location: start, length: end - start)))
        }
        if handled { return result }
        let ns = text as NSString
        return wordRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            let value = ns.substring(with: $0.range)
            return Word(text: value, key: value.lowercased().replacingOccurrences(of: "’", with: "'"), range: $0.range)
        }
    }
    /// `strongs` gives the Strong's numbers for `.strongs` matching; without it (or for a verse it doesn't
    /// cover) words are matched by spelling.
    init(_ verses: [Verse], outputLimit: Int? = nil, unit: ComparisonUnit = .words, matching: WordMatching = .exact, strongs: StrongsIndex? = nil) {
        shown = 0..<min(max(outputLimit ?? verses.count, 0), verses.count)
        self.unit = unit
        self.matching = matching
        let words = Comparison.keyedWords(verses, matching: matching, strongs: strongs)
        // Assign each distinct key an integer ID once: counts, per-verse references, unique edges,
        // and repeated-phrase discovery all operate on compact Int32 IDs instead of re-hashing Strings.
        var keyToID = [String: Int32]()
        keyToID.reserveCapacity(min(verses.count * 8, 20_000))
        var idCounts = [Int](), idRefs = [[Int]]()
        var numbered = [[Int32]]()
        numbered.reserveCapacity(words.count)
        for (i, row) in words.enumerated() {
            var idRow = [Int32]()
            idRow.reserveCapacity(row.count)
            for word in row {
                let id: Int32
                if let known = keyToID[word.key] {
                    id = known
                    let idx = Int(id)
                    idCounts[idx] += 1
                    if idRefs[idx].last != i { idRefs[idx].append(i) }
                } else {
                    id = Int32(idCounts.count)
                    keyToID[word.key] = id
                    idCounts.append(1)
                    idRefs.append([i])
                }
                idRow.append(id)
            }
            numbered.append(idRow)
        }
        var counts = [String: Int](minimumCapacity: keyToID.count)
        var refs = [String: [Int]](minimumCapacity: keyToID.count)
        for (key, id) in keyToID {
            let idx = Int(id)
            counts[key] = idCounts[idx]
            refs[key] = idRefs[idx]
        }
        let prefixes = Self.uniqueEdgeLengths(numbered, reverse: false)
        let suffixes = Self.uniqueEdgeLengths(numbered, reverse: true)
        self.verses = verses.indices.map { ComparedVerse(verse: verses[$0], words: words[$0], prefix: prefixes[$0], suffix: suffixes[$0]) }
        self.counts = counts; self.references = refs
        switch unit {
        case .words:
            phraseCandidates = []
            wholePhrases = []
            allPhrases = []
        case .longestPhrases(let minimum):
            let keys = words.map { $0.map(\.key) }
            (phraseCandidates, wholePhrases, allPhrases) = Self.longestPhrases(keys, numbered: numbered, minimum: Self.clampedLength(minimum))
        }
    }

    /// For each verse, how many leading words (trailing, when `reverse`) it takes to tell it apart from
    /// every other verse: sorting lexicographically puts each verse's closest prefix neighbors right beside
    /// it, so the longest shared prefix with any other verse is the max LCP with its two sorted neighbors.
    private static func uniqueEdgeLengths(_ numbered: [[Int32]], reverse: Bool) -> [Int] {
        let n = numbered.count
        guard n > 0 else { return [] }
        if n == 1 { return [min(1, numbered[0].count)] }
        var order = Array(0..<n)
        if reverse {
            order.sort { a, b in
                let ra = numbered[a], rb = numbered[b]
                let ca = ra.count, cb = rb.count, limit = min(ca, cb)
                for k in 0..<limit {
                    let va = ra[ca - 1 - k], vb = rb[cb - 1 - k]
                    if va != vb { return va < vb }
                }
                return ca < cb
            }
        } else {
            order.sort { a, b in
                let ra = numbered[a], rb = numbered[b]
                let limit = min(ra.count, rb.count)
                for k in 0..<limit {
                    let va = ra[k], vb = rb[k]
                    if va != vb { return va < vb }
                }
                return ra.count < rb.count
            }
        }
        var lengths = [Int](repeating: 0, count: n)
        var previousLCP = 0
        for p in 0..<n {
            let current = order[p]
            let nextLCP: Int
            if p + 1 < n {
                let ra = numbered[current], rb = numbered[order[p + 1]]
                let ca = ra.count, cb = rb.count, limit = min(ca, cb)
                var k = 0
                if reverse {
                    while k < limit && ra[ca - 1 - k] == rb[cb - 1 - k] { k += 1 }
                } else {
                    while k < limit && ra[k] == rb[k] { k += 1 }
                }
                nextLCP = k
            } else {
                nextLCP = 0
            }
            lengths[current] = min(max(previousLCP, nextLCP) + 1, numbered[current].count)
            previousLCP = nextLCP
        }
        return lengths
    }

    /// The shared phrases of a verse in phrase mode, as displayed: runs of consecutive words with the same
    /// preferred mark, each with the range of word positions it covers. Empty when comparing words.
    func sharedRuns(in verse: Int) -> [(words: Range<Int>, mark: PhraseMark)] {
        guard !phraseCandidates.isEmpty else { return [] }
        let marks = phraseCandidates[verse].map { $0.first ?? .unshared }
        var result = [(words: Range<Int>, mark: PhraseMark)]()
        var start = 0
        for i in marks.indices where i + 1 == marks.count || marks[i + 1] != marks[i] {
            if marks[i].count > 1 { result.append((start..<i + 1, marks[i])) }
            start = i + 1
        }
        return result
    }

    /// A phrase length within `ComparisonUnit.phraseLengths`.
    static func clampedLength(_ length: Int) -> Int {
        min(max(length, ComparisonUnit.phraseLengths.lowerBound), ComparisonUnit.phraseLengths.upperBound)
    }

    /// The other verses in `occurrences` (verse indices, one per occurrence), each once, in list order.
    static func others(_ occurrences: [Int], excluding verse: Int) -> [Int] {
        var result = [Int]()
        result.reserveCapacity(occurrences.count)
        for item in occurrences where item != verse {
            if result.last != item && !result.contains(item) { result.append(item) }
        }
        return result
    }

    /// The shared phrases a word could be marked with, most preferred first, without repeats.
    private static func ranked(_ marks: [PhraseMark]) -> [PhraseMark] {
        var result = [PhraseMark]()
        for mark in marks where !result.contains(mark) { result.append(mark) }
        return result
    }

    /// Runs of two or more words that occur more than once in the list. A word's candidates are the
    /// repeated runs covering it, longest first; each run's mark counts every occurrence of that exact run.
    /// Positions of every pair of adjacent words, by "first second" key. Every repeated run of 2+ words
    /// begins with a repeated pair, so pairs seed the search for runs.
    struct PairKey: Hashable { let first: String, second: String }
    struct PairPosition: Equatable { let verse: Int, start: Int }
    static func pairPositions(_ keys: [[String]]) -> [PairKey: [PairPosition]] {
        var pairs = [PairKey: [PairPosition]]()
        for (verse, row) in keys.enumerated() where row.count >= 2 {
            for start in 0..<(row.count - 1) {
                pairs[PairKey(first: row[start], second: row[start + 1]), default: []]
                    .append(PairPosition(verse: verse, start: start))
            }
        }
        return pairs
    }

    /// A run of 2+ words that also occurs elsewhere: where it starts in its verse, how long it is, and
    /// the verse of every occurrence (in list order, a verse repeated per occurrence).
    struct RepeatedRun { let start: Int, length: Int, verses: [Int] }

    /// Core repeated-run finder over integer-encoded verses and pre-grouped repeated pair seeds.
    /// Recursively splits groups only where occurrences diverge, avoiding trie nodes for unique tails.
    private static func repeatedRunsFromGroups(_ numbered: [[Int32]], groups: [[PairPosition]]) -> [[RepeatedRun]] {
        var runs = [[RepeatedRun]](repeating: [], count: numbered.count)
        func collect(_ group: [PairPosition], depth: Int) {
            if group.count == 2 {
                let a = group[0], b = group[1]
                let rowA = numbered[a.verse], rowB = numbered[b.verse]
                let maxLen = min(rowA.count - a.start, rowB.count - b.start)
                var len = depth
                while len < maxLen && rowA[a.start + len] == rowB[b.start + len] { len += 1 }
                let groupVerses = [a.verse, b.verse]
                runs[a.verse].append(RepeatedRun(start: a.start, length: len, verses: groupVerses))
                runs[b.verse].append(RepeatedRun(start: b.start, length: len, verses: groupVerses))
                return
            }
            // Advance as long as every occurrence in the group shares the same next word.
            var len = depth
            let first = group[0]
            let firstRow = numbered[first.verse]
            advance: while first.start + len < firstRow.count {
                let expected = firstRow[first.start + len]
                for i in 1..<group.count {
                    let seed = group[i]
                    let row = numbered[seed.verse]
                    if seed.start + len >= row.count || row[seed.start + len] != expected {
                        break advance
                    }
                }
                len += 1
            }
            // At least one occurrence ends or diverges here, so every occurrence records a run of `len`.
            let groupVerses = group.map(\.verse)
            for seed in group {
                runs[seed.verse].append(RepeatedRun(start: seed.start, length: len, verses: groupVerses))
            }
            // Partition by the next word, allocating subgroup arrays only for words seen 2+ times.
            var firstOrBucket = [Int32: Int]()
            firstOrBucket.reserveCapacity(min(group.count, 64))
            var subgroups = [[PairPosition]]()
            for i in 0..<group.count {
                let seed = group[i]
                let row = numbered[seed.verse]
                let pos = seed.start + len
                guard pos < row.count else { continue }
                let word = row[pos]
                if let existing = firstOrBucket[word] {
                    if existing >= 0 {
                        let bucketIndex = subgroups.count
                        subgroups.append([group[existing], seed])
                        firstOrBucket[word] = -(bucketIndex + 1)
                    } else {
                        subgroups[-existing - 1].append(seed)
                    }
                } else {
                    firstOrBucket[word] = i
                }
            }
            for subgroup in subgroups {
                collect(subgroup, depth: len + 1)
            }
        }
        for seeds in groups where seeds.count > 1 {
            collect(seeds, depth: 2)
        }
        return runs
    }

    /// Finds repeated runs directly from integer-encoded verses, packing adjacent pairs into UInt64 keys
    /// so pair grouping allocates arrays only for pairs that actually occur more than once.
    private static func repeatedRunsNumbered(_ numbered: [[Int32]]) -> [[RepeatedRun]] {
        var firstOrBucket = [UInt64: Int]()
        firstOrBucket.reserveCapacity(min(numbered.count * 16, 100_000))
        var firstPositions = [PairPosition]()
        var groups = [[PairPosition]]()
        for (verse, row) in numbered.enumerated() where row.count >= 2 {
            for start in 0..<(row.count - 1) {
                let key = (UInt64(UInt32(bitPattern: row[start])) << 32) | UInt64(UInt32(bitPattern: row[start + 1]))
                let pos = PairPosition(verse: verse, start: start)
                if let existing = firstOrBucket[key] {
                    if existing >= 0 {
                        let bucketIndex = groups.count
                        groups.append([firstPositions[existing], pos])
                        firstOrBucket[key] = -(bucketIndex + 1)
                    } else {
                        groups[-existing - 1].append(pos)
                    }
                } else {
                    firstOrBucket[key] = firstPositions.count
                    firstPositions.append(pos)
                }
            }
        }
        return repeatedRunsFromGroups(numbered, groups: groups)
    }

    /// For each verse, the runs of 2+ words that also occur elsewhere in `keys`: one per length at each
    /// start, since a run can match one verse for longer than another.
    static func repeatedRuns(_ keys: [[String]], pairs: [PairKey: [PairPosition]]) -> [[RepeatedRun]] {
        var ids = [String: Int32]()
        ids.reserveCapacity(min(keys.count * 8, 20_000))
        let numbered: [[Int32]] = keys.map { row in
            row.map { key in
                if let id = ids[key] { return id }
                let id = Int32(ids.count)
                ids[key] = id
                return id
            }
        }
        return repeatedRunsFromGroups(numbered, groups: Array(pairs.values))
    }

    static func longestPhraseCandidates(_ keys: [[String]], minimum: Int = 2) -> [[[PhraseMark]]] {
        longestPhrases(keys, minimum: minimum).candidates
    }

    /// Each word's phrase candidates (see `phraseCandidates`), and each verse's whole phrases (see `wholePhrases`).
    /// The repeated runs of the last list compared, kept because finding them is most of a phrase
    /// comparison's time and doesn't depend on the shortest-phrase length: moving that slider only filters them.
    private static let lastRuns = Locked<(keys: [[String]], runs: [[RepeatedRun]])?>(nil)

    /// Lets go of the last list's repeated runs (when memory is short); the next comparison finds them again.
    static func forgetSavedRuns() { lastRuns.withLock { $0 = nil } }

    /// The repeated runs of `keys`, reusing the last list's when it's the same. With `remember` false
    /// (a part of a list), the last list's are kept rather than replaced.
    static func repeatedRuns(_ keys: [[String]], remember: Bool = true) -> [[RepeatedRun]] {
        if let saved = lastRuns.withLock({ $0?.keys == keys ? $0?.runs : nil }) { return saved }
        var ids = [String: Int32]()
        ids.reserveCapacity(min(keys.count * 8, 20_000))
        let numbered: [[Int32]] = keys.map { row in
            row.map { key in
                if let id = ids[key] { return id }
                let id = Int32(ids.count)
                ids[key] = id
                return id
            }
        }
        let runs = repeatedRunsNumbered(numbered)
        if remember { lastRuns.withLock { $0 = (keys, runs) } }
        return runs
    }

    private static func repeatedRuns(_ keys: [[String]], numbered: [[Int32]], remember: Bool = true) -> [[RepeatedRun]] {
        if let saved = lastRuns.withLock({ $0?.keys == keys ? $0?.runs : nil }) { return saved }
        let runs = repeatedRunsNumbered(numbered)
        if remember { lastRuns.withLock { $0 = (keys, runs) } }
        return runs
    }

    static func longestPhrases(_ keys: [[String]], minimum: Int = 2) -> (candidates: [[[PhraseMark]]], whole: [[(words: Range<Int>, mark: PhraseMark)]], all: [[(words: Range<Int>, mark: PhraseMark)]]) {
        buildLongestPhrases(keys, all: repeatedRuns(keys), minimum: minimum)
    }

    private static func longestPhrases(_ keys: [[String]], numbered: [[Int32]], minimum: Int = 2) -> (candidates: [[[PhraseMark]]], whole: [[(words: Range<Int>, mark: PhraseMark)]], all: [[(words: Range<Int>, mark: PhraseMark)]]) {
        buildLongestPhrases(keys, all: repeatedRuns(keys, numbered: numbered), minimum: minimum)
    }

    private static func buildLongestPhrases(_ keys: [[String]], all: [[RepeatedRun]], minimum: Int) -> (candidates: [[[PhraseMark]]], whole: [[(words: Range<Int>, mark: PhraseMark)]], all: [[(words: Range<Int>, mark: PhraseMark)]]) {
        var allCandidates = [[[PhraseMark]]](), allWhole = [[(words: Range<Int>, mark: PhraseMark)]]()
        var allMaximal = [[(words: Range<Int>, mark: PhraseMark)]]()
        allCandidates.reserveCapacity(keys.count)
        allWhole.reserveCapacity(keys.count)
        allMaximal.reserveCapacity(keys.count)
        for (verse, row) in keys.enumerated() {
            let verseRuns = minimum <= 2 ? all[verse] : all[verse].filter { $0.length >= minimum }
            guard !verseRuns.isEmpty else {
                allCandidates.append([[PhraseMark]](repeating: [], count: row.count))
                allWhole.append([])
                allMaximal.append([])
                continue
            }
            // Each run's mark is worked out once, then handed to every word it covers, longest runs first.
            var candidates = [[PhraseMark]](repeating: [], count: row.count)
            // Whether a run was some word's preferred (first) phrase, so those runs can be listed whole.
            var isPreferred = [Bool](repeating: false, count: verseRuns.count)
            let sorted = verseRuns.sorted(by: { $0.length != $1.length ? $0.length > $1.length : $0.start < $1.start })
            let marks = sorted.map { PhraseMark(occurrences: $0.verses, from: verse) }
            for (number, run) in sorted.enumerated() {
                let mark = marks[number]
                for position in run.start..<run.start + run.length where !candidates[position].contains(mark) {
                    if candidates[position].isEmpty { isPreferred[number] = true }
                    candidates[position].append(mark)
                }
            }
            let startOrder = sorted.indices.sorted { a, b in
                sorted[a].start != sorted[b].start ? sorted[a].start < sorted[b].start : sorted[a].length > sorted[b].length
            }
            var whole = [(words: Range<Int>, mark: PhraseMark)]()
            var maximal = [(words: Range<Int>, mark: PhraseMark)]()
            var furthest = [Int: Int]()
            for number in startOrder {
                let run = sorted[number], end = run.start + run.length
                if isPreferred[number] {
                    whole.append((words: run.start..<end, mark: marks[number]))
                }
                // The runs found include every shorter piece of each phrase; a phrase is a run no longer run in
                // the same verses contains. In start order (longest first at each start), a run is contained in
                // one of the same verses exactly when an earlier one reached as far: one pass, not every pair.
                // An earlier run reaching as far contains this one, so each of its occurrences holds one of this
                // run's (in the same verse): the two are in the same verses exactly when they occur equally
                // often. Comparing counts, not verse lists thousands long ("of the"), keeps this quick.
                if let reach = furthest[run.verses.count], reach >= end { continue }
                furthest[run.verses.count] = end
                maximal.append((words: run.start..<end, mark: marks[number]))
            }
            allCandidates.append(candidates)
            allWhole.append(whole)
            allMaximal.append(maximal)
        }
        return (allCandidates, allWhole, allMaximal)
    }
}
