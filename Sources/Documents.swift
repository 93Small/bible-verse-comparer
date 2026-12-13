import AppKit
import CoreText

/// A marking color, used for a run's text color or for the highlight behind it (each has its own table).
enum RunColor: Int, CaseIterable {
    case black
    /// Words used once, twice and three times.
    case blue
    case green
    case red
    case darkGray
    /// Shared phrases used twice, three times and four times.
    case phraseTwice
    case phraseThreeTimes
    case phraseFourTimes
    /// The colors of unique beginnings and endings.
    case uniqueBeginning
    case uniqueEnding

    /// This color's row in the priority ranking (nil for black and gray).
    var priorityItem: PriorityItem? {
        switch self {
        case .blue: .wordsOnce
        case .green: .wordsTwice
        case .red: .wordsThreeTimes
        case .phraseTwice: .phrasesTwice
        case .phraseThreeTimes: .phrasesThreeTimes
        case .phraseFourTimes: .phrasesFourTimes
        case .uniqueBeginning: .opening
        case .uniqueEnding: .closing
        case .black, .darkGray: nil
        }
    }

    /// The colors that show a count (as opposed to black text, gray references and unique parts).
    var showsCount: Bool {
        switch self {
        case .blue, .green, .red, .phraseTwice, .phraseThreeTimes, .phraseFourTimes: true
        default: false
        }
    }
}

struct Run {
    var text: String
    /// The text color.
    var color: RunColor = .black
    /// The highlight behind the text, if any: the top one when several overlap.
    var background: RunColor? = nil
    /// Lower-priority highlights under `background`, bottom first. Partly transparent highlights blend
    /// with these, like layers of highlighter; a solid one covers them. (A word list's highlight goes on top.)
    var backgroundsBelow: [RunColor] = []
    var bold = false
    var italic = false
    var underline = false
    /// The counted-word underline, drawn double so it's told apart from the unique-beginning underline.
    var doubleUnderline = false
    /// The shared-phrase underline, drawn thick.
    var thickUnderline = false
    /// Which count's underline the double or thick one is, so the priority ranking can weigh it.
    var underlineItem: PriorityItem? = nil
    var subscripted = false
    var superscripted = false
    var target: Int? = nil
    /// The word list (index into `Options.wordLists`) whose highlight goes behind this text.
    var list: Int? = nil
    /// Sub- and superscripts are both drawn at the reduced size.
    var small: Bool { subscripted || superscripted }

    /// Whether `other` looks exactly like this run (everything but its text), so the two can be one.
    func looksLike(_ other: Run) -> Bool {
        color == other.color && background == other.background && backgroundsBelow == other.backgroundsBelow
            && bold == other.bold && italic == other.italic && underline == other.underline
            && doubleUnderline == other.doubleUnderline && thickUnderline == other.thickUnderline
            && subscripted == other.subscripted && superscripted == other.superscripted
            && target == other.target && list == other.list
    }

    /// `runs` with neighbors that look alike joined and empty ones dropped: the same text, written
    /// with far fewer pieces (a verse averages over 70 runs, most of them plain words and spaces).
    static func merged(_ runs: [Run]) -> [Run] {
        var result = [Run]()
        result.reserveCapacity(runs.count / 2)
        for run in runs where !run.text.isEmpty {
            if let last = result.last, last.looksLike(run) {
                result[result.count - 1].text += run.text
            } else {
                result.append(run)
            }
        }
        return result
    }
    /// Index into `Documents.fonts(size:)`.
    var fontIndex: Int { (italic ? 4 : 0) + (bold ? 2 : 0) + (small ? 1 : 0) }

    /// This run with a word count's bold, italics and (double) underline added.
    func styled(_ style: CountStyle) -> Run {
        var run = self
        run.bold = run.bold || style.bold
        run.italic = run.italic || style.italic
        run.doubleUnderline = run.doubleUnderline || style.underline
        return run
    }
}
func escapeHTML(_ text: String) -> String {
    text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
}
func hex(_ color: NSColor) -> String {
    let rgb = color.usingColorSpace(.sRGB) ?? .black
    return String(format: "#%02x%02x%02x", Int((rgb.redComponent * 255).rounded()), Int((rgb.greenComponent * 255).rounded()), Int((rgb.blueComponent * 255).rounded()))
}
struct Documents {
    struct Flashcard {
        let verseIndex: Int
        let verseIndices: [Int]
        let focusWord: Word?
        /// The shared phrase a phrase card is about, as it reads in the verse it was first found in.
        var focusPhrase: FocusPhrase? = nil
        let number: Int
        let destination: Int?
    }
    struct FocusPhrase {
        let text: String
        let key: String
        let count: Int

        /// A shared run of a verse, as its text reads there (punctuation inside the run included).
        init?(_ run: (words: Range<Int>, mark: PhraseMark), in row: ComparedVerse) {
            let words = row.words[run.words]
            guard let first = words.first, let last = words.last else { return nil }
            let range = NSRange(location: first.range.location, length: NSMaxRange(last.range) - first.range.location)
            text = (row.verse.text as NSString).substring(with: range)
            key = words.map(\.key).joined(separator: " ")
            count = run.mark.count
        }
    }

    let comparison: Comparison
    let options: Options
    /// The flash cards, built the first time they're needed (PDF flash cards, Anki, the card preview)
    /// rather than for every document, since HTML and RTF never use them.
    var flashcards: [Flashcard] {
        cards.withLock { cards in
            if let cards { return cards }
            let made = Self.makeFlashcards(comparison, options)
            cards = made
            return made
        }
    }
    private let cards = Locked<[Flashcard]?>(nil)
    /// Text colors and highlight colors (opacity applied), both indexed by RunColor.
    fileprivate let textColors: [NSColor]
    fileprivate let highlightColors: [NSColor?]
    private let htmlTextColors: [String]
    private let htmlHighlightColors: [String?]
    /// Word-list highlight colors (opacity applied), by list index, and the enabled lists' keys in order.
    fileprivate let listColors: [NSColor]
    private let listKeys: [(list: Int, words: Set<String>, phrases: [[String]])]
    /// Where the PDF background images named in the options are stored.
    var backgroundStore = BackgroundStore.shared
    /// Writes only the first this many verses (or flash cards): a quick first draw of a long list's
    /// preview, shown while the whole document renders. Nil writes them all.
    var verseLimit: Int?
    /// The verses the Verses output writes.
    private var outputVerses: Range<Int> {
        guard let verseLimit else { return comparison.shown }
        return comparison.shown.lowerBound..<min(comparison.shown.upperBound, comparison.shown.lowerBound + verseLimit)
    }
    /// Marked verses shared with earlier renders (see MarkingCache), and the generation this document uses.
    private var markingCache: (cache: MarkingCache, generation: Int)?
    /// Reuse (and fill) `cache` for this document's marked verses.
    mutating func useMarkingCache(_ cache: MarkingCache) {
        markingCache = (cache, cache.generation(for: comparison.id, options: options))
    }
    /// Each priority row's rank (lower wins), worked out once rather than for every word.
    private let rankTable: [PriorityItem: Int]
    private func rank(_ item: PriorityItem) -> Int { rankTable[item] ?? PriorityItem.allCases.count }
    private func ranks(_ item: PriorityItem, above other: PriorityItem) -> Bool { rank(item) < rank(other) }

    init(comparison: Comparison, options: Options) {
        self.comparison = comparison
        self.options = options
        rankTable = Dictionary(uniqueKeysWithValues: PriorityItem.allCases.map { ($0, options.rank($0)) })
        // Opacities are clamped, since saved settings could hold out-of-range values.
        func faded(_ color: NSColor, _ opacity: Double) -> NSColor {
            color.withAlphaComponent(CGFloat(min(max(opacity, Options.highlightOpacityRange.lowerBound), Options.highlightOpacityRange.upperBound)))
        }
        let phrase = options.phraseMarking
        var text = [NSColor](repeating: .black, count: RunColor.allCases.count)
        var highlight = [NSColor?](repeating: nil, count: RunColor.allCases.count)
        func set(_ slot: RunColor, _ color: NSColor, _ behind: NSColor?) { text[slot.rawValue] = color; highlight[slot.rawValue] = behind }
        set(.darkGray, .darkGray, nil)
        set(.blue, options.blue, faded(options.highlightOnce, options.opacity(separate: options.highlightOnceOpacity)))
        set(.green, options.green, faded(options.highlightTwice, options.opacity(separate: options.highlightTwiceOpacity)))
        set(.red, options.red, faded(options.highlightThreeTimes, options.opacity(separate: options.highlightThreeTimesOpacity)))
        set(.phraseTwice, phrase.twice, faded(phrase.highlightTwice, phrase.opacity(separate: phrase.twiceOpacity)))
        set(.phraseThreeTimes, phrase.threeTimes, faded(phrase.highlightThreeTimes, phrase.opacity(separate: phrase.threeTimesOpacity)))
        set(.phraseFourTimes, phrase.fourTimes, faded(phrase.highlightFourTimes, phrase.opacity(separate: phrase.fourTimesOpacity)))
        set(.uniqueBeginning, options.uniqueBeginning.color, options.uniqueBeginning.color)
        set(.uniqueEnding, options.effectiveUniqueEnding.color, options.effectiveUniqueEnding.color)
        textColors = text
        highlightColors = highlight
        htmlTextColors = text.map(hex)
        htmlHighlightColors = highlight.map { $0.map(Self.cssColor) }
        listColors = options.wordLists.indices.map { index in
            let (color, opacity) = options.highlightColor(ofList: index)
            return color.withAlphaComponent(CGFloat(min(max(opacity, Options.highlightOpacityRange.lowerBound), 1)))
        }
        // Word lists only highlight, so with every color off they mark nothing.
        listKeys = options.wordLists.indices.filter { options.useColors && options.wordLists[$0].enabled }.map { index in
            let keys = options.wordLists[index].keys
            return (index, keys.words, keys.phrases)
        }
    }

