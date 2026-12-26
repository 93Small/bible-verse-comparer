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

    /// The comparison keys of the words in `text`, by the same rules used for verses (so a word list's
    /// "God’s" or "LORD," matches the verse's words).
    static func keys(in text: String) -> [String] {
        let ns = text as NSString
        return wordRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range).lowercased().replacingOccurrences(of: "’", with: "'")
        }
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
        var counts = [String: Int](), refs = [String: [Int]]()
        for (i, row) in words.enumerated() {
            var uniqueKeys = Set<String>()
            uniqueKeys.reserveCapacity(row.count)
            for word in row {
                counts[word.key, default: 0] += 1
                uniqueKeys.insert(word.key)
            }
            for key in uniqueKeys { refs[key, default: []].append(i) }
        }
        let keys = words.map { $0.map(\.key) }
        /// A trie of word sequences; `count` is how many verses pass through each node.
        final class Node {
            var count = 0
            var children = [String: Node]()
        }
        /// For each verse, how many leading words (trailing, when `reverse`) it takes to tell it apart from
        /// every other verse: the depth at which its path through the trie is used by that verse alone.
        func edges(reverse: Bool) -> [Int] {
            let root = Node()
            // Insert every verse, counting how many verses share each prefix.
            for row in keys {
                var node = root
                if reverse {
                    for key in row.reversed() {
                        let child = node.children[key] ?? Node()
                        node.children[key] = child
                        child.count += 1
                        node = child
                    }
                } else {
                    for key in row {
                        let child = node.children[key] ?? Node()
                        node.children[key] = child
                        child.count += 1
                        node = child
                    }
                }
            }
            // Walk each verse until its prefix is unique; a verse that never becomes unique needs all its words.
            return keys.map { row in
                var node = root
                if reverse {
                    for (i, key) in row.reversed().enumerated() {
                        guard let child = node.children[key] else { break }
                        if child.count == 1 { return i + 1 }
                        node = child
                    }
                } else {
                    for (i, key) in row.enumerated() {
                        guard let child = node.children[key] else { break }
                        if child.count == 1 { return i + 1 }
                        node = child
                    }
                }
                return row.count
            }
        }
        let prefixes = edges(reverse: false), suffixes = edges(reverse: true)
        self.verses = verses.indices.map { ComparedVerse(verse: verses[$0], words: words[$0], prefix: prefixes[$0], suffix: suffixes[$0]) }
        self.counts = counts; self.references = refs
        switch unit {
        case .words:
            phraseCandidates = []
            wholePhrases = []
            allPhrases = []
        case .longestPhrases(let minimum):
            (phraseCandidates, wholePhrases, allPhrases) = Self.longestPhrases(keys, minimum: Self.clampedLength(minimum))
        }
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
        var seen = Set<Int>()
        return occurrences.filter { $0 != verse && seen.insert($0).inserted }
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

    /// For each verse, the runs of 2+ words that also occur elsewhere in `keys`: one per length at each
    /// start, since a run can match one verse for longer than another.
    static func repeatedRuns(_ keys: [[String]], pairs: [PairKey: [PairPosition]]) -> [[RepeatedRun]] {
        // Words are numbered once, so following a match compares integers rather than strings.
        var ids = [String: Int]()
        let numbered = keys.map { row in row.map { key in
            if let id = ids[key] { return id }
            ids[key] = ids.count
            return ids.count - 1
        } }
        // Keyed by start * 4096 + length (verses are far shorter than 4096 words).
        var runs = keys.map { _ in [Int: [Int]]() }
        for seeds in pairs.values where seeds.count > 1 {
            // A tree of what follows each occurrence of the pair, counting how many occurrences pass
            // through each point. Comparing two occurrences word by word gives a match length where
            // their paths part (or one ends); walking one occurrence's path finds every such point at
            // once, so a common pair ("of the", thousands of times) costs linear rather than quadratic
            // time, with exactly the same lengths.
            // Each point also lists the verses of the occurrences through it: exactly the occurrences of
            // the phrase that point stands for, so counts and cross-references need no further search.
            var verses = [seeds.map(\.verse)], children = [[Int: Int]()]
            for seed in seeds {
                let row = numbered[seed.verse]
                var node = 0
                for position in (seed.start + 2)..<max(seed.start + 2, row.count) {
                    if let next = children[node][row[position]] {
                        node = next
                    } else {
                        children[node][row[position]] = verses.count
                        node = verses.count
                        verses.append([])
                        children.append([:])
                    }
                    verses[node].append(seed.verse)
                }
            }
            for seed in seeds {
                let row = numbered[seed.verse]
                var node = 0, depth = 0
                while true {
                    let position = seed.start + 2 + depth
                    guard position < row.count, let next = children[node][row[position]] else {
                        // This occurrence ends here; any other that got this far matches it this long.
                        if verses[node].count > 1 { runs[seed.verse][seed.start * 4096 + depth + 2] = verses[node] }
                        break
                    }
                    // Some other occurrence stops matching here: a match of this length.
                    if verses[node].count > verses[next].count { runs[seed.verse][seed.start * 4096 + depth + 2] = verses[node] }
                    // Past this point no other occurrence follows, so there are no longer matches.
                    if verses[next].count == 1 { break }
                    node = next
                    depth += 1
                }
            }
        }
        return runs.map { $0.map { RepeatedRun(start: $0.key / 4096, length: $0.key % 4096, verses: $0.value) } }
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
        let runs = repeatedRuns(keys, pairs: pairPositions(keys))
        if remember { lastRuns.withLock { $0 = (keys, runs) } }
        return runs
    }

    static func longestPhrases(_ keys: [[String]], minimum: Int = 2) -> (candidates: [[[PhraseMark]]], whole: [[(words: Range<Int>, mark: PhraseMark)]], all: [[(words: Range<Int>, mark: PhraseMark)]]) {
        let all = repeatedRuns(keys)
        let runs = minimum <= 2 ? all : all.map { $0.filter { $0.length >= minimum } }
        var allCandidates = [[[PhraseMark]]](), allWhole = [[(words: Range<Int>, mark: PhraseMark)]]()
        var allMaximal = [[(words: Range<Int>, mark: PhraseMark)]]()
        for (verse, row) in keys.enumerated() {
            // Each run's mark is worked out once, then handed to every word it covers, longest runs first.
            var candidates = [[PhraseMark]](repeating: [], count: row.count)
            // The run each word got first (its preferred phrase), so those runs can be listed whole.
            var preferred = [Int?](repeating: nil, count: row.count)
            let sorted = runs[verse].sorted(by: { $0.length != $1.length ? $0.length > $1.length : $0.start < $1.start })
            let marks = sorted.map { PhraseMark(occurrences: $0.verses, from: verse) }
            for (number, run) in sorted.enumerated() {
                let mark = marks[number]
                for position in run.start..<run.start + run.length where !candidates[position].contains(mark) {
                    if candidates[position].isEmpty { preferred[position] = number }
                    candidates[position].append(mark)
                }
            }
            let inStartOrder: (Int, Int) -> Bool = { a, b in
                sorted[a].start != sorted[b].start ? sorted[a].start < sorted[b].start : sorted[a].length > sorted[b].length
            }
            let whole: [(words: Range<Int>, mark: PhraseMark)] = Set(preferred.compactMap { $0 }).sorted(by: inStartOrder).map { number in
                (words: sorted[number].start..<sorted[number].start + sorted[number].length, mark: marks[number])
            }
            allCandidates.append(candidates)
            allWhole.append(whole)
            // The runs found include every shorter piece of each phrase; a phrase is a run no longer run in
            // the same verses contains. In start order (longest first at each start), a run is contained in
            // one of the same verses exactly when an earlier one reached as far: one pass, not every pair.
            // An earlier run reaching as far contains this one, so each of its occurrences holds one of this
            // run's (in the same verse): the two are in the same verses exactly when they occur equally
            // often. Comparing counts, not verse lists thousands long ("of the"), keeps this quick.
            var maximal = [(words: Range<Int>, mark: PhraseMark)](), furthest = [Int: Int]()
            for number in sorted.indices.sorted(by: inStartOrder) {
                let run = sorted[number], end = run.start + run.length
                if let reach = furthest[run.verses.count], reach >= end { continue }
                furthest[run.verses.count] = end
                maximal.append((words: run.start..<end, mark: marks[number]))
            }
            allMaximal.append(maximal)
        }
        return (allCandidates, allWhole, allMaximal)
    }
}
