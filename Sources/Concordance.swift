import AppKit

/// An alphabetical index of the compared verses: every word, or (when the comparison counts phrases)
/// the phrases it counts, with how often each occurs and where.
struct Concordance: Sendable {
    struct Occurrence: Sendable, Equatable {
        /// Index into the comparison's verses, in the order the user listed them.
        let verse: Int
        /// How many times the word occurs in that verse.
        let times: Int
    }
    struct Entry: Sendable, Equatable {
        /// The word as it normally appears: "loved", "God", "LORD"; or a phrase of such words.
        let word: String
        /// Total occurrences across the compared verses.
        let count: Int
        /// Each verse containing the word, in compared order.
        let verses: [Occurrence]
    }

    private(set) var entries: [Entry]
    let verseCount: Int
    /// The filter the entries were narrowed by, if any (for the summary).
    private(set) var filter = ""

    /// Keeps only the entries containing `text`, ignoring case and accents; blank keeps them all.
    mutating func filter(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        filter = text
        func matches(_ entry: Entry) -> Bool { entry.word.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        entries = entries.filter(matches)
    }
    /// Whether the entries are phrases (the comparison counted phrases) rather than single words.
    let phrases: Bool
    /// In a word-list index, the list's name (nil otherwise; "" when there's no list to index).
    private(set) var listName: String?
    var totalWords: Int { entries.reduce(0) { $0 + $1.count } }

    /// With `phrases` (nil: whenever the comparison has phrases), the shared phrases rather than the words.
    init(_ comparison: Comparison, phrases listsPhrases: Bool? = nil) {
        /// Spellings seen for one word form, split by where they occur, to decide how to display it.
        struct FormTally {
            var lowercase = [String: Int]()
            var capitalizedMidSentence = [String: Int]()
            var capitalizedAtStart = [String: Int]()
            var total = 0
        }
        let wantPhrases = (listsPhrases ?? (comparison.unit != .words)) && comparison.unit != .words
        let isExact = comparison.matching == .exact
        // Occurrences by what the comparison counts (`key`); spellings by spelling (`form`), which differ
        // when word forms or Strong's numbers make several spellings one word.
        var keyToIndex = [String: Int]()
        var keyNames = [String]()
        var keyOccurrences = [[Occurrence]]()
        var formsOfKey = [String: Set<String>]()
        var spellings = [String: FormTally]()
        let estKeys = min(comparison.shown.count * 8, 16_000)
        spellings.reserveCapacity(estKeys)
        if !wantPhrases {
            keyToIndex.reserveCapacity(estKeys)
            keyNames.reserveCapacity(estKeys)
            keyOccurrences.reserveCapacity(estKeys)
        }
        if !isExact { formsOfKey.reserveCapacity(estKeys) }

        // Only the verses that are output; any compared beyond the limit are left out.
        for (index, row) in comparison.verses[comparison.shown].enumerated() {
            var contiguous = row.verse.text
            contiguous.makeContiguousUTF8()
            let rawText = contiguous
            var nsText: NSString? = nil
            for word in row.words {
                if !wantPhrases {
                    if let keyIdx = keyToIndex[word.key] {
                        let count = keyOccurrences[keyIdx].count
                        if count > 0 && keyOccurrences[keyIdx][count - 1].verse == index {
                            keyOccurrences[keyIdx][count - 1] = Occurrence(verse: index, times: keyOccurrences[keyIdx][count - 1].times + 1)
                        } else {
                            keyOccurrences[keyIdx].append(Occurrence(verse: index, times: 1))
                        }
                    } else {
                        keyToIndex[word.key] = keyNames.count
                        keyNames.append(word.key)
                        keyOccurrences.append([Occurrence(verse: index, times: 1)])
                    }
                }
                if !isExact {
                    formsOfKey[word.key, default: []].insert(word.form)
                }
                if Self.isLowercased(word.text) {
                    spellings[word.form, default: FormTally()].lowercase[word.text, default: 0] += 1
                    spellings[word.form]!.total += 1
                } else if Self.startsSentence(word.range, in: rawText, nsText: &nsText) {
                    spellings[word.form, default: FormTally()].capitalizedAtStart[word.text, default: 0] += 1
                    spellings[word.form]!.total += 1
                } else {
                    spellings[word.form, default: FormTally()].capitalizedMidSentence[word.text, default: 0] += 1
                    spellings[word.form]!.total += 1
                }
            }
        }
        // Lowercase anywhere means an ordinary word ("For" at a sentence start is still "for").
        // Capitalized mid-sentence means a proper noun ("God", "LORD"). A word only ever seen at
        // the start of a sentence is an ordinary word too.
        var formDisplay = [String: String](minimumCapacity: spellings.count)
        for (form, tally) in spellings {
            if let best = Self.mostFrequent(tally.lowercase)
                ?? Self.mostFrequent(tally.capitalizedMidSentence)
                ?? Self.mostFrequent(tally.capitalizedAtStart)?.lowercased() {
                formDisplay[form] = best
            }
        }
        /// A word's spellings, most used first (then alphabetically).
        func shownForms(_ key: String) -> [String] {
            if isExact {
                return formDisplay[key].map { [$0] } ?? []
            }
            let forms = (formsOfKey[key] ?? []).sorted { a, b in
                let (x, y) = (spellings[a]?.total ?? 0, spellings[b]?.total ?? 0)
                return x != y ? x > y : a < b
            }
            var seen = Set<String>()
            return forms.compactMap { formDisplay[$0] }.filter { seen.insert($0).inserted }
        }
        let unsorted: [Entry]
        if !wantPhrases {
            phrases = false
            unsorted = keyNames.indices.map { i in
                let key = keyNames[i]
                let occs = keyOccurrences[i]
                let wordName: String
                if isExact {
                    wordName = formDisplay[key] ?? key
                } else {
                    let forms = shownForms(key).sorted { $0.count != $1.count ? $0.count < $1.count : $0 < $1 }
                    if forms.isEmpty {
                        wordName = key
                    } else {
                        let number = StrongsIndex.isNumber(key) ? " (\(StrongsIndex.display(key)))" : ""
                        wordName = forms.joined(separator: ", ") + number
                    }
                }
                let total = occs.reduce(0) { $0 + $1.times }
                return Entry(word: wordName, count: total, verses: occs)
            }
        } else {
            phrases = true
            // In a phrase, each word as it's most often written.
            let display: [String: String]
            if isExact {
                display = formDisplay
            } else {
                var map = [String: String](minimumCapacity: formsOfKey.count)
                for key in formsOfKey.keys {
                    if let first = shownForms(key).first { map[key] = first }
                }
                display = map
            }
            unsorted = Self.phraseEntries(comparison, display: display)
        }
        entries = Self.sorted(unsorted)
        verseCount = comparison.shown.count
    }

    /// A word-list index: the entries of the word lists `lists` found in the shown verses, as one A–Z
    /// index under their names joined ("Faith words and Place Names"), with how often and where; entries
    /// not in the verses are left out, and an entry in several lists is listed once. Words count as the same as the comparison
    /// counts them (Same word): by spelling, by word forms ("love" finds "loved"), or by Strong's number
    /// (a listed spelling finds every word with the numbers it has in the verses). A listed phrase
    /// matches its words in a row.
    /// In a list matching word forms, a listed word also finds its other forms. Words in `exclusions` (by
    /// verse reference) aren't found in those verses; words in `adding` are found as their list's there.
    init(_ comparison: Comparison, lists: [WordList], excluding exclusions: [String: [String]] = [:], adding: [String: [String: UUID]] = [:]) {
        let matcher = ListMatcher(comparison, excluding: exclusions, adding: adding)
        var seen = Set<String>()
        var found = lists.flatMap { list in
            list.entries.compactMap { text -> (key: String, entry: Entry)? in
                guard let match = matcher.match(text, forms: list.matchesForms), seen.insert(match.key).inserted else { return nil }
                return (match.key, Entry(word: match.display, count: match.verses.reduce(0) { $0 + $1.times }, verses: match.verses))
            }
        }
        // Words marked by hand join the entry for the same word, or are entries of their own.
        for added in matcher.added(to: Set(lists.map(\.id))) {
            let entry = found.firstIndex { $0.key == added.form }
            let verses = ListMatcher.merging(entry.map { found[$0].entry.verses } ?? [], added.verses)
            let merged = Entry(word: entry.map { found[$0].entry.word } ?? added.form, count: verses.reduce(0) { $0 + $1.times }, verses: verses)
            if let entry { found[entry].entry = merged } else { found.append((added.form, merged)) }
        }
        entries = Self.sorted(found.map(\.entry))
        let names = lists.map(\.name)
        listName = names.isEmpty ? "" : ListFormatter.localizedString(byJoining: names)
        phrases = false
        verseCount = comparison.shown.count
    }

    /// Entries in alphabetical order, ignoring case and accents and with numbers in numeric order.
    private static func sorted(_ entries: [Entry]) -> [Entry] {
        guard entries.count > 1 else { return entries }
        // Precompute ASCII-lowercased sort keys for pure letter+space entries (the vast majority of words
        // and phrases), avoiding O(N log N) Foundation string comparisons while keeping identical ordering.
        struct SortItem {
            let entry: Entry
            let asciiKey: String?
        }
        var items = [SortItem]()
        items.reserveCapacity(entries.count)
        for entry in entries {
            var plain = true
            var hasUpper = false
            for b in entry.word.utf8 {
                if b == 0x20 || (b >= 0x61 && b <= 0x7A) { continue }
                if b >= 0x41 && b <= 0x5A { hasUpper = true; continue }
                plain = false
                break
            }
            if plain {
                let key: String
                if !hasUpper {
                    key = entry.word
                } else {
                    var copy = entry.word
                    key = copy.withUTF8 { bytes in
                        withUnsafeTemporaryAllocation(of: UInt8.self, capacity: bytes.count) { buf in
                            for i in 0..<bytes.count {
                                let c = bytes[i]
                                buf[i] = (c >= 0x41 && c <= 0x5A) ? (c | 0x20) : c
                            }
                            return String(decoding: buf, as: UTF8.self)
                        }
                    }
                }
                items.append(SortItem(entry: entry, asciiKey: key))
            } else {
                items.append(SortItem(entry: entry, asciiKey: nil))
            }
        }
        items.sort { a, b in
            if let ka = a.asciiKey, let kb = b.asciiKey {
                return ka == kb ? a.entry.word < b.entry.word : ka < kb
            }
            let order = a.entry.word.compare(b.entry.word, options: [.caseInsensitive, .diacriticInsensitive, .numeric])
            return order == .orderedSame ? a.entry.word < b.entry.word : order == .orderedAscending
        }
        return items.map(\.entry)
    }

    /// The phrases a phrase comparison counts, in the shown verses: each word's longest repeated run.
    /// Each is shown as its words normally appear.
    private static func phraseEntries(_ comparison: Comparison, display: [String: String]) -> [Entry] {
        guard case .longestPhrases(let minimum) = comparison.unit else { return [] }
        let minimumLength = Comparison.clampedLength(minimum)
        let rows = comparison.verses[comparison.shown].map { $0.words.map(\.key) }
        // The comparison found these runs already when every verse is shown, so they're usually reused.
        let runs = Comparison.repeatedRuns(rows, remember: rows.count == comparison.verses.count)
        // Each run lists the verse of every occurrence of its exact words, so the occurrences of a phrase
        // are read off any run of it rather than searched for.
        var found = [String: (word: String, occurrences: [Int])]()
        found.reserveCapacity(rows.count * 2)
        for (verse, row) in rows.enumerated() {
            let verseRuns = minimumLength <= 2 ? runs[verse] : runs[verse].filter { $0.length >= minimumLength }
            guard !verseRuns.isEmpty else { continue }
            // Each word's longest repeated run (the earliest, on a tie), as in the verse exports.
            let sorted = verseRuns.sorted { $0.length != $1.length ? $0.length > $1.length : $0.start < $1.start }
            var covered = [Bool](repeating: false, count: row.count)
            for run in sorted {
                let words = run.start..<run.start + run.length
                var unc = false
                for position in words where !covered[position] { unc = true; break }
                guard unc else { continue }
                for position in words { covered[position] = true }
                let key = row[words].joined(separator: " ")
                if found[key] == nil {
                    var displayed = ""
                    for (offset, pos) in words.enumerated() {
                        if offset > 0 { displayed += " " }
                        let k = row[pos]
                        displayed += display[k] ?? k
                    }
                    found[key] = (displayed, run.verses)
                }
            }
        }
        return found.values.map { item in
            // One occurrence per entry in `occurrences`, which is in compared order.
            var verses = [Occurrence]()
            verses.reserveCapacity(min(item.occurrences.count, 16))
            for verse in item.occurrences {
                if let last = verses.last, last.verse == verse {
                    verses[verses.count - 1] = Occurrence(verse: verse, times: last.times + 1)
                } else {
                    verses.append(Occurrence(verse: verse, times: 1))
                }
            }
            return Entry(word: item.word, count: item.occurrences.count, verses: verses)
        }
    }

    /// Entries grouped under their first letter ("#" for words starting with a digit).
    var sections: [(title: String, entries: [Entry])] {
        var result = [(title: String, entries: [Entry])]()
        for entry in entries {
            let title = Self.sectionTitle(entry.word)
            if result.last?.title == title {
                result[result.count - 1].entries.append(entry)
            } else {
                result.append((title, [entry]))
            }
        }
        return result
    }

    /// "1,234 words · 456 different · 12 verses", or for phrases "30 shared phrases · 64 occurrences · 12 verses"
    var summary: String {
        let verses = verseCount == 1 ? "1 verse" : "\(verseCount.formatted()) verses"
        if let listName {
            if listName.isEmpty { return "No word lists are chosen. Switch one on under Word lists on the Compare tab (Style Only lists are left out)." }
            let words = entries.count == 1 ? "1 word" : "\(entries.count.formatted()) words"
            if !filter.isEmpty { return "\(words) from \(listName) containing “\(filter)” · \(verses)" }
            return "\(words) from \(listName) · \(totalWords.formatted()) occurrences · \(verses)"
        }
        if !filter.isEmpty {
            let what = phrases ? (entries.count == 1 ? "phrase" : "phrases") : (entries.count == 1 ? "word" : "words")
            return "\(entries.count.formatted()) \(what) containing “\(filter)” · \(verses)"
        }
        if phrases { return "\(entries.count.formatted()) phrases · \(totalWords.formatted()) occurrences · \(verses)" }
        return "\(totalWords.formatted()) words · \(entries.count.formatted()) different · \(verses)"
    }
    var title: String {
        if let listName { return listName.isEmpty ? "Word List Index" : "\(listName) Index" }
        return phrases ? "Phrase Index" : "Word Index"
    }

    static func sectionTitle(_ word: String) -> String {
        guard let first = word.first, first.isLetter else { return "#" }
        return String(first).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).uppercased()
    }

