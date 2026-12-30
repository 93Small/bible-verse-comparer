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
    /// A word list's underline, dotted so it's told apart from the counts' and unique ends' underlines.
    var dottedUnderline = false
    /// Which count's underline the double or thick one is, so the priority ranking can weigh it.
    var underlineItem: PriorityItem? = nil
    var subscripted = false
    var superscripted = false
    var target: Int? = nil
    /// The word list (index into `Options.wordLists`) whose highlight goes behind this text.
    var list: Int? = nil
    /// A verse note, on lines of its own under the verse (its line breaks are kept in HTML too).
    var note = false
    /// Sub- and superscripts are both drawn at the reduced size.
    var small: Bool { subscripted || superscripted }

    /// Whether `other` looks exactly like this run (everything but its text), so the two can be one.
    func looksLike(_ other: Run) -> Bool {
        color == other.color && background == other.background && backgroundsBelow == other.backgroundsBelow
            && bold == other.bold && italic == other.italic && underline == other.underline
            && doubleUnderline == other.doubleUnderline && thickUnderline == other.thickUnderline && dottedUnderline == other.dottedUnderline
            && subscripted == other.subscripted && superscripted == other.superscripted
            && target == other.target && list == other.list && note == other.note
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

    /// This run with a word list's bold, italics and (dotted) underline added.
    func styled(_ style: WordList.Style) -> Run {
        var run = self
        run.bold = run.bold || style.bold
        run.italic = run.italic || style.italic
        run.dottedUnderline = run.dottedUnderline || style.underline
        return run
    }
}
func escapeHTML(_ text: String) -> String {
    var result = ""
    appendEscapedHTML(text, to: &result)
    return result
}
/// Appends `text` with & < > " escaped. Most text (a word) has none of them and is appended whole.
func appendEscapedHTML(_ text: String, to result: inout String) {
    guard text.utf8.contains(where: { $0 == 38 || $0 == 60 || $0 == 62 || $0 == 34 }) else {
        result += text
        return
    }
    for character in text.unicodeScalars {
        switch character {
        case "&": result += "&amp;"
        case "<": result += "&lt;"
        case ">": result += "&gt;"
        case "\"": result += "&quot;"
        default: result.unicodeScalars.append(character)
        }
    }
}
func hex(_ color: NSColor) -> String {
    let rgb = color.usingColorSpace(.sRGB) ?? .black
    return String(format: "#%02x%02x%02x", Int((rgb.redComponent * 255).rounded()), Int((rgb.greenComponent * 255).rounded()), Int((rgb.blueComponent * 255).rounded()))
}
extension CustomMarkers {
    func appendOpening(to runs: inout [Run]) {
        if bookends.enabled && !bookends.opening.isEmpty { runs.append(Run(text: bookends.opening)) }
    }

    func appendEnding(to runs: inout [Run]) {
        if bookends.enabled && !bookends.closing.isEmpty { runs.append(Run(text: bookends.closing)) }
        if let text = superscriptText, !text.isEmpty { runs.append(Run(text: text, superscripted: true)) }
        if let text = subscriptText, !text.isEmpty { runs.append(Run(text: text, subscripted: true)) }
    }

    func wrapping(_ run: Run) -> [Run] {
        var result = [Run]()
        appendOpening(to: &result)
        result.append(run)
        appendEnding(to: &result)
        return result
    }
}