    enum UniqueSide { case beginning, ending }
    private func marking(_ side: UniqueSide) -> UniqueMarking { side == .beginning ? options.uniqueBeginning : options.effectiveUniqueEnding }

    /// Adds a word's count marking and its shared phrase's marking to `run`: `word` and `phrase` are the
    /// counts that apply (nil for none). Bold and italics combine; when both want a text color or an
    /// underline (double for words, thick for phrases), the higher in the priority order shows, and both
    /// highlights are kept, layered with the higher on top.
    func countMarked(_ run: Run, word: Int?, phrase: Int?) -> Run {
        let wordSlot = word.flatMap(self.wordSlot), phraseSlot = phrase.flatMap(self.phraseSlot)
        let wordStyle = word.map(countStyle) ?? .plain, phraseStyle = phrase.map(self.phraseStyle) ?? .plain
        let phraseMarking = options.phraseMarking
        // Which wins where both want the same style: by each count's place when counts are ranked separately.
        let wordItem = word.flatMap(PriorityItem.word), phraseItem = phrase.flatMap(PriorityItem.phrase)
        let wordsWin = wordItem.flatMap { w in phraseItem.map { ranks(w, above: $0) } } ?? ranks(.wordsTwice, above: .phrasesTwice)
        func pick(_ forWord: RunColor?, _ forPhrase: RunColor?) -> RunColor? {
            guard let forWord, let forPhrase else { return forWord ?? forPhrase }
            return wordsWin ? forWord : forPhrase
        }
        var result = run
        // With the master Colors switch off, only the styles below apply.
        if options.useColors, let color = pick(options.colorStyle == .text ? wordSlot : nil, phraseMarking.colorStyle == .text ? phraseSlot : nil) {
            result.color = color
        }
        if options.useColors {
            let behind = [options.colorStyle == .highlight ? wordSlot : nil, phraseMarking.colorStyle == .highlight ? phraseSlot : nil].compactMap { $0 }
            result = layered(result, adding: behind)
        }
        result.bold = run.bold || wordStyle.bold || phraseStyle.bold
        result.italic = run.italic || wordStyle.italic || phraseStyle.italic
        switch (wordStyle.underline, phraseStyle.underline) {
        case (true, true):
            if wordsWin { result.doubleUnderline = true } else { result.thickUnderline = true }
            result.underlineItem = wordsWin ? wordItem : phraseItem
        case (true, false): result.doubleUnderline = true; result.underlineItem = wordItem
        case (false, true): result.thickUnderline = true; result.underlineItem = phraseItem
        case (false, false): break
        }
        return result
    }

    /// `run` with more highlights, all of them ordered by priority: the highest becomes `background`,
    /// the rest go underneath, lowest at the bottom.
    private func layered(_ run: Run, adding slots: [RunColor]) -> Run {
        guard !slots.isEmpty else { return run }
        var result = run
        // The common case: one highlight, nothing to order.
        if run.background == nil && slots.count == 1 { result.background = slots[0]; return result }
        let all = run.backgroundsBelow + (run.background.map { [$0] } ?? []) + slots
        let ordered = all.sorted { rank($0.priorityItem ?? .lists) > rank($1.priorityItem ?? .lists) }
        result.background = ordered.last
        result.backgroundsBelow = Array(ordered.dropLast())
        return result
    }

    /// Adds a word's unique beginning/ending marking to its count marking (already on `run`). Bold and
    /// italics combine; when both want an underline (single for unique, double or thick for counts) or a
    /// text color, the higher in the priority order shows; highlights are layered by it.
    func marked(_ run: Run, unique side: UniqueSide?) -> Run {
        guard let side, marking(side).enabled else { return run }
        let unique = marking(side)
        let source: PriorityItem = side == .beginning ? .opening : .closing
        var result = run
        result.bold = run.bold || unique.bold
        result.italic = run.italic || unique.italic
        let countUnderline: PriorityItem? = run.doubleUnderline || run.thickUnderline ? run.underlineItem ?? (run.doubleUnderline ? .wordsTwice : .phrasesTwice) : nil
        if unique.underline && countUnderline.map({ ranks(source, above: $0) }) ?? true {
            result.underline = true
            result.doubleUnderline = false
            result.thickUnderline = false
        }
        if unique.colored && options.useColors {
            let slot: RunColor = side == .beginning ? .uniqueBeginning : .uniqueEnding
            if unique.colorStyle == .text {
                if run.color.priorityItem.map({ ranks(source, above: $0) }) ?? true { result.color = slot }
            } else {
                result = layered(result, adding: [slot])
            }
        }
        return result
    }

    /// A unique beginning's (or ending's) marker in its side's style, or nil when it's off.
    private func marker(_ side: UniqueSide) -> Run? {
        guard let text = marking(side).shownMarker else { return nil }
        return marked(Run(text: text), unique: side)
    }