    private static func mostFrequent(_ forms: [String: Int]) -> String? {
        forms.max { a, b in a.value != b.value ? a.value < b.value : a.key > b.key }?.key
    }

    private static func isLowercased(_ text: String) -> Bool {
        for b in text.utf8 {
            if b >= 0x80 { return text == text.lowercased() }
            if b >= 0x41 && b <= 0x5A { return false }
        }
        return true
    }

    private static let skippedBeforeWord = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "‘“\"'(["))
    private static let sentenceEnders = CharacterSet(charactersIn: ".?!")

    /// True when the word begins the verse or follows sentence-ending punctuation (ignoring spaces and
    /// opening quotes), where a capital letter says nothing about whether it's a proper noun.
    private static func startsSentence(_ range: NSRange, in rawText: String, nsText: inout NSString?) -> Bool {
        if range.location == 0 { return true }
        let asciiDecision: Bool? = rawText.utf8.withContiguousStorageIfAvailable { bytes in
            for b in bytes where b >= 0x80 { return nil }
            var i = range.location - 1
            while i >= 0 {
                let b = bytes[i]
                if b == 0x20 || (b >= 0x09 && b <= 0x0D) || b == 0x22 || b == 0x27 || b == 0x28 || b == 0x5B {
                    i -= 1
                    continue
                }
                return b == 0x2E || b == 0x3F || b == 0x21
            }
            return true
        } ?? nil
        if let asciiDecision { return asciiDecision }
        let text = nsText ?? {
            let bridged = rawText as NSString
            nsText = bridged
            return bridged
        }()
        var i = range.location - 1
        while i >= 0 {
            guard let scalar = UnicodeScalar(text.character(at: i)) else { return false }
            if skippedBeforeWord.contains(scalar) { i -= 1; continue }
            return sentenceEnders.contains(scalar)
        }
        return true
    }
}