struct Documents {
    struct Flashcard {
        let verseIndex: Int
        let verseIndices: [Int]
        let focusWord: Word?
        /// The shared phrase a phrase card is about, as it reads in the verse it was first found in.
        var focusPhrase: FocusPhrase? = nil
        /// The word-list entry a word-list card is about.
        var focusListWord: FocusListWord? = nil
        let number: Int
        let destination: Int?
    }
    /// A word-list entry found in the verses, and the list (index into `Options.wordLists`) it's from.
    struct FocusListWord {
        let text: String
        let key: String
        let list: Int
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
            let made = Self.makeFlashcards(comparison, options, listWords: listCardWords)
            cards = made
            return made
        }
    }
    private let cards = Locked<[Flashcard]?>(nil)
    /// The words of the lists a Word lists card side uses that are in the shown verses, each with its
    /// verses; a word in two lists counts for the first. Found once, when first needed.
    var listCardWords: [(word: FocusListWord, verses: [Int])] {
        listWords.withLock { found in
            if let found { return found }
            let matcher = ListMatcher(comparison, excluding: options.listExclusions, adding: options.listAdditions)
            var seen = Set<String>(), made = [(word: FocusListWord, verses: [Int])]()
            for list in options.usedListIndices {
                for entry in options.wordLists[list].entries {
                    guard let match = matcher.match(entry, forms: options.wordLists[list].matchesForms), seen.insert(match.key).inserted else { continue }
                    made.append((FocusListWord(text: match.text, key: match.key, list: list), match.verses.map(\.verse)))
                }
            }
            // Words marked by hand join the card for the same word, or get cards of their own.
            let used = options.usedListIndices
            for added in matcher.added(to: Set(used.map { options.wordLists[$0].id })) {
                guard let list = used.first(where: { options.wordLists[$0].id == added.list }) else { continue }
                let verses = added.verses.map(\.verse)
                if let card = made.firstIndex(where: { $0.word.key == added.form }) {
                    made[card].verses = Array(Set(made[card].verses + verses)).sorted()
                } else {
                    made.append((FocusListWord(text: added.form, key: added.form, list: list), verses))
                }
            }
            found = made
            return made
        }
    }
    private let listWords = Locked<[(word: FocusListWord, verses: [Int])]?>(nil)
    /// Text colors and highlight colors (opacity applied), both indexed by RunColor.
    let textColors: [NSColor]
    let highlightColors: [NSColor?]
    let htmlTextColors: [String]
    let htmlHighlightColors: [String?]
    /// Word-list highlight colors (opacity applied), by list index, and the enabled lists' keys in order.
    /// Lists set to color text color their words instead: those colors follow the RunColor ones in
    /// `textColors` (see `colorIndex(of:)`), and those lists add no highlight.
    let listColors: [NSColor]
    /// By list index, whether the list colors its words' text rather than highlighting them.
    let listColorsText: [Bool]
    /// Lists matching word forms (`forms`) have stemmed keys, matched against the verse words' stems.
    let listKeys: [(list: Int, words: Set<String>, phrases: [[String]], forms: Bool)]
    /// Where the PDF background images named in the options are stored.
    var backgroundStore = BackgroundStore.shared
    /// Writes only the first this many verses (or flash cards): a quick first draw of a long list's
    /// preview, shown while the whole document renders. Nil writes them all.
    var verseLimit: Int?
    /// Also records the PDF's pages as SVG (`PDFResult.svgPages`), for SVG export.
    var recordsSVG = false
    /// The verses the Verses output writes.
    var outputVerses: Range<Int> {
        guard let verseLimit else { return comparison.shown }
        return comparison.shown.lowerBound..<min(comparison.shown.upperBound, comparison.shown.lowerBound + verseLimit)
    }
    /// Marked verses shared with earlier renders (see MarkingCache), and the generation this document uses.
    private var markingCache: (cache: MarkingCache, generation: Int)?
    /// Reuse (and fill) `cache` for this document's marked verses.
    mutating func useMarkingCache(_ cache: MarkingCache) {
        markingCache = (cache, cache.generation(for: comparison.id, options: options))
    }
    /// Each priority row's rank (lower wins), worked out once into a dense array rather than hashed per word.
    private let rankArray: [Int]
    private func rank(_ item: PriorityItem) -> Int { rankArray[item.denseIndex] }
    private func ranks(_ item: PriorityItem, above other: PriorityItem) -> Bool { rankArray[item.denseIndex] < rankArray[other.denseIndex] }
    /// Precomputed displayed styles, enabled-count flags, color slots, and unique-part markers.
    private let wordStyles: [CountStyle]
    private let phraseStyles: [CountStyle]
    private let marksWord: [Bool]
    private let marksPhrase: [Bool]
    private let wordSlots: [RunColor?]
    private let phraseSlots: [RunColor?]
    private let effectiveUniqueEnding: UniqueMarking
    private let beginningMarkerRun: Run?
    private let endingMarkerRun: Run?
    private let cachedConcordance = Locked<Concordance?>(nil)

    init(comparison: Comparison, options: Options) {
        self.comparison = comparison
        self.options = options
        var ranks = [Int](repeating: PriorityItem.allCases.count, count: PriorityItem.allCases.count)
        for item in PriorityItem.allCases { ranks[item.denseIndex] = options.rank(item) }
        rankArray = ranks
        let phrase = options.phraseMarking
        wordStyles = [.plain, options.styleOnce.displayed, options.styleTwice.displayed, options.styleThreeTimes.displayed]
        phraseStyles = [.plain, .plain, phrase.styleTwice.displayed, phrase.styleThreeTimes.displayed, phrase.styleFourTimes.displayed]
        marksWord = [false, options.marksWordCount(1), options.marksWordCount(2), options.marksWordCount(3)]
        marksPhrase = [false, false, phrase.marksCount(2), phrase.marksCount(3), phrase.marksCount(4)]
        wordSlots = [nil, options.colorOnce ? .blue : nil, options.colorTwice ? .green : nil, options.colorThreeTimes ? .red : nil]
        phraseSlots = [nil, nil, phrase.colorTwice ? .phraseTwice : nil, phrase.colorThreeTimes ? .phraseThreeTimes : nil, phrase.colorFourTimes ? .phraseFourTimes : nil]
        let ending = options.effectiveUniqueEnding
        effectiveUniqueEnding = ending
        // Opacities are clamped, since saved settings could hold out-of-range values.
        func faded(_ color: NSColor, _ opacity: Double) -> NSColor {
            color.withAlphaComponent(CGFloat(min(max(opacity, Options.highlightOpacityRange.lowerBound), Options.highlightOpacityRange.upperBound)))
        }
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
        set(.uniqueEnding, ending.color, ending.color)
        listColorsText = options.wordLists.indices.map { options.colorsText(ofList: $0) }
        // A slot for every list (unused by highlighting ones) keeps a list's slot at count + its index.
        let listText = listColorsText.contains(true) ? options.wordLists.indices.map { options.textColor(ofList: $0) } : []
        textColors = text + listText
        highlightColors = highlight
        htmlTextColors = (text + listText).map(hex)
        htmlHighlightColors = highlight.map { $0.map(Self.cssColor) }
        listColors = options.wordLists.indices.map { index in
            let (color, opacity) = options.highlightColor(ofList: index)
            return color.withAlphaComponent(CGFloat(min(max(opacity, Options.highlightOpacityRange.lowerBound), 1)))
        }
        // Word lists only highlight, so with every color off they mark nothing.
        listKeys = options.wordLists.indices.filter { index in
            let list = options.wordLists[index]
            return list.enabled && list.marksWords(useColors: options.useColors)
        }.map { index in
            let keys = options.wordLists[index].matchKeys
            return (index, keys.words, keys.phrases, options.wordLists[index].matchesForms)
        }
        // Precompute the unique beginning/ending divider runs once (their shownMarker trims whitespace).
        func uniqueRun(_ unique: UniqueMarking, slot: RunColor) -> Run? {
            guard let text = unique.shownMarker else { return nil }
            var run = Run(text: text)
            run.bold = unique.bold
            run.italic = unique.italic
            run.underline = unique.underline
            if unique.colored && options.useColors {
                if unique.colorStyle == .text { run.color = slot } else { run.background = slot }
            }
            return run
        }
        beginningMarkerRun = uniqueRun(options.uniqueBeginning, slot: .uniqueBeginning)
        endingMarkerRun = uniqueRun(ending, slot: .uniqueEnding)
    }

    enum UniqueSide { case beginning, ending }
    private func marking(_ side: UniqueSide) -> UniqueMarking { side == .beginning ? options.uniqueBeginning : effectiveUniqueEnding }

    /// Adds a word's count marking and its shared phrase's marking to `run`: `word` and `phrase` are the
    /// counts that apply (nil for none). Bold and italics combine; when both want a text color or an
    /// underline (double for words, thick for phrases), the higher in the priority order shows, and both
    /// highlights are kept, layered with the higher on top.
    func countMarked(_ run: Run, word: Int?, phrase: Int?) -> Run {
        if word == nil && phrase == nil { return run }
        let wordSlot = word.flatMap(self.wordSlot), phraseSlot = phrase.flatMap(self.phraseSlot)
        let wordStyle = word.map(countStyle) ?? .plain, phraseStyle = phrase.map(self.phraseStyle) ?? .plain
        let phraseMarking = options.phraseMarking
        // Which wins where both want the same style: by each count's place when counts are ranked separately.
        let wordItem = word.flatMap(PriorityItem.word), phraseItem = phrase.flatMap(PriorityItem.phrase)
        let wordsWin = wordItem.flatMap { w in phraseItem.map { ranks(w, above: $0) } } ?? ranks(.wordsTwice, above: .phrasesTwice)
        var result = run
        // With the master Colors switch off, only the styles below apply.
        if options.useColors {
            let wordText = options.colorStyle == .text ? wordSlot : nil
            let phraseText = phraseMarking.colorStyle == .text ? phraseSlot : nil
            if let wordText, let phraseText {
                result.color = wordsWin ? wordText : phraseText
            } else if let color = wordText ?? phraseText {
                result.color = color
            }
            let wordHighlight = options.colorStyle == .highlight ? wordSlot : nil
            let phraseHighlight = phraseMarking.colorStyle == .highlight ? phraseSlot : nil
            if let wordHighlight, let phraseHighlight {
                result = layered(result, adding: [wordHighlight, phraseHighlight])
            } else if let single = wordHighlight ?? phraseHighlight {
                if result.background == nil {
                    result.background = single
                } else {
                    result = layered(result, adding: [single])
                }
            }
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
        var all = run.backgroundsBelow
        if let current = run.background { all.append(current) }
        all.append(contentsOf: slots)
        all.sort { rank($0.priorityItem ?? .lists) > rank($1.priorityItem ?? .lists) }
        result.background = all.removeLast()
        result.backgroundsBelow = all
        return result
    }

    /// Adds a word's unique beginning/ending marking to its count marking (already on `run`). Bold and
    /// italics combine; when both want an underline (single for unique, double or thick for counts) or a
    /// text color, the higher in the priority order shows; highlights are layered by it.
    func marked(_ run: Run, unique side: UniqueSide?) -> Run {
        guard let side else { return run }
        let unique = marking(side)
        guard unique.enabled else { return run }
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
            } else if result.background == nil {
                result.background = slot
            } else {
                result = layered(result, adding: [slot])
            }
        }
        return result
    }

    /// A unique beginning's (or ending's) marker in its side's style, or nil when it's off.
    func marker(_ side: UniqueSide) -> Run? {
        side == .beginning ? beginningMarkerRun : endingMarkerRun
    }

    /// A CSS color: hex when solid, rgba() when partly transparent.
    static func cssColor(_ color: NSColor) -> String {
        let c = color.usingColorSpace(.sRGB) ?? .black
        guard c.alphaComponent < 1 else { return hex(c) }
        return String(format: "rgba(%d,%d,%d,%.2f)", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()), c.alphaComponent)
    }

    /// What's highlighted behind a run: its word list's color, else its own highlight.
    /// The color behind a run: its highlights layered bottom to top (lower priorities, then the top one,
    /// then a word list's), each partly transparent one blending with what's under it.
    func background(for run: Run) -> NSColor? {
        // A list that colors text colors its words rather than highlighting them.
        if let list = run.list, listColorsText[list] {
            var run = run
            run.list = nil
            return background(for: run)
        }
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

    /// Where a run's text color is in `textColors`: its RunColor, or, when its word list colors text, the
    /// list's color if Marking priority puts word lists above the run's own color (a plain word always takes it).
    func colorIndex(of run: Run) -> Int {
        guard let list = run.list, listColorsText[list],
              run.color.priorityItem.map({ ranks(.lists, above: $0) }) ?? true else { return run.color.rawValue }
        return RunColor.allCases.count + list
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
        // Word lists match spellings, whatever the comparison counts as the same word, or their stems
        // for lists matching word forms.
        let spellings = row.words.map(\.form)
        let stems = listKeys.contains(where: \.forms) ? spellings.map(WordForms.stem) : []
        // Lists are applied last to first, so the first list containing a word has the final say.
        for entry in listKeys.reversed() {
            let keys = entry.forms ? stems : spellings
            for (i, key) in keys.enumerated() where entry.words.contains(key) { lists[i] = entry.list; continues[i] = false }
            for phrase in entry.phrases where phrase.count <= keys.count {
                for start in 0...(keys.count - phrase.count) where Array(keys[start..<start + phrase.count]) == phrase {
                    for i in start..<start + phrase.count { lists[i] = entry.list; continues[i] = i > start }
                }
            }
        }
        // Words left out of the lists in this verse (another meaning here) unmark their whole match.
        if let excluded = options.listExclusions[row.verse.reference] {
            for span in Self.listSpans((lists, continues)) where row.words[span.words].contains(where: { excluded.contains($0.form) }) {
                for i in span.words { lists[i] = nil; continues[i] = false }
            }
        }
        // Words marked by hand as a list's in this verse take that list (when it marks words).
        if let added = options.listAdditions[row.verse.reference] {
            for (i, word) in row.words.enumerated() {
                guard let id = added[word.form], let list = listKeys.first(where: { options.wordLists[$0.list].id == id })?.list else { continue }
                // A listed phrase the word was in is cut short there, as a list match can't share words.
                if lists[i] != nil { clearSpan(containing: i, in: &lists, &continues) }
                lists[i] = list; continues[i] = false
            }
        }
        return (lists, continues)
    }

    /// Unmarks the list match (a word, or a listed phrase's words) that word `i` is part of.
    private func clearSpan(containing i: Int, in lists: inout [Int?], _ continues: inout [Bool]) {
        var start = i
        while start > 0 && continues[start] { start -= 1 }
        var end = i + 1
        while end < lists.count && continues[end] { end += 1 }
        for j in start..<end { lists[j] = nil; continues[j] = false }
    }

    /// Each list match in a verse's marks: a single word, or a listed phrase's words in a row.
    static func listSpans(_ listed: (lists: [Int?], continues: [Bool])) -> [(list: Int, words: Range<Int>)] {
        var spans = [(list: Int, words: Range<Int>)]()
        for (i, list) in listed.lists.enumerated() {
            guard let list else { continue }
            if listed.continues[i], let last = spans.last, last.list == list, last.words.upperBound == i {
                spans[spans.count - 1].words = last.words.lowerBound..<i + 1
            } else {
                spans.append((list, i..<i + 1))
            }
        }
        return spans
    }

    /// What a list match is counted by: its words' spellings, as lists match them, or their stems (marked
    /// apart from spellings) for a list matching word forms.
    private func listKey(_ row: ComparedVerse, _ words: Range<Int>, list: Int) -> String {
        let forms = row.words[words].map(\.form)
        guard options.wordLists[list].matchesForms else { return forms.joined(separator: " ") }
        return "~" + forms.map(WordForms.stem).joined(separator: " ")
    }

    /// For each listed word or phrase as highlighted in the verses (all of them, as counts are), how many
    /// times it occurs and the verses it's in, for lists' occurrence numbers and references. Found once,
    /// when first needed.
    var listOccurrences: [String: (count: Int, verses: [Int])] {
        listCounts.withLock { found in
            if let found { return found }
            var made = [String: (count: Int, verses: [Int])]()
            for (index, row) in comparison.verses.enumerated() {
                for span in Self.listSpans(listMarks(row)) {
                    let key = listKey(row, span.words, list: span.list)
                    var entry = made[key] ?? (0, [])
                    entry.count += 1
                    if entry.verses.last != index { entry.verses.append(index) }
                    made[key] = entry
                }
            }
            found = made
            return made
        }
    }
    private let listCounts = Locked<[String: (count: Int, verses: [Int])]?>(nil)

    /// A list's occurrence number for a word or phrase used `count` times, in the words' marker style and
    /// position, colored like the list's text when it colors text.
    func listOccurrenceMarker(_ list: Int, count: Int) -> Run {
        Run(text: options.markerStyle.text(for: count), subscripted: options.markerPosition == .subscript,
            superscripted: options.markerPosition == .superscript,
            list: listColorsText[list] ? listColor(list) : nil)
    }

    /// The list whose color a run takes: `list`, when colors are on and the list's own color is.
    func listColor(_ list: Int?) -> Int? {
        guard let list, options.useColors, options.wordLists[list].colored else { return nil }
        return list
    }

    func openingMarker(_ index: Int) -> Run? {
        let pair = options.wordLists[index].bookends
        return pair.enabled && !pair.opening.isEmpty ? Run(text: pair.opening) : nil
    }

    /// List annotations stay visible when colors are off and never inherit another list's markers.
    func listMarkers(_ index: Int) -> [Run] {
        var result = [Run]()
        options.wordLists[index].markers.appendEnding(to: &result)
        return result
    }

    /// The first enabled list containing the single word `key`.
    private func list(forWord key: String) -> Int? {
        listKeys.first { $0.words.contains($0.forms ? WordForms.stem(key) : key) }?.list
    }

    /// One card per verse, or with a Words side one card per word used one of the chosen numbers of times
    /// (once, twice, three times), listing every verse it occurs in. Each word's verses come from an index built in one
    /// pass, so this stays linear in the number of words.
    private static func makeFlashcards(_ comparison: Comparison, _ options: Options, listWords: @autoclosure () -> [(word: FocusListWord, verses: [Int])]) -> [Flashcard] {
        let focus = options.cardFocus
        if focus.showsPhrases { return makePhraseFlashcards(comparison, counts: options.cardPhraseCounts) }
        if focus.showsListWords { return makeListFlashcards(listWords()) }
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

    /// One card per word-list word in the verses, in the order they first appear (then as listed), each
    /// listing the verses it's in.
    private static func makeListFlashcards(_ words: [(word: FocusListWord, verses: [Int])]) -> [Flashcard] {
        let ordered = words.enumerated().sorted { a, b in
            let (x, y) = (a.element.verses.first ?? 0, b.element.verses.first ?? 0)
            return x != y ? x < y : a.offset < b.offset
        }.map(\.element)
        var cards = [Flashcard]()
        var destinations = Set<Int>()
        for (word, verses) in ordered {
            guard let first = verses.first else { continue }
            let destination = verses.first { destinations.insert($0).inserted }
            cards.append(Flashcard(verseIndex: first, verseIndices: verses, focusWord: nil, focusListWord: word, number: cards.count + 1, destination: destination))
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

    /// Verse `index`'s note on a line of its own, gray and italic; nothing when it has none or notes are off.
    func noteRuns(_ index: Int) -> [Run] {
        guard options.includeNotes, let note = note(index) else { return [] }
        return [Run(text: "\n" + note, color: .darkGray, italic: true, note: true)]
    }

    /// Verse `index`'s note, trimmed; nil when it has none.
    func note(_ index: Int) -> String? {
        guard !options.verseNotes.isEmpty else { return nil }
        let note = options.verseNotes[comparison.verses[index].verse.reference]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return note.isEmpty ? nil : note
    }

    /// A flash card's back: its chosen content, then the notes of the verses it's about.
    func cardBack(_ flashcard: Flashcard) -> [Run] {
        card(options.cardBackContent, flashcard: flashcard) + flashcard.verseIndices.flatMap(noteRuns)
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
        if content.showsListWords, let word = flashcard.focusListWord {
            result.append(contentsOf: listWordRuns([word]))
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
        case .wordLists:
            // The chosen lists' words in this verse, in the order they're listed.
            result.append(contentsOf: listWordRuns(listCardWords.filter { $0.verses.contains(index) }.map(\.word)))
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
        (1...3).contains(count) ? wordStyles[count] : .plain
    }
    /// The style for a shared phrase used `count` times (two to four times).
    func phraseStyle(_ count: Int) -> CountStyle {
        (2...4).contains(count) ? phraseStyles[count] : .plain
    }

    /// The color slot for a word used `count` times, or nil when it isn't colored (colors off, that
    /// count's color off, or four or more times).
    func wordSlot(_ count: Int) -> RunColor? {
        (1...3).contains(count) ? wordSlots[count] : nil
    }
    /// Shared phrases are colored when used two to four times; unshared phrases and those used five or
    /// more times are left unmarked.
    static let coloredPhraseCounts = 2...PhraseMark.mostListed
    func phraseSlot(_ count: Int) -> RunColor? {
        (2...4).contains(count) ? phraseSlots[count] : nil
    }
    /// A word count's color slot, or black (used as a text color or a highlight, per `colorStyle`).
    func countColor(_ count: Int) -> RunColor { wordSlot(count) ?? .black }
    func phraseColor(_ count: Int) -> RunColor { phraseSlot(count) ?? .black }

    /// A count marker in its marking's text color (black when that marking highlights instead, or with
    /// every color off).
    private func countMarker(_ text: String, slot: RunColor?, style: ColorStyle, position: MarkerPosition) -> Run {
        Run(text: text, color: options.useColors && style == .text ? slot ?? .black : .black,
            subscripted: position == .subscript, superscripted: position == .superscript)
    }
    func markedSample(_ label: String, word: Int?, phrase: Int?) -> [Run] {
        let run = countMarked(Run(text: label), word: word, phrase: phrase)
        let style = word.map(countStyle) ?? phrase.map(phraseStyle) ?? .plain
        var runs = style.markers.wrapping(run)
        if let word, options.usesAutomaticMarkers { runs.append(wordMarker(word)) }
        if let phrase, options.phraseMarking.usesAutomaticMarkers { runs.append(phraseMarker(phrase)) }
        return runs
    }

    func wordMarker(_ count: Int) -> Run { countMarker(options.markerStyle.text(for: count), slot: wordSlot(count), style: options.colorStyle, position: options.markerPosition) }
    func phraseMarker(_ count: Int) -> Run { countMarker(options.phraseMarking.markerStyle.text(for: count), slot: phraseSlot(count), style: options.phraseMarking.colorStyle, position: options.phraseMarking.markerPosition) }

    /// Words on their own, each marked by its count; plain when Repeated words marking is off (a Words
    /// side still finds the words, but doesn't style them; word-list highlights still show).
    /// Word-list words as a card side shows them: as in the verses, in their list's color and with its
    /// markers when the list's highlighting is on; plain when it's off (a list can make cards without
    /// highlighting anything).
    private func listWordRuns(_ words: [FocusListWord]) -> [Run] {
        var result = [Run]()
        for (position, word) in words.enumerated() {
            if position > 0 { result.append(Run(text: ", ")) }
            let marked = options.wordLists.indices.contains(word.list) && options.wordLists[word.list].enabled
            if marked, let opening = openingMarker(word.list) { result.append(opening) }
            let run = Run(text: word.text, list: marked ? listColor(word.list) : nil)
            result.append(marked ? run.styled(options.wordLists[word.list].style) : run)
            if marked { result.append(contentsOf: listMarkers(word.list)) }
        }
        return result
    }

    private func wordRuns(_ words: [Word]) -> [Run] {
        var result = [Run]()
        for (position, word) in words.enumerated() {
            if position > 0 { result.append(Run(text: " ")) }
            let list = list(forWord: word.form)
            if let list, let opening = openingMarker(list) { result.append(opening) }
            var run = Run(text: word.text, list: listColor(list))
            if let list { run = run.styled(options.wordLists[list].style) }
            if options.markWords, options.marksWordCount(comparison.counts[word.key, default: 0]) {
                let count = comparison.counts[word.key, default: 0]
                let markers = countStyle(count).markers
                markers.appendOpening(to: &result)
                result.append(countMarked(run, word: count, phrase: nil))
                markers.appendEnding(to: &result)
                if options.usesAutomaticMarkers { result.append(wordMarker(count)) }
            } else {
                result.append(run)
            }
            if let list { result.append(contentsOf: listMarkers(list)) }
        }
        return result
    }
    /// Phrases on their own, one per line, marked as shared phrases; plain when Shared phrases marking is
    /// off (a phrase side still finds the phrases, but doesn't style them).
    private func phraseRuns(_ phrases: [FocusPhrase]) -> [Run] {
        var result = [Run]()
        for (position, phrase) in phrases.enumerated() {
            if position > 0 { result.append(Run(text: "\n")) }
            let keys = listKeys.isEmpty ? [] : Comparison.keys(in: phrase.text)
            let list = listKeys.first { $0.phrases.contains($0.forms ? keys.map(WordForms.stem) : keys) }?.list
            if let list, let opening = openingMarker(list) { result.append(opening) }
            let run = list.map { Run(text: phrase.text).styled(options.wordLists[$0].style) } ?? Run(text: phrase.text)
            if options.markPhrases, options.phraseMarking.marksCount(phrase.count) {
                let markers = phraseStyle(phrase.count).markers
                markers.appendOpening(to: &result)
                result.append(countMarked(run, word: nil, phrase: phrase.count))
                markers.appendEnding(to: &result)
                if options.phraseMarking.usesAutomaticMarkers { result.append(phraseMarker(phrase.count)) }
            } else {
                result.append(run)
            }
            if let list { result.append(contentsOf: listMarkers(list)) }
        }
        return result
    }
    /// Whether verses on flash cards leave out the phrase marking (see FlashcardVerseColoring).
    private var cardVersesCountWords: Bool { options.flashcardVerseColoring == .words }

    /// A verse, marked: each word by how often it occurs (when words are marked) and by the shared phrase
    /// it's in (when the comparison has phrases, unless `countingWords`), combined by the priorities,
    /// then its unique beginning and ending, markers and cross-references.
    func verse(_ index: Int, countingWords: Bool = false) -> [Run] {
        let row = comparison.verses[index]
        var contiguous = row.verse.text
        contiguous.makeContiguousUTF8()
        let rawText = contiguous
        // For pure-ASCII verses (~94% of the KJV), UTF-8 byte offsets equal UTF-16 offsets, avoiding
        // Objective-C NSString bridging and substring allocations for single-space gaps.
        let isASCII = rawText.utf8.withContiguousStorageIfAvailable { bytes in
            for b in bytes where b >= 0x80 { return false }
            return true
        } ?? false
        let nsText: NSString? = isASCII ? nil : (rawText as NSString)
        func sliceText(location: Int, length: Int) -> String {
            if length == 0 { return "" }
            if let nsText { return nsText.substring(with: NSRange(location: location, length: length)) }
            return rawText.utf8.withContiguousStorageIfAvailable { bytes in
                if length == 1 && bytes[location] == 0x20 { return " " }
                return String(decoding: UnsafeBufferPointer(rebasing: bytes[location..<(location + length)]), as: UTF8.self)
            } ?? ""
        }
        func tailText(from location: Int) -> String {
            if let nsText { return nsText.substring(from: location) }
            return rawText.utf8.withContiguousStorageIfAvailable { bytes in
                if location >= bytes.count { return "" }
                return String(decoding: UnsafeBufferPointer(rebasing: bytes[location..<bytes.count]), as: UTF8.self)
            } ?? ""
        }

        // Words before `beginning` are the unique beginning, from `ending` on the unique ending (when each
        // is on). Markers go after the beginning and before the ending.
        let beginning = options.uniqueBeginning.enabled ? row.prefix : 0
        let ending = options.uniqueEnding.enabled ? row.words.count - row.suffix : row.words.count
        @inline(__always) func side(_ i: Int) -> UniqueSide? { i < beginning ? .beginning : i >= ending ? .ending : nil }
        let beginMarkPos = options.uniqueBeginning.enabled && beginningMarkerRun != nil ? row.prefix : -1
        let endMarkPos = options.uniqueEnding.enabled && endingMarkerRun != nil ? row.words.count - row.suffix : -1
        var result = [Run]()
        result.reserveCapacity(row.words.count * 2 + 4)
        var previous = 0
        // Inside a shared phrase, the spaces take the phrase's highlight and underline, so it reads as one band.
        var continuingPhrase: Int? = nil
        let hasLists = !listKeys.isEmpty
        let listed: (lists: [Int?], continues: [Bool]) = hasLists ? listMarks(row) : ([], [])
        let phrase = options.phraseMarking
        // Each word's shared phrase: its most preferred one whose color is on, so switching a color off
        // falls back to another shared phrase rather than leaving the word unmarked.
        let phraseMarks: [PhraseMark]? = !options.markPhrases || comparison.phraseCandidates.isEmpty || countingWords ? nil : comparison.phraseCandidates[index].map { candidates in
            candidates.first { (2...4).contains($0.count) && marksPhrase[$0.count] && phraseSlots[$0.count] != nil }
                ?? candidates.first { (2...4).contains($0.count) && marksPhrase[$0.count] } ?? candidates.first ?? .unshared
        }
        // With references at the end of the verse: each word or phrase's other verses, gathered in order.
        var gathered = [(label: String, targets: [Int])]()
        // Where the current run of words sharing a phrase mark began, to name the phrase in gathered references.
        var phraseStart = 0
        // Whether the current run is a whole phrase, which gets its count's bookends, custom marks and
        // occurrence number: not when it's the leftover of a phrase that overlaps a longer one (which took the
        // shared words), so a lone word isn't bookended or numbered. A leftover keeps its color.
        var phraseWhole = true
        let whole = phraseMarks != nil && comparison.wholePhrases.indices.contains(index) ? comparison.wholePhrases[index] : []
        // With overlapping phrases shown, every marked phrase a word belongs to gets its own bookends, custom
        // marks and occurrence number, opened longest first and closed innermost first so nested ones read
        // nested. The colors (and references) still follow each word's longest phrase.
        let overlapping: [(words: Range<Int>, mark: PhraseMark)]? = phraseMarks != nil && phrase.showsOverlaps && comparison.allPhrases.indices.contains(index)
            ? comparison.allPhrases[index].filter { (2...4).contains($0.mark.count) && marksPhrase[$0.mark.count] } : nil

        let markWords = options.markWords
        let showWordRefs = markWords && options.showWordReferences
        let wordAutoMarkers = options.usesAutomaticMarkers
        let phraseAutoMarkers = phrase.usesAutomaticMarkers

        for (i, word) in row.words.enumerated() {
            if let marks = phraseMarks, i > 0, marks[i - 1] != marks[i] { phraseStart = i }
            let gapLength = word.range.location - previous
            var gap = sliceText(location: previous, length: gapLength)
            if i == beginMarkPos || i == endMarkPos {
                while gap.last?.isWhitespace == true { gap.removeLast() }
                result.append(Run(text: gap))
                if i == beginMarkPos, let mark = beginningMarkerRun { result.append(mark); result.append(Run(text: " ")) }
                if i == endMarkPos, let mark = endingMarkerRun { result.append(mark); result.append(Run(text: " ")) }
            } else {
                // A space inside a unique beginning or ending is marked with it, so underlines and highlights run on.
                let prevSide = i > 0 ? side(i - 1) : nil
                let currSide = side(i)
                let within = prevSide != nil && prevSide == currSide ? currSide : nil
                let gapList = hasLists && listed.continues[i] ? listed.lists[i] : nil
                var gapRun = countMarked(Run(text: gap, list: listColor(gapList)), word: nil, phrase: continuingPhrase)
                gapRun.color = .black
                // A listed phrase's underline runs on under its spaces.
                if let gapList, options.wordLists[gapList].style.underline { gapRun.dottedUnderline = true }
                result.append(marked(gapRun, unique: within))
            }
            let wordCount = comparison.counts[word.key, default: 0]
            let wordCounted = markWords && (1...3).contains(wordCount) && marksWord[wordCount]
            let mark = phraseMarks?[i]
            let phraseCounted = mark.map { (2...4).contains($0.count) && marksPhrase[$0.count] } ?? false
            // A phrase's marker and references come once, after the last word of each run sharing its mark.
            let endsRun = phraseMarks.map { i + 1 == $0.count || $0[i + 1] != $0[i] } ?? true
            // Open the phrase once, outside any annotations on its individual words; with both ends numbered,
            // its number goes first, if its closing one shows.
            if let overlapping {
                for p in overlapping where p.words.lowerBound == i {
                    if phrase.markersOnBothEnds && phraseAutoMarkers {
                        result.append(phraseMarker(p.mark.count))
                    }
                    phraseStyles[p.mark.count].savedMarkers?.appendOpening(to: &result)
                }
            } else if phraseCounted, i == phraseStart, let mark, let marks = phraseMarks {
                var end = i
                while end + 1 < marks.count, marks[end + 1] == mark { end += 1 }
                let run = i..<end + 1
                phraseWhole = !whole.contains { $0.mark == mark && $0.words != run && $0.words.contains(run.lowerBound) && $0.words.contains(end) }
                if phraseWhole {
                    if phrase.markersOnBothEnds && phraseAutoMarkers {
                        result.append(phraseMarker(mark.count))
                    }
                    phraseStyles[mark.count].savedMarkers?.appendOpening(to: &result)
                }
            }
            let wordList = hasLists ? listed.lists[i] : nil
            if let list = wordList, let opening = openingMarker(list),
               i == 0 || !listed.continues[i] || listed.lists[i - 1] != list {
                result.append(opening)
            }
            let customWord = wordCounted ? wordStyles[wordCount].savedMarkers : nil
            customWord?.appendOpening(to: &result)
            var listedWord = Run(text: word.text, list: listColor(wordList))
            if let list = wordList { listedWord = listedWord.styled(options.wordLists[list].style) }
            let counted = countMarked(listedWord, word: wordCounted ? wordCount : nil, phrase: phraseCounted ? mark?.count : nil)
            result.append(marked(counted, unique: side(i)))
            customWord?.appendEnding(to: &result)
            continuingPhrase = phraseCounted && !endsRun ? mark?.count : nil

            // Count markers repeat the colors' meaning as numbers, for color-blind readers and black-and-white
            // printing. A word's follows the word (and its bookends); a phrase's follows the phrase's closing
            // bookend, further down, so it sits just outside it. Where a word and a phrase ending on it both
            // have one, both show; with nothing between them, the priority sets their order.
            let wordMarker = wordCounted && wordAutoMarkers ? self.wordMarker(wordCount) : nil
            let wordItem = PriorityItem.word(wordCount), phraseItem = mark.flatMap { PriorityItem.phrase($0.count) }
            if phraseMarks != nil {
                // The phrases closing after this word, innermost (latest started) first.
                let endingCounts: [Int]
                if let overlapping {
                    let closing = overlapping.filter { $0.words.upperBound == i + 1 }.sorted { $0.words.lowerBound > $1.words.lowerBound }
                    endingCounts = closing.map(\.mark.count)
                } else if phraseCounted && endsRun && phraseWhole, let mark {
                    endingCounts = [mark.count]
                } else {
                    endingCounts = []
                }
                if !endingCounts.isEmpty {
                    /// Whether a phrase ending here puts its number before the word's: when it outranks the word and
                    /// has no closing bookend or custom mark to stand behind, so the two numbers sit together.
                    func numberFirst(_ count: Int) -> Bool {
                        phraseAutoMarkers && wordMarker != nil && !(phraseStyle(count).savedMarkers?.isActive ?? false)
                            && (choose(false, true, wordItem, PriorityItem.phrase(count)) ?? true)
                    }
                    for count in endingCounts where numberFirst(count) { result.append(phraseMarker(count)) }
                    if let wordMarker { result.append(wordMarker) }
                    // Note: list ending markers go before phrase closing bookends (below).
                    var listEnd: (list: Int, key: String, start: Int)? = nil
                    if let list = wordList, !(i + 1 < listed.lists.count && listed.continues[i + 1] && listed.lists[i + 1] == list) {
                        result.append(contentsOf: listMarkers(list))
                        var start = i
                        while start > 0, listed.continues[start], listed.lists[start - 1] == list { start -= 1 }
                        let key = listKey(row, start..<i + 1, list: list)
                        listEnd = (list, key, start)
                        if options.wordLists[list].style.occurrences, let count = listOccurrences[key]?.count {
                            result.append(listOccurrenceMarker(list, count: count))
                        }
                    }
                    for count in endingCounts {
                        phraseStyle(count).savedMarkers?.appendEnding(to: &result)
                        if phraseAutoMarkers && !numberFirst(count) { result.append(phraseMarker(count)) }
                    }
                    appendReferences(
                        row: row, i: i, word: word, wordCount: wordCount, wordCounted: wordCounted,
                        mark: mark, phraseCounted: phraseCounted, endsRun: endsRun, phraseStart: phraseStart,
                        wordItem: wordItem, phraseItem: phraseItem, listEnd: listEnd, showWordRefs: showWordRefs,
                        index: index, sliceText: sliceText, result: &result, gathered: &gathered
                    )
                    previous = NSMaxRange(word.range)
                    continue
                }
            }
            if let wordMarker { result.append(wordMarker) }

            // Adjacent single-word matches each get a marker. A listed phrase gets just one, after its last
            // word, followed by its occurrence number (and, further down, its references).
            var listEnd: (list: Int, key: String, start: Int)? = nil
            if let list = wordList, !(i + 1 < listed.lists.count && listed.continues[i + 1] && listed.lists[i + 1] == list) {
                result.append(contentsOf: listMarkers(list))
                var start = i
                while start > 0, listed.continues[start], listed.lists[start - 1] == list { start -= 1 }
                let key = listKey(row, start..<i + 1, list: list)
                listEnd = (list, key, start)
                if options.wordLists[list].style.occurrences, let count = listOccurrences[key]?.count {
                    result.append(listOccurrenceMarker(list, count: count))
                }
            }

            appendReferences(
                row: row, i: i, word: word, wordCount: wordCount, wordCounted: wordCounted,
                mark: mark, phraseCounted: phraseCounted, endsRun: endsRun, phraseStart: phraseStart,
                wordItem: wordItem, phraseItem: phraseItem, listEnd: listEnd, showWordRefs: showWordRefs,
                index: index, sliceText: sliceText, result: &result, gathered: &gathered
            )
            previous = NSMaxRange(word.range)
        }
        result.append(Run(text: tailText(from: previous)))
        if beginMarkPos == row.words.count, let mark = beginningMarkerRun { result.append(mark) }
        if endMarkPos == row.words.count, let mark = endingMarkerRun { result.append(mark) }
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

    /// Appends inline or gathered cross-references for word `i` (word count, shared phrase, and word list).
    /// Only extracts the phrase's text slice when a phrase reference is actually present.
    private func appendReferences(
        row: ComparedVerse, i: Int, word: Word, wordCount: Int, wordCounted: Bool,
        mark: PhraseMark?, phraseCounted: Bool, endsRun: Bool, phraseStart: Int,
        wordItem: PriorityItem?, phraseItem: PriorityItem?,
        listEnd: (list: Int, key: String, start: Int)?, showWordRefs: Bool,
        index: Int, sliceText: (Int, Int) -> String,
        result: inout [Run], gathered: inout [(label: String, targets: [Int])]
    ) {
        let phrase = options.phraseMarking
        let wordRefs: [Int]?
        if wordCounted && showWordRefs && (2...3).contains(wordCount)
            && !(options.referencesOnlyForColoredWords && wordSlots[wordCount] == nil),
           let refs = comparison.references[word.key] {
            let filtered = refs.filter { $0 != index }
            wordRefs = filtered.isEmpty ? nil : filtered
        } else {
            wordRefs = nil
        }
        let phraseRefs: [Int]?
        if phraseCounted && endsRun && phrase.showReferences,
           let mark, !mark.others.isEmpty,
           !(phrase.referencesOnlyForColored && phraseSlot(mark.count) == nil) {
            phraseRefs = mark.others
        } else {
            phraseRefs = nil
        }
        // What the count's references were for, if any, so a list doesn't repeat them.
        var countReferences: String? = nil
        if wordRefs != nil || phraseRefs != nil {
            let phrasePair: (String, [Int])?
            if let phraseRefs {
                let startLoc = row.words[phraseStart].range.location
                let phraseText = sliceText(startLoc, NSMaxRange(word.range) - startLoc)
                phrasePair = (phraseText, phraseRefs)
            } else {
                phrasePair = nil
            }
            if let other = choose(wordRefs.map { (word.text, $0) }, phrasePair, wordItem, phraseItem) {
                countReferences = other.0
                if options.referencePlacement == .endOfVerse {
                    gathered.append((other.0, other.1))
                } else {
                    result.append(Run(text: "[", subscripted: true))
                    result.append(contentsOf: referenceRuns(other.1, from: index))
                    result.append(Run(text: "]", subscripted: true))
                }
            }
        }
        // A list word's or phrase's other verses, unless the count's references just named them.
        if let end = listEnd, options.wordLists[end.list].style.references,
           let others = listOccurrences[end.key]?.verses.filter({ $0 != index }), !others.isEmpty {
            let startLoc = row.words[end.start].range.location
            let label = sliceText(startLoc, NSMaxRange(word.range) - startLoc)
            if label != countReferences {
                if options.referencePlacement == .endOfVerse {
                    gathered.append((label, others))
                } else {
                    result.append(Run(text: "[", subscripted: true))
                    result.append(contentsOf: referenceRuns(others, from: index))
                    result.append(Run(text: "]", subscripted: true))
                }
            }
        }
    }

    /// The other verses `targets` as gray references, seen from verse `index`, separated by commas.
    private func referenceRuns(_ targets: [Int], from index: Int) -> [Run] {
        var result = [Run]()
        result.reserveCapacity(targets.count * 2)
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
        let make = {
            var runs = heading(index)
            runs.append(Run(text: " "))
            runs.append(contentsOf: verse(index))
            if options.includeNotes { runs.append(contentsOf: noteRuns(index)) }
            return Run.merged(runs)
        }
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
    var concordanceListsPhrases: Bool { comparison.unit != .words && options.concordanceOfPhrases && !options.concordanceOfWordLists }
    func concordance() -> Concordance {
        cachedConcordance.withLock { cached in
            if let cached { return cached }
            var concordance: Concordance
            if options.concordanceOfWordLists {
                // The chosen lists (the same as Word lists cards use), whether or not they mark the verses.
                concordance = Concordance(comparison, lists: options.usedLists, excluding: options.listExclusions, adding: options.listAdditions)
            } else {
                concordance = Concordance(comparison, phrases: concordanceListsPhrases)
            }
            concordance.filter(options.concordanceFilter)
            cached = concordance
            return concordance
        }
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
            markedSample(label, word: word, phrase: phrase)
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
}