    /// A CSS color: hex when solid, rgba() when partly transparent.
    private static func cssColor(_ color: NSColor) -> String {
        let c = color.usingColorSpace(.sRGB) ?? .black
        guard c.alphaComponent < 1 else { return hex(c) }
        return String(format: "rgba(%d,%d,%d,%.2f)", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()), c.alphaComponent)
    }

    /// What's highlighted behind a run: its word list's color, else its own highlight.
    /// The color behind a run: its highlights layered bottom to top (lower priorities, then the top one,
    /// then a word list's), each partly transparent one blending with what's under it.
    fileprivate func background(for run: Run) -> NSColor? {
        // Most runs have at most one highlight.
        if run.backgroundsBelow.isEmpty && run.list == nil { return run.background.flatMap { highlightColors[$0.rawValue] } }
        if run.backgroundsBelow.isEmpty && run.background == nil, let list = run.list { return listColors[list] }
        // Runs keep their highlights in priority order already; a word list's goes in at its own place.
        var layers = (run.backgroundsBelow + (run.background.map { [$0] } ?? [])).compactMap { slot in
            highlightColors[slot.rawValue].map { (rank: rank(slot.priorityItem ?? .lists), color: $0) }
        }
        if let list = run.list {
            let listRank = rank(.lists)
            layers.insert((listRank, listColors[list]), at: layers.firstIndex { $0.rank < listRank } ?? layers.endIndex)
        }
        return Self.layered(layers.map(\.color))
    }

    /// Colors painted one over another ("source over"), as a single color with the combined opacity.
    static func layered(_ layers: [NSColor]) -> NSColor? {
        guard layers.count > 1 else { return layers.first }
        var red = 0.0, green = 0.0, blue = 0.0, alpha = 0.0
        for layer in layers {
            let c = layer.usingColorSpace(.sRGB) ?? .black
            let a = Double(c.alphaComponent), under = alpha * (1 - a)
            let total = a + under
            guard total > 0 else { continue }
            red = (Double(c.redComponent) * a + red * under) / total
            green = (Double(c.greenComponent) * a + green * under) / total
            blue = (Double(c.blueComponent) * a + blue * under) / total
            alpha = total
        }
        return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    /// For each word of `row`, the first enabled list matching it (alone or inside a listed phrase), and
    /// whether it continues a listed phrase from the word before (so the space between is highlighted).
    func listMarks(_ row: ComparedVerse) -> (lists: [Int?], continues: [Bool]) {
        var lists = [Int?](repeating: nil, count: row.words.count), continues = [Bool](repeating: false, count: row.words.count)
        guard !listKeys.isEmpty else { return (lists, continues) }
        let keys = row.words.map(\.key)
        // Lists are applied last to first, so the first list containing a word has the final say.
        for entry in listKeys.reversed() {
            for (i, key) in keys.enumerated() where entry.words.contains(key) { lists[i] = entry.list; continues[i] = false }
            for phrase in entry.phrases where phrase.count <= keys.count {
                for start in 0...(keys.count - phrase.count) where Array(keys[start..<start + phrase.count]) == phrase {
                    for i in start..<start + phrase.count { lists[i] = entry.list; continues[i] = i > start }
                }
            }
        }
        return (lists, continues)
    }

    /// The first enabled list containing the single word `key`.
    private func list(forWord key: String) -> Int? {
        listKeys.first { $0.words.contains(key) }?.list
    }

    /// One card per verse, or with a Words side one card per word used one of the chosen numbers of times
    /// (once, twice, three times), listing every verse it occurs in. Each word's verses come from an index built in one
    /// pass, so this stays linear in the number of words.
    private static func makeFlashcards(_ comparison: Comparison, _ options: Options) -> [Flashcard] {
        let focus = options.cardFocus
        if focus.showsPhrases { return makePhraseFlashcards(comparison, counts: options.cardPhraseCounts) }
        guard focus.showsWords else {
            return comparison.shown.map { Flashcard(verseIndex: $0, verseIndices: [$0], focusWord: nil, number: $0 + 1, destination: $0) }
        }
        // Every occurrence of each word in the shown verses, in order (a verse repeats per occurrence).
        var locations = [String: [Int]]()
        for index in comparison.shown {
            for word in comparison.verses[index].words { locations[word.key, default: []].append(index) }
        }
        var cards = [Flashcard]()
        var seenWords = Set<String>()
        var destinations = Set<Int>()
        for verseIndex in comparison.shown {
            let words = comparison.verses[verseIndex].words.filter {
                options.cardWordCounts.contains(comparison.counts[$0.key, default: 0]) && seenWords.insert($0.key).inserted
            }
            for word in words {
                let verses = locations[word.key] ?? []
                let destination = verses.first { destinations.insert($0).inserted }
                cards.append(Flashcard(verseIndex: verseIndex, verseIndices: verses, focusWord: word, number: cards.count + 1, destination: destination))
            }
        }
        return cards
    }

    /// One card per shared phrase used one of the chosen numbers of times, in the order the phrases first
    /// appear, listing the shown verses containing it. Only a phrase comparison has phrases, so comparing words makes none.
    private static func makePhraseFlashcards(_ comparison: Comparison, counts: CardPhraseCounts) -> [Flashcard] {
        var cards = [Flashcard]()
        guard !comparison.wholePhrases.isEmpty else { return [] }
        var seenPhrases = Set<String>()
        var destinations = Set<Int>()
        for verseIndex in comparison.shown {
            for run in comparison.wholePhrases[verseIndex] where counts.contains(run.mark.count) {
                guard let phrase = FocusPhrase(run, in: comparison.verses[verseIndex]), seenPhrases.insert(phrase.key).inserted else { continue }
                let verses = ([verseIndex] + run.mark.others).filter { comparison.shown.contains($0) }.sorted()
                let destination = verses.first { destinations.insert($0).inserted }
                cards.append(Flashcard(verseIndex: verseIndex, verseIndices: verses, focusWord: nil, focusPhrase: phrase, number: cards.count + 1, destination: destination))
            }
        }
        return cards
    }

    func reference(_ index: Int) -> String {
        let verse = comparison.verses[index].verse
        return options.reference(for: verse)
    }

    /// A verse's heading in the Verses output: its number (when numbered) and bold reference. Always the
    /// reference, whatever the flash cards' front shows (such as shared phrases or the whole verse).
    func heading(_ index: Int) -> [Run] {
        card(.verseReference, index: index, numbered: true)
    }

    func card(_ content: CardContent, index: Int, numbered: Bool = false) -> [Run] {
        card(content, index: index, uniqueWord: nil, number: numbered ? index + 1 : nil)
    }

    func card(_ content: CardContent, flashcard: Flashcard, numbered: Bool = false) -> [Run] {
        var result = numbered && options.numberVerses ? [Run(text: "\(flashcard.number). ", bold: options.boldNumbers)] : []
        if content.showsWords, let word = flashcard.focusWord {
            result.append(contentsOf: wordRuns([word]))
            return result
        }
        if content.showsPhrases, let phrase = flashcard.focusPhrase {
            result.append(contentsOf: phraseRuns([phrase]))
            return result
        }
        for (position, index) in flashcard.verseIndices.enumerated() {
            if position > 0 { result.append(Run(text: content == .verseReference ? "\n" : "\n\n")) }
            result.append(contentsOf: card(content, index: index, uniqueWord: nil, number: nil))
        }
        return result
    }

    private func card(_ content: CardContent, index: Int, uniqueWord: Word?, number: Int?) -> [Run] {
        var result = number.map { options.numberVerses ? [Run(text: "\($0). ", bold: options.boldNumbers)] : [] } ?? []
        let row = comparison.verses[index]
        switch content {
        case .words:
            let words = uniqueWord.map { [$0] } ?? row.words.filter { options.cardWordCounts.contains(comparison.counts[$0.key, default: 0]) }
            result.append(contentsOf: wordRuns(words))
        case .sharedPhrases:
            let counts = options.cardPhraseCounts
            let phrases = (comparison.wholePhrases.isEmpty ? [] : comparison.wholePhrases[index]).filter { counts.contains($0.mark.count) }.compactMap { FocusPhrase($0, in: row) }
            result.append(contentsOf: phraseRuns(phrases))
        case .verseText:
            result.append(contentsOf: verse(index, countingWords: cardVersesCountWords))
        case .wholeVerse:
            result.append(Run(text: reference(index), bold: true))
            result.append(Run(text: " "))
            result.append(contentsOf: verse(index, countingWords: cardVersesCountWords))
        case .uniqueBeginning:
            guard row.prefix > 0, let last = row.words.prefix(row.prefix).last else { return result }
            let text = row.verse.text as NSString
            result.append(marked(Run(text: text.substring(to: NSMaxRange(last.range))), unique: .beginning))
        case .verseReference:
            result.append(Run(text: reference(index), bold: true))
        case .uniqueEnding:
            guard row.suffix > 0, let first = row.words.suffix(row.suffix).first else { return result }
            let text = row.verse.text as NSString
            result.append(marked(Run(text: text.substring(from: first.range.location)), unique: .ending))
        }
        return result
    }

    /// The bold/italic/underline for a word used `count` times (once to three times); independent of colors.
    func countStyle(_ count: Int) -> CountStyle {
        switch count {
        case 1: options.styleOnce
        case 2: options.styleTwice
        case 3: options.styleThreeTimes
        default: .plain
        }
    }
    /// The style for a shared phrase used `count` times (two to four times).
    func phraseStyle(_ count: Int) -> CountStyle {
        let phrase = options.phraseMarking
        switch count {
        case 2: return phrase.styleTwice
        case 3: return phrase.styleThreeTimes
        case 4: return phrase.styleFourTimes
        default: return .plain
        }
    }

    /// The color slot for a word used `count` times, or nil when it isn't colored (colors off, that
    /// count's color off, or four or more times).
    func wordSlot(_ count: Int) -> RunColor? {
        switch count {
        case 1: return options.colorOnce ? .blue : nil
        case 2: return options.colorTwice ? .green : nil
        case 3: return options.colorThreeTimes ? .red : nil
        default: return nil
        }
    }
    /// Shared phrases are colored when used two to four times; unshared phrases and those used five or
    /// more times are left unmarked.
    static let coloredPhraseCounts = 2...PhraseMark.mostListed
    func phraseSlot(_ count: Int) -> RunColor? {
        let phrase = options.phraseMarking
        switch count {
        case 2: return phrase.colorTwice ? .phraseTwice : nil
        case 3: return phrase.colorThreeTimes ? .phraseThreeTimes : nil
        case 4: return phrase.colorFourTimes ? .phraseFourTimes : nil
        default: return nil
        }
    }
    /// A word count's color slot, or black (used as a text color or a highlight, per `colorStyle`).
    func countColor(_ count: Int) -> RunColor { wordSlot(count) ?? .black }
    func phraseColor(_ count: Int) -> RunColor { phraseSlot(count) ?? .black }

    /// A count marker in its marking's text color (black when that marking highlights instead, or with
    /// every color off).
    private func countMarker(_ count: Int, slot: RunColor?, style: ColorStyle) -> Run {
        Run(text: String(count), color: options.useColors && style == .text ? slot ?? .black : .black, superscripted: true)
    }
    private func wordMarker(_ count: Int) -> Run { countMarker(count, slot: wordSlot(count), style: options.colorStyle) }
    private func phraseMarker(_ count: Int) -> Run { countMarker(count, slot: phraseSlot(count), style: options.phraseMarking.colorStyle) }

    /// Words on their own, each marked by its count; plain when Repeated words marking is off (a Words
    /// side still finds the words, but doesn't style them; word-list highlights still show).
    private func wordRuns(_ words: [Word]) -> [Run] {
        var result = [Run]()
        for (position, word) in words.enumerated() {
            if position > 0 { result.append(Run(text: " ")) }
            // Word lists have their own switches, so their highlight stays.
            guard options.markWords else { result.append(Run(text: word.text, list: list(forWord: word.key))); continue }
            let count = comparison.counts[word.key, default: 0]
            result.append(countMarked(Run(text: word.text, list: list(forWord: word.key)), word: count, phrase: nil))
            if options.countMarkers { result.append(wordMarker(count)) }
        }
        return result
    }
    /// Phrases on their own, one per line, marked as shared phrases; plain when Shared phrases marking is
    /// off (a phrase side still finds the phrases, but doesn't style them).
    private func phraseRuns(_ phrases: [FocusPhrase]) -> [Run] {
        var result = [Run]()
        for (position, phrase) in phrases.enumerated() {
            if position > 0 { result.append(Run(text: "\n")) }
            guard options.markPhrases else { result.append(Run(text: phrase.text)); continue }
            result.append(countMarked(Run(text: phrase.text), word: nil, phrase: phrase.count))
            if options.phraseMarking.countMarkers { result.append(phraseMarker(phrase.count)) }
        }
        return result
    }
    /// Whether verses on flash cards leave out the phrase marking (see FlashcardVerseColoring).
    private var cardVersesCountWords: Bool { options.flashcardVerseColoring == .words }

    /// A verse, marked: each word by how often it occurs (when words are marked) and by the shared phrase
    /// it's in (when the comparison has phrases, unless `countingWords`), combined by the priorities,
    /// then its unique beginning and ending, markers and cross-references.
    func verse(_ index: Int, countingWords: Bool = false) -> [Run] {
        let row = comparison.verses[index], text = row.verse.text as NSString
        // Words before `beginning` are the unique beginning, from `ending` on the unique ending (when each
        // is on). Markers go after the beginning and before the ending.
        let beginning = options.uniqueBeginning.enabled ? row.prefix : 0
        let ending = options.uniqueEnding.enabled ? row.words.count - row.suffix : row.words.count
        func side(_ i: Int) -> UniqueSide? { i < beginning ? .beginning : i >= ending ? .ending : nil }
        var markers = [Int: [Run]]()
        if options.uniqueBeginning.enabled, let mark = marker(.beginning) { markers[row.prefix, default: []].append(mark) }
        if options.uniqueEnding.enabled, let mark = marker(.ending) { markers[row.words.count - row.suffix, default: []].append(mark) }
        var result = [Run](), previous = 0
        // Inside a shared phrase, the spaces take the phrase's highlight and underline, so it reads as one band.
        var continuingPhrase: Int? = nil
        let listed = listMarks(row)
        let phrase = options.phraseMarking
        // Each word's shared phrase: its most preferred one whose color is on, so switching a color off
        // falls back to another shared phrase rather than leaving the word unmarked.
        let phraseMarks: [PhraseMark]? = !options.markPhrases || comparison.phraseCandidates.isEmpty || countingWords ? nil : comparison.phraseCandidates[index].map { candidates in
            candidates.first { phraseSlot($0.count) != nil } ?? candidates.first ?? .unshared
        }
        // With references at the end of the verse: each word or phrase's other verses, gathered in order.
        var gathered = [(label: String, targets: [Int])]()
        // Where the current run of words sharing a phrase mark began, to name the phrase in gathered references.
        var phraseStart = 0
        for (i, word) in row.words.enumerated() {
            if let marks = phraseMarks, i > 0, marks[i - 1] != marks[i] { phraseStart = i }
            var gap = text.substring(with: NSRange(location: previous, length: word.range.location - previous))
            if let marks = markers[i] {
                while gap.last?.isWhitespace == true { gap.removeLast() }
                result.append(Run(text: gap))
                for mark in marks { result.append(mark); result.append(Run(text: " ")) }
            } else {
                // A space inside a unique beginning or ending is marked with it, so underlines and highlights run on.
                let within = i > 0 && side(i - 1) != nil && side(i - 1) == side(i) ? side(i) : nil
                var gapRun = countMarked(Run(text: gap, list: listed.continues[i] ? listed.lists[i] : nil), word: nil, phrase: continuingPhrase)
                gapRun.color = .black
                result.append(marked(gapRun, unique: within))
            }
            let wordCount = comparison.counts[word.key, default: 0]
            let wordCounted = options.markWords && (1...3).contains(wordCount)
            let mark = phraseMarks?[i]
            let phraseCounted = mark.map { Self.coloredPhraseCounts.contains($0.count) } ?? false
            // A phrase's marker and references come once, after the last word of each run sharing its mark.
            let endsRun = phraseMarks.map { i + 1 == $0.count || $0[i + 1] != $0[i] } ?? true
            let counted = countMarked(Run(text: word.text, list: listed.lists[i]), word: wordCounted ? wordCount : nil, phrase: phraseCounted ? mark?.count : nil)
            result.append(marked(counted, unique: side(i)))
            continuingPhrase = phraseCounted && !endsRun ? mark?.count : nil

            // Count markers repeat the colors' meaning as numbers, for color-blind readers and black-and-white
            // printing; where a word and its phrase would both add one, the priority picks.
            let wordMarker = wordCounted && options.countMarkers ? self.wordMarker(wordCount) : nil
            let phraseMarker = phraseCounted && endsRun && phrase.countMarkers ? mark.map { self.phraseMarker($0.count) } : nil
            let wordItem = PriorityItem.word(wordCount), phraseItem = mark.flatMap { PriorityItem.phrase($0.count) }
            if let shown = choose(wordMarker, phraseMarker, wordItem, phraseItem) { result.append(shown) }

            // Counts that would be colored only lack a color here when it's switched off.
            let wordReferences = wordCounted && options.showWordReferences && (2...3).contains(wordCount)
                && !(options.referencesOnlyForColoredWords && wordSlot(wordCount) == nil)
                ? comparison.references[word.key, default: []].filter { $0 != index } : nil
            let phraseReferences = phraseCounted && endsRun && phrase.showReferences
                && !(phrase.referencesOnlyForColored && mark.flatMap { phraseSlot($0.count) } == nil)
                ? mark?.others : nil
            let phraseText = text.substring(with: NSRange(location: row.words[phraseStart].range.location,
                                                          length: NSMaxRange(word.range) - row.words[phraseStart].range.location))
            if let other = choose(wordReferences.flatMap { $0.isEmpty ? nil : (word.text, $0) },
                                  phraseReferences.flatMap { $0.isEmpty ? nil : (phraseText, $0) }, wordItem, phraseItem) {
                if options.referencePlacement == .endOfVerse {
                    gathered.append((other.0, other.1))
                } else {
                    result.append(Run(text: "[", subscripted: true))
                    result.append(contentsOf: referenceRuns(other.1, from: index))
                    result.append(Run(text: "]", subscripted: true))
                }
            }
            previous = NSMaxRange(word.range)
        }
        result.append(Run(text: text.substring(from: previous)))
        for mark in markers[row.words.count] ?? [] { result.append(mark) }
        if !gathered.isEmpty {
            // "[Lord: Psalm 8:1, Psalm 8:9; are they: Psalm 19:10]", after the verse.
            result.append(Run(text: " [", subscripted: true))
            for (j, entry) in gathered.enumerated() {
                if j > 0 { result.append(Run(text: "; ", subscripted: true)) }
                result.append(Run(text: entry.label + ": ", italic: true, subscripted: true))
                result.append(contentsOf: referenceRuns(entry.targets, from: index))
            }
            result.append(Run(text: "]", subscripted: true))
        }
        return result
    }

    /// The other verses `targets` as gray references, seen from verse `index`, separated by commas.
    private func referenceRuns(_ targets: [Int], from index: Int) -> [Run] {
        var result = [Run]()
        for (j, target) in targets.enumerated() {
            if j > 0 { result.append(Run(text: ", ", subscripted: true)) }
            let direction = options.directions ? (target < index ? "< " : "> ") : ""
            // Verses beyond the output limit aren't in the document, so they're named but not linked.
            result.append(Run(text: direction + reference(target), color: .darkGray, subscripted: true, target: comparison.shown.contains(target) ? target : nil))
        }
        return result
    }

    /// Of a word's and its phrase's marker (or references) at the same spot, the one the priority picks.
    /// The word's or the phrase's marker or references, where both have one: the higher-ranked count's.
    private func choose<T>(_ forWord: T?, _ forPhrase: T?, _ wordItem: PriorityItem?, _ phraseItem: PriorityItem?) -> T? {
        guard let forWord, let forPhrase else { return forWord ?? forPhrase }
        let wordsWin = wordItem.flatMap { w in phraseItem.map { ranks(w, above: $0) } } ?? ranks(.wordsTwice, above: .phrasesTwice)
        return wordsWin ? forWord : forPhrase
    }
    /// A verse as written in the Verses output: its heading and marked text, with look-alike runs joined.
    func full(_ index: Int) -> [Run] {
        let make = { Run.merged(heading(index) + [Run(text: " ")] + verse(index)) }
        guard let markingCache else { return make() }
        return markingCache.cache.runs(index, generation: markingCache.generation, make: make)
    }
    /// Marks a long list's verses on all processor cores ahead of a render, which then reads them from
    /// the marking cache in order: laying out and drawing go verse by verse, marking doesn't have to.
    func prepareMarking() {
        guard markingCache != nil, outputVerses.count >= 64, !Task.isCancelled else { return }
        let verses = Array(outputVerses)
        DispatchQueue.concurrentPerform(iterations: verses.count) { _ = full(verses[$0]) }
    }
    /// Whether the concordance lists shared phrases: when the comparison has them and they're chosen.
    /// The phrases are found for the index when it lists them, whether or not phrases are marked in the verses.
    var concordanceListsPhrases: Bool { comparison.unit != .words && options.concordanceOfPhrases }
    func concordance() -> Concordance {
        var concordance = Concordance(comparison, phrases: concordanceListsPhrases)
        concordance.filter(options.concordanceFilter)
        return concordance
    }

    /// Whether exports start with the key: when word or phrase count markers are on (for what's marked).
    var showsLegend: Bool {
        (options.markWords && options.countMarkers) || (options.markPhrases && !comparison.phraseCandidates.isEmpty && options.phraseMarking.countMarkers)
    }
    /// Explains the count markers. Shown above HTML, RTF and normal PDF exports when markers are on,
    /// but not on flash cards or Anki cards, where it would break the one-verse-per-card layout.
    func legend() -> [Run] {
        var runs = [Run]()
        func sample(_ label: String, word: Int? = nil, phrase: Int? = nil) -> [Run] {
            let marker = word.map(wordMarker) ?? phrase.map(phraseMarker)
            return [countMarked(Run(text: label), word: word, phrase: phrase)] + (marker.map { [$0] } ?? [])
        }
        if options.markWords && options.countMarkers {
            runs += [Run(text: "Key: ")] + sample("once", word: 1) + [Run(text: " · ")] + sample("twice", word: 2)
                + [Run(text: " · ")] + sample("three times", word: 3)
                + [Run(text: options.useColors && (options.colorOnce || options.colorTwice || options.colorThreeTimes) ? " · four or more times: black, unmarked" : " · four or more times: unmarked")]
        }
        if options.markPhrases && !comparison.phraseCandidates.isEmpty && options.phraseMarking.countMarkers {
            if !runs.isEmpty { runs.append(Run(text: " — ")) }
            runs += [Run(text: "Shared phrases: ")] + sample("twice", phrase: 2) + [Run(text: " · ")] + sample("three times", phrase: 3)
                + [Run(text: " · ")] + sample("four times", phrase: 4) + [Run(text: " · unshared or five or more times: unmarked")]
        }
        return runs
    }
    // MARK: Title page

    /// The title page's (or title card's) title.
    var title: String {
        let typed = options.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? Options.defaultTitle : typed
    }

    /// What the output covers, under the title: "288 verses: Psalm 3:1–4; Psalm 5:1–12; …", with runs of
    /// consecutive verses as ranges and a long list cut short.
    func titleSummary() -> String {
        let shown = Array(outputVerses)
        var ranges = [String]()
        var start = 0
        for (position, index) in shown.enumerated() {
            let verse = comparison.verses[index].verse
            let next = position + 1 < shown.count ? comparison.verses[shown[position + 1]].verse : nil
            // A range ends where the next verse isn't the following verse of the same chapter.
            guard next.map({ $0.book != verse.book || $0.chapter != verse.chapter || $0.number != verse.number + 1 }) ?? true else { continue }
            let first = shown[start]
            ranges.append(first == index ? reference(index) : "\(reference(first))–\(verse.number)")
            start = position + 1
        }
        let listed = 12
        let more = ranges.count > listed ? "; and \(ranges.count - listed) more" : ""
        return "\(shown.count) \(shown.count == 1 ? "verse" : "verses"): " + ranges.prefix(listed).joined(separator: "; ") + more
    }

    /// The key on the title page: a line for each kind of marking in use, each sample marked as the verses
    /// are, with what it means. Unlike `legend()`, it's there whether or not count numbers are on.
    func keyLines() -> [[Run]] {
        var lines = [[Run]]()
        func sample(_ label: String, word: Int? = nil, phrase: Int? = nil) -> [Run] {
            let marker = word.flatMap { options.countMarkers ? wordMarker($0) : nil } ?? phrase.flatMap { options.phraseMarking.countMarkers ? phraseMarker($0) : nil }
            return [countMarked(Run(text: label), word: word, phrase: phrase)] + (marker.map { [$0] } ?? [])
        }
        let separator = Run(text: " · ")
        if options.markWords {
            lines.append([Run(text: "Words used ")] + sample("once", word: 1) + [separator] + sample("twice", word: 2) + [separator]
                         + sample("three times", word: 3) + [Run(text: " in the whole list. Words used more often are left unmarked.")])
        }
        if options.markPhrases && !comparison.phraseCandidates.isEmpty {
            lines.append([Run(text: "Shared phrases used ")] + sample("twice", phrase: 2) + [separator] + sample("three times", phrase: 3) + [separator]
                         + sample("four times", phrase: 4) + [Run(text: " in the list.")])
        }
        if options.uniqueBeginning.enabled {
            lines.append([marked(Run(text: "Opening words"), unique: .beginning)] + (marker(.beginning).map { [Run(text: " "), $0] } ?? [])
                         + [Run(text: " begin a verse in a way no other verse in the list does.")])
        }
        if options.uniqueEnding.enabled {
            lines.append((marker(.ending).map { [$0, Run(text: " ")] } ?? []) + [marked(Run(text: "Closing words"), unique: .ending)]
                         + [Run(text: " end a verse in a way no other verse in the list does.")])
        }
        let p = options.phraseMarking
        let wordReferences = options.markWords && options.showWordReferences
        let phraseReferences = options.markPhrases && !comparison.phraseCandidates.isEmpty && p.showReferences
        if wordReferences || phraseReferences {
            // A verse of the list as the example, as the key above the preview does.
            let example = comparison.verses.count > 1 ? 1 : 0
            let what = wordReferences && phraseReferences ? "word or phrase" : wordReferences ? "word" : "phrase"
            var line: [Run]
            if options.referencePlacement == .endOfVerse {
                line = [Run(text: "verse. "), Run(text: "[\(what): ", subscripted: true), Run(text: reference(example), color: .darkGray, subscripted: true), Run(text: "]", subscripted: true),
                        Run(text: " After each verse, the other verses each marked \(what) is in.")]
            } else {
                line = [Run(text: what), Run(text: "[", subscripted: true), Run(text: reference(example), color: .darkGray, subscripted: true), Run(text: "]", subscripted: true),
                        Run(text: " The other verses a marked \(what) is in.")]
            }
            if options.directions { line.append(Run(text: " “<” is earlier in the list, “>” later.")) }
            lines.append(line)
        }
        for entry in listKeys {
            lines.append([Run(text: options.wordLists[entry.list].name, list: entry.list), Run(text: ": words from this list.")])
        }
        if lines.isEmpty { lines.append([Run(text: "Nothing is marked.")]) }
        return lines
    }

    /// The title card of flash cards: the title and what's covered on the front, the key on the back.
    func titleCard() -> (front: [Run], back: [Run]) {
        let front = [Run(text: title, bold: true), Run(text: "\n"), Run(text: titleSummary(), color: .darkGray)]
        var back = [Run(text: "Key", bold: true)]
        for line in keyLines() { back.append(Run(text: "\n")); back.append(contentsOf: line) }
        return (front, back)
    }

    /// The title page of the HTML output: the title, what's covered and the key, then a page break when printed.
    private func titlePageHTML() -> String {
        "<section class=\"title-page\"><h1>\(escapeHTML(title))</h1><p class=\"summary\">\(escapeHTML(titleSummary()))</p><h2>Key</h2>"
            + keyLines().map { "<p>\(htmlRuns($0, links: false))</p>" }.joined() + "</section>"
    }

    /// With `verseData` (and no links), a run naming another verse carries it as `data-verse`, which the
    /// app's preview uses to open that verse; in a saved file it's inert.
    func htmlRuns(_ runs: [Run], links: Bool, verseData: Bool = false) -> String {
        runs.map { run in
            var value = escapeHTML(run.text)
            if run.bold { value = "<strong>\(value)</strong>" }
            if run.italic { value = "<em>\(value)</em>" }
            if run.doubleUnderline { value = "<span style=\"text-decoration:underline double\">\(value)</span>" }
            if run.thickUnderline { value = "<span style=\"text-decoration:underline;text-decoration-thickness:0.14em\">\(value)</span>" }
            if run.underline { value = "<u>\(value)</u>" }
            let css = run.backgroundsBelow.isEmpty && run.list == nil ? run.background.flatMap { htmlHighlightColors[$0.rawValue] } : background(for: run).map(Self.cssColor)
            // The page's text is black already, so plain text needs no styling of its own.
            if run.color != .black || css != nil {
                let background = css.map { ";background-color:\($0)" } ?? ""
                value = "<span style=\"color:\(htmlTextColors[run.color.rawValue])\(background)\">\(value)</span>"
            }
            if links, let target = run.target { value = "<a href=\"#verse-\(target)\">\(value)</a>" }
            else if verseData, let target = run.target { value = "<span data-verse=\"\(target)\">\(value)</span>" }
            if run.subscripted { value = "<sub>\(value)</sub>" }
            if run.superscripted { value = "<sup>\(value)</sup>" }
            return value
        }.joined()
    }
    func html() -> Data {
        // Rendering stops early once its preview is superseded (the cancelled result is thrown away).
        var body = outputVerses.lazy.prefix { _ in !Task.isCancelled }
            .map { "<p id=\"verse-\($0)\">\(self.htmlRuns(self.full($0), links: self.options.htmlLinks))</p>" }.joined(separator: "\n")
        // The title page has the whole key, so the count-number key isn't repeated under it.
        if options.titlePage {
            body = titlePageHTML() + "\n" + body
        } else if showsLegend {
            body = "<p class=\"legend\">\(htmlRuns(legend(), links: false))</p>\n" + body
        }
        return Data("""
        <!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>\(escapeHTML(title))</title><style>
        body{font-family:Georgia,serif;font-size:\(options.htmlSize)pt;line-height:1.65;max-width:60em;margin:2em auto;padding:0 1em;color:black;background:white}sub,sup{font-size:58%}sup{line-height:0}.legend{font-size:85%}a{color:inherit}p{margin:0 0 1em}p:target{outline:2px solid #9bbbaa}.title-page{margin-bottom:2.5em;padding-bottom:1.5em;border-bottom:1px solid #ccc;break-after:page;page-break-after:always}.title-page h1{font-size:2em;margin:0 0 .3em}.title-page h2{font-size:1.15em;margin:1.4em 0 .5em}.summary{color:#555} @media print{body{margin:0;max-width:none}.title-page{border:none}}
        </style></head><body>\(body)</body></html>
        """.utf8)
    }
    func rtf() -> Data {
        func escape(_ text: String) -> String {
            var out = ""
            out.reserveCapacity(text.utf16.count)
            for unit in text.utf16 {
                switch unit {
                case 92: out += "\\\\"
                case 123: out += "\\{"
                case 125: out += "\\}"
                case 10: out += "\\line "
                case 0...127: out.unicodeScalars.append(UnicodeScalar(UInt8(unit)))
                default: out += "\\u\(Int16(bitPattern: unit))?"
                }
            }
            return out
        }
        // The color table holds the text colors, then each highlight color as it's first used (numbered
        // from 1, after the table's leading "auto" entry); overlapping highlights are one layered color.
        // RTF has no transparency, so a partly transparent highlight is blended with white instead, which
        // looks the same on a white page.
        func onWhite(_ color: NSColor) -> NSColor {
            let c = color.usingColorSpace(.sRGB) ?? .black, a = c.alphaComponent
            return NSColor(srgbRed: c.redComponent * a + 1 - a, green: c.greenComponent * a + 1 - a, blue: c.blueComponent * a + 1 - a, alpha: 1)
        }
        func entry(_ color: NSColor) -> String {
            let c = color.usingColorSpace(.sRGB) ?? .black
            return "\\red\(Int((c.redComponent * 255).rounded()))\\green\(Int((c.greenComponent * 255).rounded()))\\blue\(Int((c.blueComponent * 255).rounded()));"
        }
        var table = textColors.map(entry)
        var shadeIndex = [String: Int]()
        func shade(_ color: NSColor) -> Int {
            let key = entry(onWhite(color))
            if let index = shadeIndex[key] { return index }
            table.append(key)
            shadeIndex[key] = table.count
            return table.count
        }
        var result = ""
        func append(_ runs: [Run]) {
            for run in runs {
                let color = run.color.rawValue + 1
                var value = escape(run.text)
                if options.rtfLinks, let target = run.target { value = "{\\field{\\*\\fldinst HYPERLINK \\\\l \"verse\(target)\"}{\\fldrslt \(value)}}" }
                let script = run.subscripted ? "\\sub" : run.superscripted ? "\\super" : ""
                // \cb is the background TextEdit and Cocoa read; \chcbpat is the shading Word reads.
                let shading = background(for: run).map(shade).map { "\\cb\($0)\\chcbpat\($0)" } ?? ""
                result += "{\\f0\\fs\(Int((options.rtfSize * (run.small ? 0.58 : 1) * 2).rounded()))\\cf\(color)\(shading)\(run.bold ? "\\b" : "")\(run.italic ? "\\i" : "")\(run.doubleUnderline ? "\\uldb" : run.thickUnderline ? "\\ulth" : run.underline ? "\\ul" : "")\(script) \(value)}"
            }
        }
        if options.titlePage {
            // The title, larger; what's covered, in gray; the key; then a page break before the verses.
            result += "\\pard\\sa240 {\\f0\\fs\(Int((options.rtfSize * 3.6).rounded()))\\b \(escape(title))}\\par\n"
            result += "\\pard\\sa360 "
            append([Run(text: titleSummary(), color: .darkGray)])
            result += "\\par\n\\pard\\sa120 "
            append([Run(text: "Key", bold: true)])
            result += "\\par\n"
            for line in keyLines() {
                result += "\\pard\\sa120 "
                append(line)
                result += "\\par\n"
            }
            result += "\\page\n"
        } else if showsLegend {
            result += "\\pard\\sa180 "
            append(legend())
            result += "\\par\n"
        }
        for index in outputVerses where !Task.isCancelled {
            result += "\\pard\\sa180 {\\*\\bkmkstart verse\(index)}{\\*\\bkmkend verse\(index)}"
            append(full(index))
            result += "\\par\n"
        }
        let header = "{\\rtf1\\ansi\\deff0{\\fonttbl{\\f0 Georgia;}}{\\colortbl;\(table.joined())}\\uc1\n"
        return Data((header + result + "}").utf8)
    }
    /// The eight fonts a render can need (regular, bold, italic, bold italic; each full size and small),
    /// indexed by `Run.fontIndex`, so name lookups happen once per render rather than per run.
    /// `family` is a font family name (PDFs use `Options.pdfFont`); one that isn't installed falls back
    /// to Times New Roman, then the system font. A family without a bold or italic face uses its regular one.
    fileprivate func fonts(size: Double, family: String = Options.defaultPDFFont) -> [NSFont] {
        let manager = NSFontManager.shared
        let family = InstalledFontCatalog.familySet.contains(family) ? family : Options.defaultPDFFont
        return (0..<8).map { index in
            let italic = index & 4 != 0, bold = index & 2 != 0, small = index & 1 != 0
            let actual = CGFloat(size * (small ? 0.58 : 1))
            let traits: NSFontTraitMask = [bold ? .boldFontMask : [], italic ? .italicFontMask : []]
            if let font = manager.font(withFamily: family, traits: traits, weight: 5, size: actual) { return font }
            let regular = manager.font(withFamily: family, traits: [], weight: 5, size: actual)
                ?? NSFont.systemFont(ofSize: actual, weight: bold ? .bold : .regular)
            return manager.convert(regular, toHaveTrait: traits)
        }
    }
    fileprivate func attributes(_ run: Run, size: Double, fonts: [NSFont]) -> [NSAttributedString.Key: Any] {
        var attrs: [NSAttributedString.Key: Any] = [.font: fonts[run.fontIndex], .foregroundColor: textColors[run.color.rawValue]]
        if let highlight = background(for: run) { attrs[.backgroundColor] = highlight }
        if run.doubleUnderline { attrs[.underlineStyle] = NSUnderlineStyle.double.rawValue }
        else if run.thickUnderline { attrs[.underlineStyle] = NSUnderlineStyle.thick.rawValue }
        else if run.underline { attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if run.subscripted { attrs[.baselineOffset] = -size / 4 }
        if run.superscripted { attrs[.baselineOffset] = size / 3 }
        return attrs
    }
    func attributed(_ runs: [Run], size: Double, links: Bool = false) -> NSAttributedString {
        attributed(runs, size: size, fonts: fonts(size: size), links: links)
    }
    /// With `links`, a run listing another verse links to it ("verse:N"), for the on-screen previews.
    private func attributed(_ runs: [Run], size: Double, fonts: [NSFont], links: Bool = false) -> NSAttributedString {
        let result = NSMutableAttributedString(string: "")
        for run in runs {
            var attributes = attributes(run, size: size, fonts: fonts)
            if links, let target = run.target, let url = URL(string: "verse:\(target)") { attributes[.link] = url }
            result.append(NSAttributedString(string: run.text, attributes: attributes))
        }
        return result
    }
    /// The verses as styled text: the RTF preview, and the HTML preview's styled-text mode (at the HTML size).
    func preview(size: Double? = nil) -> NSAttributedString {
        let size = size ?? options.rtfSize
        let output = NSMutableAttributedString(string: "")
        let fonts = fonts(size: size)
        if options.titlePage {
            output.append(attributed([Run(text: title, bold: true)], size: size * 1.8, fonts: self.fonts(size: size * 1.8)))
            output.append(NSAttributedString(string: "\n"))
            output.append(attributed([Run(text: titleSummary(), color: .darkGray)], size: size, fonts: fonts))
            output.append(NSAttributedString(string: "\n\n"))
            output.append(attributed([Run(text: "Key", bold: true)], size: size, fonts: fonts))
            for line in keyLines() {
                output.append(NSAttributedString(string: "\n"))
                output.append(attributed(line, size: size, fonts: fonts))
            }
            // On screen the verses follow after a rule, where printing would start a new page.
            output.append(NSAttributedString(string: "\n\n\u{2014}\u{2014}\u{2014}\n\n", attributes: [.font: fonts[0], .foregroundColor: NSColor.gray]))
        } else if showsLegend {
            output.append(attributed(legend(), size: size, fonts: fonts))
            output.append(NSAttributedString(string: "\n\n"))
        }
        for i in outputVerses where !Task.isCancelled {
            // Each verse's heading is marked, so Go to Verse and the links can find it.
            let start = output.length
            output.append(attributed(full(i), size: size, fonts: fonts, links: true))
            let headingLength = heading(i).reduce(0) { $0 + $1.text.utf16.count }
            output.addAttribute(.verseAnchor, value: i, range: NSRange(location: start, length: min(max(headingLength, 1), output.length - start)))
            output.append(NSAttributedString(string: "\n\n"))
        }
        return output
    }
    struct PDFResult { let data: Data; let overflowing: [String]; var anchors = [Int: PDFAnchor]() }
    /// What goes on which page; PDFRenderer does the measuring, line breaking, fitting and drawing.
    func pdf() throws -> PDFResult {
        let renderer = try PDFRenderer(self)
        defer { renderer.close() }
        // The verses start on a new page after a title page.
        var newPageForVerses = false
        if options.titlePage {
            if options.flashcards {
                // A card of its own, scaled to fit the card like any other.
                let card = titleCard()
                try renderer.draw(card.front, reference: "The title card", destination: nil, forcePage: true, pointSize: options.pdfFrontSize, scaleToFit: true)
                try renderer.draw(card.back, reference: "The title card's key", destination: nil, forcePage: true, pointSize: options.pdfBackSize, scaleToFit: true, side: .back)
            } else {
                let size = options.pdfSize
                try renderer.draw([Run(text: title, bold: true)], reference: "The title", destination: nil, forcePage: false, pointSize: min(576, size * 1.8), spacingAfter: CGFloat(size) * 0.5)
                try renderer.draw([Run(text: titleSummary(), color: .darkGray)], reference: "The title page's list of verses", destination: nil, forcePage: false, pointSize: size, spacingAfter: CGFloat(size) * 1.5)
                try renderer.draw([Run(text: "Key", bold: true)], reference: "The key's heading", destination: nil, forcePage: false, pointSize: size, spacingAfter: CGFloat(size) * 0.4)
                for line in keyLines() {
                    try renderer.draw(line, reference: "The key", destination: nil, forcePage: false, pointSize: size, spacingAfter: CGFloat(size) * 0.5)
                }
                newPageForVerses = true
            }
        } else if showsLegend && !options.flashcards {
            // Flash cards keep strict front/back page pairs, so the count-number key only appears on normal pages.
            try renderer.draw(legend(), reference: "The count-marker key", destination: nil, forcePage: false, pointSize: options.pdfSize)
        }
        if options.flashcards {
            for flashcard in flashcards.prefix(verseLimit ?? .max) where !Task.isCancelled {
                let reference = reference(flashcard.verseIndex)
                try renderer.draw(card(options.cardFrontContent, flashcard: flashcard, numbered: true), reference: reference, destination: nil, forcePage: true, pointSize: options.pdfFrontSize, scaleToFit: options.flashcardScaling.scalesFront)
                try renderer.draw(card(options.cardBackContent, flashcard: flashcard), reference: reference, destination: flashcard.destination, forcePage: true, pointSize: options.pdfBackSize, scaleToFit: options.flashcardScaling.scalesBack, side: .back)
            }
        } else {
            for index in outputVerses where !Task.isCancelled {
                let reference = reference(index)
                try renderer.draw(full(index), reference: reference, destination: index, forcePage: newPageForVerses, pointSize: options.pdfSize)
                newPageForVerses = false
            }
        }
        renderer.close()
        return PDFResult(data: renderer.data as Data, overflowing: renderer.overflow, anchors: renderer.anchors)
    }

    /// The concordance as a PDF, using the PDF page size and text size. It's a running list, so flash-card
    /// layout never applies and long reference lists simply continue onto the next page.
    func concordancePDF() throws -> Data {
        var settings = options
        settings.flashcards = false
        settings.allowBreaks = true
        settings.pdfLinks = false
        var documents = Documents(comparison: comparison, options: settings)
        documents.backgroundStore = backgroundStore
        let concordance = concordance()
        let size = settings.pdfSize
        let renderer = try PDFRenderer(documents)
        defer { renderer.close() }
        try renderer.draw([Run(text: concordance.title, bold: true)], reference: "The concordance title", destination: nil, forcePage: false, pointSize: min(576, size * 1.8))
        try renderer.draw([Run(text: concordance.summary, color: .darkGray)], reference: "The concordance summary", destination: nil, forcePage: false, pointSize: size)
        // Entries are single lines, so they sit closer together than verse paragraphs; a heading keeps
        // room for its first entry below it.
        let entryHeight = CGFloat(size * 1.25 + 2)
        for section in concordance.sections where !Task.isCancelled {
            try renderer.draw([Run(text: section.title, bold: true)], reference: "The “\(section.title)” heading", destination: nil, forcePage: false, pointSize: min(576, size * 1.4), spacingAfter: CGFloat(size) * 0.3, keepWithNext: entryHeight)
            for entry in section.entries {
                try renderer.draw(documents.concordanceRuns(entry), reference: "The concordance entry “\(entry.word)”", destination: nil, forcePage: false, pointSize: size, spacingAfter: CGFloat(size) * 0.25)
            }
        }
        renderer.close()
        return renderer.data as Data
    }
}

/// Draws styled runs into a PDF: splits and measures words, breaks lines, fits flash-card text, and
/// moves to new pages as needed. One renderer produces one PDF.
/// A text outline's soft edge, drawn as shapes: rings of fading color, each the letters' own outline drawn
/// wider. How strong they build up to next to the solid outline (60%), how far they reach for each point
/// of softness (half, as far as a blur of that softness visibly reaches), and the most rings drawn.
enum SoftnessRings {
    static let buildUp: CGFloat = 0.6, reach: CGFloat = 0.5, maximum = 128
    /// How many rings a softness takes at a resolution (rings per point of reach): more the softer the
    /// edge, from 2 up to `maximum`. The default resolution, 2.5, puts them 0.4 pt apart, too close to see.
    static func count(_ softness: CGFloat, resolution: CGFloat = CGFloat(Options.defaultSoftnessResolution)) -> Int {
        let resolution = min(max(resolution, Options.outlineSoftnessResolutionRange.lowerBound), Options.outlineSoftnessResolutionRange.upperBound)
        return min(maximum, max(2, Int((softness * reach * resolution).rounded(.up))))
    }
}

private final class PDFRenderer {
    /// One word or space: its run (color, links), its text attributes, and its measured width. Lines
    /// are drawn whole from their parts, so a part needs no CoreText line of its own.
    struct Part { let run: Run; let attributes: [NSAttributedString.Key: Any]; let width: CGFloat }
    /// Consecutive word parts (or consecutive spaces), which are kept together when breaking lines.
    struct Group { var parts: [Part]; var space: Bool; var width: CGFloat }

    private let documents: Documents
    private var options: Options { documents.options }
    private let size: CGSize, margin: CGFloat, available: CGFloat
    private let context: CGContext
    let data = NSMutableData()
    private(set) var overflow = [String]()
    /// Where each verse (or its flash card) starts, for jumping to it in the preview: its first appearance.
    private(set) var anchors = [Int: PDFAnchor]()
    private var pageCount = 0
    /// Top of the free space on the current page.
    private var top: CGFloat = 0
    private var pageOpen = false, closed = false
    /// Flash cards alternate front and back pages, which can have different backgrounds.
    enum Side { case front, back }
    private let frontBackground: PageBackground?, backBackground: PageBackground?
    /// The text outline, when the option is on: a border of the outline color around every letter, so
    /// the text stands on its own color over any background. `spread` is the border's extra thickness in
    /// points, `blur` softens its edge, and `colors` (solid; `opacity` applies to the whole outline) is
    /// indexed like the text colors, since each text color can get its own outline color.
    /// Each side's outline: flash-card backs can have their own (or none); every other page is a front.
    private typealias Outline = (spread: CGFloat, blur: CGFloat, opacity: CGFloat, colors: [CGColor], rings: Int)
    private let frontOutline: Outline?, backOutline: Outline?

    init(_ documents: Documents) throws {
        let options = documents.options, size = options.pageSize
        let requestedSizes = options.flashcards ? [options.pdfFrontSize, options.pdfBackSize] : [options.pdfSize]
        guard size.width.isFinite, size.height.isFinite, (144...1728).contains(size.width), (144...1728).contains(size.height), requestedSizes.allSatisfy({ $0.isFinite && (6...576).contains($0) }) else { throw AppFailure("Use page dimensions from 2 to 24 inches and text sizes from 6 to 576 points.") }
        // Loaded once here, so each image is embedded in the PDF once however many pages show it.
        func background(_ name: String?) throws -> PageBackground? {
            guard let name else { return nil }
            guard let url = documents.backgroundStore.url(for: name) else { throw AppFailure("A background image setting is damaged. Choose the image again.") }
            guard FileManager.default.fileExists(atPath: url.path) else { throw AppFailure("The background image “\(url.lastPathComponent)” is missing. Choose it again.") }
            return try PageBackground(contentsOf: url)
        }
        frontBackground = try background(options.backgroundImage)
        backBackground = options.flashcards && !options.sameBackgroundBothSides ? try background(options.backBackgroundImage) : frontBackground
        func outline(_ settings: Options.Outline) -> Outline? {
            guard settings.enabled else { return nil }
            // Clamped, since saved settings could hold out-of-range values.
            let spread = CGFloat(min(max(settings.thickness, Options.outlineThicknessRange.lowerBound), Options.outlineThicknessRange.upperBound))
            let blur = CGFloat(min(max(settings.softness, Options.outlineSoftnessRange.lowerBound), Options.outlineSoftnessRange.upperBound))
            let opacity = CGFloat(1 - min(max(settings.transparency, 0), 1))
            let colors = documents.textColors.map { text in
                (settings.colorMode == .contrasting ? OutlineColorMode.contrasting(with: text) : settings.color).withAlphaComponent(1).cgColor
            }
            return (spread, blur, opacity, colors, SoftnessRings.count(blur, resolution: CGFloat(settings.resolution)))
        }
        frontOutline = outline(options.frontOutline)
        backOutline = outline(options.backOutline)
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else { throw AppFailure("Could not create PDF buffer.") }
        var media = CGRect(origin: .zero, size: size)
        guard let context = CGContext(consumer: consumer, mediaBox: &media, nil) else { throw AppFailure("Could not create PDF context.") }
        self.documents = documents
        self.size = size
        margin = min(54, size.width * 0.1, size.height * 0.1)
        available = size.width - margin * 2
        self.context = context
    }

    /// Finishes the PDF; safe to call more than once (pdf() also calls it on errors).
    func close() {
        guard !closed else { return }
        if pageOpen { context.endPDFPage(); pageOpen = false }
        context.closePDF()
        closed = true
    }

    /// Draws one block of text; `reference` names it in error messages and `destination` marks it as a link target.
    /// `spacingAfter` is the gap below the block; `keepWithNext` reserves that much extra room below it,
    /// so a heading moves to the next page rather than being stranded at the bottom without its entries.
    /// `side` picks the background for any page this block starts (flash-card backs can differ).
    func draw(_ runs: [Run], reference: String, destination: Int?, forcePage: Bool, pointSize requestedSize: Double, scaleToFit: Bool = false, spacingAfter: CGFloat = 12, keepWithNext: CGFloat = 0, side: Side = .front) throws {
        // This side's outline: a flash card's back can have its own, or none.
        let outline = side == .back ? backOutline : frontOutline
        let fitted = options.flashcards && scaleToFit
        let maximum = options.ignoreSizesWhenScaling ? 576.0 : requestedSize
        let (lines, pointSize) = fitted ? try fittedLayout(runs, reference: reference, maximum: maximum) : (try layout(runs, reference: reference, pointSize: requestedSize), requestedSize)
        let lineHeight = CGFloat(pointSize * 23 / 12)
        let height = blockHeight(lines, pointSize: pointSize)
        if height > size.height - margin * 2 {
            guard options.allowBreaks && !options.flashcards else { throw AppFailure("\(reference) does not fit on one page. Increase page size or reduce PDF text size.") }
            overflow.append(reference)
        }
        if forcePage || !pageOpen || top - height - keepWithNext < margin { newPage(side) }
        let centered = options.flashcards && options.centerFlashcards
        let blockTop = centered ? (size.height + height) / 2 : top
        if let destination {
            context.addDestination(Self.destinationName(destination), at: CGPoint(x: margin, y: blockTop))
            if anchors[destination] == nil { anchors[destination] = PDFAnchor(page: pageCount - 1, point: CGPoint(x: margin, y: blockTop)) }
        }
        var baseline = blockTop - CGFloat(pointSize)
        for line in lines {
            if baseline - CGFloat(pointSize) / 4 - 2 < margin { newPage(side); baseline = top - CGFloat(pointSize) }
            let start = centered ? (size.width - line.reduce(CGFloat.zero) { $0 + $1.width }) / 2 : margin
            // Highlights and link areas use each part's measured position. CoreText doesn't draw text
            // backgrounds, so highlights are filled in first, as line-high bands under the text.
            var x = start
            for part in line {
                if let highlight = documents.background(for: part.run) {
                    context.setFillColor(highlight.cgColor)
                    context.fill(CGRect(x: x, y: baseline - CGFloat(pointSize) * 0.28, width: part.width, height: CGFloat(pointSize) * 1.18))
                }
                if options.pdfLinks, let target = part.run.target {
                    context.setDestination(Self.destinationName(target), for: CGRect(x: x, y: baseline - CGFloat(pointSize) / 4 - 2, width: part.width, height: CGFloat(pointSize)))
                }
                x += part.width
            }
            // The text goes down a whole line at a time (split only where a contrasting outline changes
            // color), which is far fewer drawing calls than one per word.
            x = start
            var index = line.startIndex
            var pieces = [(text: NSAttributedString, color: Int, origin: CGPoint)]()
            while index < line.endIndex {
                let outlineColor = outline?.colors[line[index].run.color.rawValue]
                var end = index + 1
                while end < line.endIndex, outline?.colors[line[end].run.color.rawValue] == outlineColor { end += 1 }
                let text = NSMutableAttributedString()
                var width = CGFloat.zero
                for part in line[index..<end] {
                    text.append(NSAttributedString(string: part.run.text, attributes: part.attributes))
                    width += part.width
                }
                pieces.append((text, line[index].run.color.rawValue, CGPoint(x: x, y: baseline)))
                x += width
                index = end
            }
            // The whole line's outline first, then its text, so no piece's outline covers a neighbor's letters.
            context.textMatrix = .identity
            if let outline { for piece in pieces { drawOutline(piece.text, outline: outline, color: piece.color, pointSize: CGFloat(pointSize), at: piece.origin) } }
            for piece in pieces {
                context.textPosition = piece.origin
                CTLineDraw(CTLineCreateWithAttributedString(piece.text as CFAttributedString), context)
            }
            baseline -= lineHeight
        }
        top = baseline + lineHeight - CGFloat(pointSize) / 4 - spacingAfter
    }

    /// Draws the outline of one piece of text, when it's on: the letters traced with a thick border of the
    /// outline color, for the text to be drawn on top of. The border is drawn in a transparency layer, so
    /// where neighboring letters' borders overlap it stays one even color, however transparent.
    /// `color` is the piece's text color index, which picks its outline color.
    private func drawOutline(_ text: NSAttributedString, outline: Outline, color: Int, pointSize: CGFloat, at origin: CGPoint) {
        guard outline.opacity > 0 else { return }
        let outlineColor = outline.colors[color]
        // The border is the same text, filled and stroked in the outline color (Core Text takes both colors
        // from the text's attributes, not the context). A stroke reaches half its width outside each
        // letter: a thin border at Size 0, thicker with Size. Its width is in percent of the font size,
        // negative to fill as well as stroke.
        let width = 2 * (pointSize / 12 + outline.spread)
        /// The text traced with a border `width` wide in `color`.
        func border(_ width: CGFloat, _ color: CGColor) -> CTLine {
            let border = NSMutableAttributedString(attributedString: text)
            let whole = NSRange(location: 0, length: border.length)
            border.addAttribute(NSAttributedString.Key(kCTForegroundColorAttributeName as String), value: color, range: whole)
            border.addAttribute(NSAttributedString.Key(kCTStrokeColorAttributeName as String), value: color, range: whole)
            border.addAttribute(NSAttributedString.Key(kCTStrokeWidthAttributeName as String), value: -100 * width / pointSize, range: whole)
            return CTLineCreateWithAttributedString(border as CFAttributedString)
        }
        context.saveGState()
        context.setAlpha(outline.opacity)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        if outline.blur > 0 {
            // Softness as shapes: faint rings, each the letters' own outline drawn wider than the last,
            // widest first. Where they overlap their color builds up, so the outline fades from solid at
            // the letters to nothing at its outer edge, following each letter's shape. A wider fade gets
            // more rings, so they stay too close together to see.
            let rings = outline.rings
            // Each ring's strength, so that together they always build up to the same strength next to the letters.
            let alpha = 1 - pow(1 - SoftnessRings.buildUp, 1 / CGFloat(rings))
            let faint = outlineColor.copy(alpha: alpha) ?? outlineColor
            for ring in stride(from: rings, through: 1, by: -1) {
                context.textPosition = origin
                let reach = outline.blur * SoftnessRings.reach * CGFloat(ring) / CGFloat(rings)
                CTLineDraw(border(width + 2 * reach, faint), context)
            }
        }
        context.textPosition = origin
        CTLineDraw(border(width, outlineColor), context)
        context.endTransparencyLayer()
        context.restoreGState()
    }

    private func newPage(_ side: Side) {
        if pageOpen { context.endPDFPage() }
        context.beginPDFPage(nil)
        pageCount += 1
        // The background goes down first, so the text is drawn on top of it.
        (side == .back ? backBackground : frontBackground)?.draw(in: context, page: size, fit: options.backgroundFit)
        pageOpen = true
        top = size.height - margin
    }

    /// Internal links are written as named PDF destinations while drawing, so the finished PDF never
    /// has to be re-parsed and re-serialized by PDFKit to add annotations.
    private static func destinationName(_ index: Int) -> CFString { "verse-\(index)" as CFString }

    /// Widths already measured, by text, font and size: words like "the" and the spaces between words
    /// repeat thousands of times, so most measuring becomes a lookup.
    private struct WidthKey: Hashable { let text: String, font: Int, size: Double }
    private var widths = [WidthKey: CGFloat]()

    /// Text attributes already built, by everything they depend on: a few dozen styles cover a whole
    /// document, so they're built once each rather than once per run.
    private struct StyleKey: Hashable { let font: Int, color: Int, background: Int?, below: [Int], underline: Bool, doubleUnderline: Bool, thickUnderline: Bool, subscripted: Bool, superscripted: Bool, list: Int?, size: Double }
    private var styles = [StyleKey: [NSAttributedString.Key: Any]]()
    private var fontsBySize = [Double: [NSFont]]()

    /// The run's text split into alternating runs of spaces and non-spaces.
    private static func fragments(_ text: String) -> [(text: Substring, space: Bool)] {
        var result = [(text: Substring, space: Bool)]()
        var start = text.startIndex
        var space = text.first?.isWhitespace ?? false
        for index in text.indices where text[index].isWhitespace != space {
            result.append((text[start..<index], space))
            start = index
            space.toggle()
        }
        if start < text.endIndex { result.append((text[start...], space)) }
        return result
    }

    /// Splits runs into word/space fragments and measures each one at `pointSize`.
    private func measure(_ runs: [Run], pointSize: Double) -> [Group] {
        let fonts = fontsBySize[pointSize] ?? documents.fonts(size: pointSize, family: options.pdfFont)
        fontsBySize[pointSize] = fonts
        var groups = [Group]()
        for run in runs {
            let font = run.fontIndex
            let style = StyleKey(font: font, color: run.color.rawValue, background: run.background?.rawValue, below: run.backgroundsBelow.map(\.rawValue), underline: run.underline, doubleUnderline: run.doubleUnderline, thickUnderline: run.thickUnderline, subscripted: run.subscripted, superscripted: run.superscripted, list: run.list, size: pointSize)
            let attrs = styles[style] ?? documents.attributes(run, size: pointSize, fonts: fonts)
            styles[style] = attrs
            for piece in Self.fragments(run.text) {
                var fragment = run
                fragment.text = String(piece.text)
                let space = piece.space
                let key = WidthKey(text: fragment.text, font: font, size: pointSize)
                let width: CGFloat
                if let known = widths[key] {
                    width = known
                } else {
                    let line = CTLineCreateWithAttributedString(NSAttributedString(string: fragment.text, attributes: attrs) as CFAttributedString)
                    width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
                    widths[key] = width
                }
                if groups.last?.space != space { groups.append(Group(parts: [], space: space, width: 0)) }
                groups[groups.count - 1].parts.append(Part(run: fragment, attributes: attrs, width: width))
                groups[groups.count - 1].width += width
            }
        }
        return groups
    }

    /// Breaks measured groups into lines. `scale` multiplies every measured width, so a layout measured
    /// once can be line-broken at other sizes (width is proportional to point size) without re-measuring.
    private func breakLines(_ groups: [Group], reference: String, scale: CGFloat = 1) throws -> [[Part]] {
        var lines = [[Part]](), current = [Part](), width: CGFloat = 0, pending: Group?
        for group in groups {
            if group.space {
                // A line break ends the line; each further one leaves a blank line (verses on a card's back, the key's lines).
                let breaks = group.parts.reduce(0) { $0 + $1.run.text.reduce(0) { $1.isNewline ? $0 + 1 : $0 } }
                if breaks > 0 {
                    lines.append(current)
                    lines += Array(repeating: [], count: breaks - 1)
                    current = []; width = 0; pending = nil
                } else {
                    pending = group
                }
                continue
            }
            let groupWidth = group.width * scale, pendingWidth = (pending?.width ?? 0) * scale
            guard groupWidth <= available else { throw AppFailure("\(reference): a complete word with punctuation/subscript is wider than the page. Increase page width or reduce text size.") }
            if width > 0 && width + pendingWidth + groupWidth > available { lines.append(current); current = []; width = 0 }
            if width > 0, let pending { current += pending.parts; width += pendingWidth }
            current += group.parts
            width += groupWidth
            pending = nil
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }

    private func layout(_ runs: [Run], reference: String, pointSize: Double) throws -> [[Part]] {
        try breakLines(measure(runs, pointSize: pointSize), reference: reference)
    }

    private func blockHeight(_ lines: [[Part]], pointSize: Double) -> CGFloat {
        CGFloat(pointSize * 1.25 + 2) + CGFloat(max(0, lines.count - 1)) * CGFloat(pointSize * 23 / 12)
    }

    /// Finds the largest size that fits a flash-card page. Four points remains the emergency scaling floor.
    /// The text is measured once at the maximum size; the binary search then only re-breaks lines with
    /// scaled widths (cheap), and real CoreText layout happens again only for the chosen size.
    private func fittedLayout(_ runs: [Run], reference: String, maximum: Double) throws -> (lines: [[Part]], pointSize: Double) {
        let availableHeight = size.height - margin * 2
        func fits(_ lines: [[Part]], _ pointSize: Double) -> Bool { blockHeight(lines, pointSize: pointSize) <= availableHeight }
        let measured = measure(runs, pointSize: maximum)
        if let lines = try? breakLines(measured, reference: reference), fits(lines, maximum) {
            return (lines, maximum)
        }
        func estimatedFit(_ pointSize: Double) -> Bool {
            (try? breakLines(measured, reference: reference, scale: CGFloat(pointSize / maximum))).map { fits($0, pointSize) } ?? false
        }
        let minimum = 4.0
        var lower = minimum, upper = maximum
        for _ in 0..<10 {
            let candidate = (lower + upper) / 2
            if estimatedFit(candidate) { lower = candidate } else { upper = candidate }
        }
        // Widths are very nearly but not exactly proportional to size (e.g. fonts with optical sizes),
        // so confirm with a real layout and step down slightly in the rare case it doesn't fit.
        var candidate = lower
        while candidate > minimum {
            if let lines = try? layout(runs, reference: reference, pointSize: candidate), fits(lines, candidate) {
                return (lines, candidate)
            }
            candidate = max(minimum, candidate * 0.97)
        }
        guard let lines = try? layout(runs, reference: reference, pointSize: minimum), fits(lines, minimum) else {
            throw AppFailure("\(reference) does not fit on one flash card even when scaled to 4 points. Increase the page size.")
        }
        return (lines, minimum)
    }
}