extension Documents {
    /// Where an entry's word occurs: "John 3:16; Romans 5:8 (×2)".
    func concordanceReferences(_ entry: Concordance.Entry) -> String {
        entry.verses.map { $0.times > 1 ? "\(reference($0.verse)) (×\($0.times))" : reference($0.verse) }.joined(separator: "; ")
    }

    /// One entry as styled runs: the word in bold and in its count color (as in the verse exports),
    /// then its count and references.
    func concordanceRuns(_ entry: Concordance.Entry) -> [Run] {
        // A word-list index is plain bold: its entries aren't counted words or phrases.
        if options.concordanceOfWordLists { return concordanceListRuns(entry) }
        // Phrases are marked like shared phrases (twice to four times), words like word counts; with that
        // marking switched off on the Compare tab, the entry stays plain (bold black).
        let phrases = concordanceListsPhrases
        let marked = countMarked(Run(text: entry.word, bold: true),
                                 word: !phrases && options.markWords && options.marksWordCount(entry.count) ? entry.count : nil,
                                 phrase: phrases && options.markPhrases && options.phraseMarking.marksCount(entry.count) ? entry.count : nil)
        let style = phrases ? phraseStyle(entry.count) : countStyle(entry.count)
        let enabled = phrases ? options.markPhrases && options.phraseMarking.marksCount(entry.count) : options.markWords && options.marksWordCount(entry.count)
        var runs = enabled ? style.markers.wrapping(marked) : [marked]
        runs.append(Run(text: " (\(entry.count)): "))
        for (i, occurrence) in entry.verses.enumerated() {
            if i > 0 { runs.append(Run(text: "; ")) }
            runs.append(Run(text: reference(occurrence.verse), target: occurrence.verse))
            if occurrence.times > 1 { runs.append(Run(text: " (×\(occurrence.times))")) }
        }
        return runs
    }

    /// A word-list index entry: the word in plain bold, then its count and references.
    private func concordanceListRuns(_ entry: Concordance.Entry) -> [Run] {
        var runs = [Run(text: entry.word, bold: true)]
        runs.append(Run(text: " (\(entry.count)): "))
        for (i, occurrence) in entry.verses.enumerated() {
            if i > 0 { runs.append(Run(text: "; ")) }
            runs.append(Run(text: reference(occurrence.verse), target: occurrence.verse))
            if occurrence.times > 1 { runs.append(Run(text: " (×\(occurrence.times))")) }
        }
        return runs
    }

    func concordanceHTML() -> Data {
        let concordance = concordance()
        let sections = concordance.sections
        var body = "<h1>\(concordance.title)</h1>\n<p class=\"summary\">\(escapeHTML(concordance.summary))</p>\n"
        body += "<nav>" + sections.indices.map { "<a href=\"#section-\($0)\">\(escapeHTML(sections[$0].title))</a>" }.joined(separator: " ") + "</nav>\n"
        for (i, section) in sections.enumerated() {
            body += "<h2 id=\"section-\(i)\">\(escapeHTML(section.title))</h2>\n"
            for entry in section.entries where !Task.isCancelled { body += "<p>\(htmlRuns(concordanceRuns(entry), links: false, verseData: true))</p>\n" }
        }
        return Data("""
        <!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>\(concordance.title)</title><style>
        body{font-family:Georgia,serif;font-size:\(options.htmlSize)pt;line-height:1.5;max-width:60em;margin:2em auto;padding:0 1em;color:black;background:white}h1{font-size:180%;margin:0 0 .2em}h2{font-size:140%;margin:1.2em 0 .3em;border-bottom:1px solid #ccc}.summary{color:#555}nav{margin:.5em 0 1em}nav a{margin-right:.4em}a{color:inherit}p{margin:0 0 .4em;padding-left:1.5em;text-indent:-1.5em} @media print{body{margin:0;max-width:none}nav{display:none}}
        </style></head><body>\(body)</body></html>
        """.utf8)
    }

    /// Styled text for the RTF preview and export (and the HTML preview's styled-text mode, at the HTML
    /// size): title, summary, letter headings, and entries with a hanging indent so long reference
    /// lists wrap under the word.
    /// With `links`, each reference links to its verse ("verse:N") and each letter heading is marked
    /// with its section's number, for the on-screen preview; the RTF export has neither.
    func concordanceAttributed(size: Double? = nil, links: Bool = false) -> NSAttributedString {
        let concordance = concordance()
        let size = size ?? options.rtfSize
        var builder = StyledTextBuilder()
        var sectionAnchors = [(section: Int, range: NSRange)]()
        // Fonts, paragraph styles and attribute dictionaries are made once per kind of paragraph, not per entry.
        var fontsBySize = [Double: [NSFont]]()
        var paragraphs = [String: (style: NSParagraphStyle, newline: NSDictionary)]()
        var styleCaches = [String: AttributeCache]()
        func append(_ runs: [Run], size: Double, spacingBefore: Double = 0, spacingAfter: Double, hangingIndent: Bool = false, section: Int? = nil) {
            let kind = "\(size) \(spacingBefore) \(spacingAfter) \(hangingIndent)"
            let paragraph: (style: NSParagraphStyle, newline: NSDictionary)
            if let known = paragraphs[kind] {
                paragraph = known
            } else {
                let style = NSMutableParagraphStyle()
                style.paragraphSpacingBefore = spacingBefore
                style.paragraphSpacing = spacingAfter
                if hangingIndent { style.headIndent = size * 1.5 }
                paragraph = (style, [NSAttributedString.Key.paragraphStyle: style] as NSDictionary)
                paragraphs[kind] = paragraph
            }
            let cache: AttributeCache
            if let known = styleCaches[kind] {
                cache = known
            } else {
                cache = AttributeCache()
                styleCaches[kind] = cache
            }
            let fonts: [NSFont]
            if let known = fontsBySize[size] {
                fonts = known
            } else {
                fonts = self.fonts(size: size)
                fontsBySize[size] = fonts
            }
            let start = builder.length
            appendAttributed(runs, to: &builder, size: size, fonts: fonts, cache: cache, links: links, paragraphStyle: paragraph.style)
            if let section, links, builder.length > start {
                sectionAnchors.append((section, NSRange(location: start, length: builder.length - start)))
            }
            builder.append("\n", paragraph.newline)
        }
        append([Run(text: concordance.title, bold: true)], size: size * 1.8, spacingAfter: size * 0.2)
        append([Run(text: concordance.summary, color: .darkGray)], size: size, spacingAfter: size * 0.6)
        for (number, section) in concordance.sections.enumerated() where !Task.isCancelled {
            append([Run(text: section.title, bold: true)], size: size * 1.4, spacingBefore: size * 0.6, spacingAfter: size * 0.3, section: number)
            for entry in section.entries {
                append(concordanceRuns(entry), size: size, spacingAfter: size * 0.25, hangingIndent: true)
            }
        }
        let output = NSMutableAttributedString()
        builder.write(to: output)
        output.beginEditing()
        for anchor in sectionAnchors {
            output.addAttribute(.sectionAnchor, value: anchor.section, range: anchor.range)
        }
        output.endEditing()
        return output
    }

    func concordanceRTF() throws -> Data {
        let text = concordanceAttributed()
        return try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }

    /// One row per word: Word, Occurrences, Verses, References. UTF-8 with a byte-order mark so Excel
    /// reads curly apostrophes correctly; Windows line endings per RFC 4180.
    func concordanceCSV() -> Data {
        let concordance = concordance()
        var rows = [(concordance.phrases ? "Phrase" : "Word") + ",Occurrences,Verses,References"]
        for entry in concordance.entries {
            rows.append([entry.word, String(entry.count), String(entry.verses.count), concordanceReferences(entry)].map(Self.csvField).joined(separator: ","))
        }
        return Data(("\u{FEFF}" + rows.joined(separator: "\r\n") + "\r\n").utf8)
    }

    private static let csvSpecial = CharacterSet(charactersIn: ",\"\r\n")
    private static let formulaStarters = CharacterSet(charactersIn: "=+-@\t\r")

    /// Quotes a CSV field when needed. Spreadsheet apps treat cells starting with = + - @ as formulas;
    /// book names come from Bible files, which may be untrusted, so such cells get a leading apostrophe.
    static func csvField(_ value: String) -> String {
        var value = value
        if let first = value.unicodeScalars.first, formulaStarters.contains(first) { value = "'" + value }
        if value.unicodeScalars.contains(where: csvSpecial.contains) {
            value = "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    /// Shows a text export (the CSV) in the rich-text preview.
    static func plainTextPreview(_ data: Data) -> NSAttributedString {
        var text = String(decoding: data, as: UTF8.self)
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        return NSAttributedString(string: text, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular), .foregroundColor: NSColor.black])
    }
}

/// Finds word-list entries in a comparison's shown verses. Words count as the same as the comparison
/// counts them (Same word): by spelling, by word forms ("love" finds "loved"), or by Strong's number (a
/// listed spelling finds every word with the numbers it has in the verses). A listed phrase matches its
/// words in a row. Used by the word-list index and word-list flash cards.
struct ListMatcher {
    struct Match {
        /// The entry as written in the list.
        let text: String
        /// The entry, then any other spellings it was found as: "love (loved, loveth)".
        let display: String
        /// The entry's words, lowercased: the same for entries differing only in case or punctuation.
        let key: String
        /// Each shown verse containing it (index into the comparison's verses), in order.
        let verses: [Concordance.Occurrence]
    }

    private let matching: WordMatching
    private let rows: [[String]]
    /// The keys each spelling has in the verses (one, unless Strong's numbers tell its uses apart).
    private var keysOfForm = [String: Set<String>]()
    /// Every key's verses and the spellings it was found as, found once for all the entries.
    private var keyVerses = [String: [Concordance.Occurrence]](), spellingsOfKey = [String: Set<String>]()
    /// The spellings in the verses sharing each stem, for lists that match word forms.
    private var spellingsOfStem = [String: Set<String>]()

    /// Words in `exclusions` (by verse reference, lowercased spellings) are left out in their verses, as
    /// the lists leave them unmarked there.
    /// The shown verses' words marked by hand as a list's (see `added(to:)`), by lowercased spelling.
    private var additions = [String: (list: UUID, verses: [Concordance.Occurrence])]()

    /// Words in `additions` (by verse reference, each lowercased spelling's list) are found as their
    /// list's in those verses, by `added(to:)`.
    init(_ comparison: Comparison, excluding exclusions: [String: [String]] = [:], adding: [String: [String: UUID]] = [:]) {
        matching = comparison.matching
        let shown = comparison.verses[comparison.shown]
        for (verse, row) in shown.enumerated() {
            guard let added = adding[row.verse.reference] else { continue }
            for (form, list) in added.sorted(by: { $0.key < $1.key }) {
                let times = row.words.filter { $0.form == form }.count
                guard times > 0, additions[form].map({ $0.list == list }) ?? true else { continue }
                additions[form, default: (list, [])].verses.append(Concordance.Occurrence(verse: verse, times: times))
            }
        }
        // An excluded word matches no entry: nothing is keyed "", so phrases don't run through it either.
        let words = shown.map { row in
            guard let excluded = exclusions[row.verse.reference] else { return row.words }
            return row.words.map { excluded.contains($0.form) ? Word(text: $0.text, key: "", range: $0.range, form: "") : $0 }
        }
        rows = words.map { $0.map(\.key) }
        for (verse, row) in words.enumerated() {
            var times = [String: Int]()
            for word in row where !word.key.isEmpty {
                keysOfForm[word.form, default: []].insert(word.key)
                times[word.key, default: 0] += 1
                let spelling = word.text == word.text.uppercased() && word.text.count > 1 ? word.text : word.text.lowercased()
                spellingsOfKey[word.key, default: []].insert(spelling)
            }
            for (key, count) in times { keyVerses[key, default: []].append(Concordance.Occurrence(verse: verse, times: count)) }
        }
        for form in keysOfForm.keys { spellingsOfStem[WordForms.stem(form), default: []].insert(form) }
    }

    /// The words marked by hand as one of `lists`' (by id) in the shown verses, each with the verses
    /// it's marked in, in alphabetical order. A word marked as different lists counts for the first found.
    func added(to lists: Set<UUID>) -> [(form: String, list: UUID, verses: [Concordance.Occurrence])] {
        additions.filter { lists.contains($0.value.list) }.sorted { $0.key < $1.key }.map { ($0.key, $0.value.list, $0.value.verses) }
    }

    /// `verses` with the verses of `more` that aren't among them, in verse order.
    static func merging(_ verses: [Concordance.Occurrence], _ more: [Concordance.Occurrence]) -> [Concordance.Occurrence] {
        let have = Set(verses.map(\.verse))
        return (verses + more.filter { !have.contains($0.verse) }).sorted { $0.verse < $1.verse }
    }

    /// The keys a listed word stands for under the Same word setting.
    private func keys(of form: String) -> Set<String> {
        switch matching {
        case .exact: [form]
        case .forms: [WordForms.stem(form)]
        case .strongs: keysOfForm[form] ?? []
        }
    }

    /// The keys a listed word stands for in a list matching word forms: those of every spelling in the
    /// verses with its stem (so "love" finds "loved" whatever Same word is).
    private func keys(ofAnyForm form: String) -> Set<String> {
        (spellingsOfStem[WordForms.stem(form)] ?? []).reduce(into: keys(of: form)) { $0.formUnion(keys(of: $1)) }
    }

    /// Where the entry `text` occurs; nil when it's in none of the verses. With `forms`, its words match
    /// their other forms too, as a list matching word forms highlights them.
    func match(_ text: String, forms matchForms: Bool = false) -> Match? {
        let forms = Comparison.keys(in: text)
        guard !forms.isEmpty else { return nil }
        let wanted = forms.map(matchForms ? keys(ofAnyForm:) : keys(of:))
        guard wanted.allSatisfy({ !$0.isEmpty }) else { return nil }
        var verses = [Concordance.Occurrence]()
        var spellings = Set<String>()
        if wanted.count == 1 {
            // Each key's occurrences, merged in verse order.
            var times = [Int: Int]()
            for key in wanted[0] {
                for occurrence in keyVerses[key] ?? [] { times[occurrence.verse, default: 0] += occurrence.times }
                spellings.formUnion(spellingsOfKey[key] ?? [])
            }
            verses = times.keys.sorted().map { Concordance.Occurrence(verse: $0, times: times[$0]!) }
        } else {
            for (verse, row) in rows.enumerated() where wanted.count <= row.count {
                let times = (0...(row.count - wanted.count)).filter { start in
                    wanted.indices.allSatisfy { wanted[$0].contains(row[start + $0]) }
                }.count
                if times > 0 { verses.append(Concordance.Occurrence(verse: verse, times: times)) }
            }
        }
        guard !verses.isEmpty else { return nil }
        let others = spellings.filter { $0.lowercased() != text.lowercased() }
            .sorted { $0.count != $1.count ? $0.count < $1.count : $0 < $1 }
        let display = others.isEmpty ? text : "\(text) (\(others.joined(separator: ", ")))"
        return Match(text: text, display: display, key: forms.joined(separator: " "), verses: verses)
    }
}
