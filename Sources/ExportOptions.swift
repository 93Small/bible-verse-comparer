import AppKit

/// How Bible book names are written in exported references.
enum BookNameDisplay: String, CaseIterable, Codable, Identifiable {
    case full = "Full names"
    case shortest = "Standard Abbreviations"
    case maximum = "Limit by Letter Count"

    var id: Self { self }

    var displayName: LocalizedStringResource {
        switch self {
        case .full: "Full Names"
        case .shortest: "Standard Abbreviations"
        case .maximum: "Limit by Letter Count"
        }
    }
}

/// Settings. Swift synthesizes Codable, so a new setting needs no saving code; load saved settings with
/// `Options.decodingWithDefaults(from:)`, which tolerates missing, unknown and damaged entries.
struct Options: Equatable, Codable {
    var numberVerses = false
    var boldNumbers = false
    var singularPsalm = true
    var bookNameDisplay = BookNameDisplay.full
    /// Maximum letters after a numeric prefix when book names are limited.
    var bookNameMaxLetters = 4
    var directions = false
    /// Where the other verses sharing a word or phrase are listed.
    var referencePlacement = ReferencePlacement.afterWord
    /// Start exports with a title page (for flash cards, a title card) that has a key to the marking.
    var titlePage = false
    /// The title page's title; blank uses `defaultTitle`.
    var title = ""
    static let defaultTitle = "Compared KJV Verses"
    /// Mark words by how often they occur (colors, styles, markers, references). Shared phrases are marked
    /// when the comparison has them (see `phraseMarking`); both can be on at once.
    var markWords = true
    /// Mark shared phrases, when the comparison has found them. The comparison also finds them for phrase
    /// flash-card sides; these then work with the marking off. (Set from AppModel's `markPhrases`.)
    var markPhrases = true
    /// What counts as the same word when counting (exact spelling, word forms, or Strong's numbers).
    var wordMatching = WordMatching.exact
    var showWordReferences = true
    /// Adds ¹ ² ³ after colored words (and a key) so counts are readable without color.
    var countMarkers = false
    // Older study files omit this field and use numbers.
    private var savedMarkerPosition: MarkerPosition?
    var markerPosition: MarkerPosition {
        get { savedMarkerPosition ?? .superscript }
        set { savedMarkerPosition = newValue == .superscript ? nil : newValue }
    }

    private var savedMarkerStyle: OccurrenceMarker?
    var markerStyle: OccurrenceMarker {
        get { savedMarkerStyle ?? .numbers }
        set { savedMarkerStyle = newValue == .numbers ? nil : newValue }
    }

    /// Whether the occurrence markers (numbers or letters) are shown.
    var usesAutomaticMarkers: Bool { countMarkers }

    mutating func migrateLegacyMarkers() {
        let shown = CountStyle.legacyMarkersShown(savedStyle: savedMarkerStyle, countMarkers: countMarkers)
        styleOnce.migrateLegacyMarkers(shown: shown)
        styleTwice.migrateLegacyMarkers(shown: shown)
        styleThreeTimes.migrateLegacyMarkers(shown: shown)
        // Custom took the numbers' place, so with it on, the numbers were hidden.
        if savedMarkerStyle == .custom {
            countMarkers = false
            savedMarkerStyle = nil
        }
        phraseMarking.migrateLegacyMarkers()
    }
    /// The master switch for every color (word and phrase counts, opening and closing words, word lists),
    /// for black-and-white output; off, bold, italics and underlines stay, and each group's own color
    /// settings are kept for when it's switched back on.
    var useColors = true
    var phraseMarking = PhraseMarking()
    /// Which marking wins where two clash, highest first (see MarkingSource). Use `priority`, which
    /// always holds every kind once, whatever was saved.
    var priorityOrder = MarkingSource.defaultOrder
    var priority: [MarkingSource] { Self.normalized(priorityOrder) }
    /// `order` with each kind once, any missing ones added in their default places at the end.
    static func normalized(_ order: [MarkingSource]) -> [MarkingSource] {
        var seen = Set<MarkingSource>()
        let saved = order.filter { seen.insert($0).inserted }
        return saved + MarkingSource.defaultOrder.filter { !seen.contains($0) }
    }
    /// A marking's place in `priority`: lower is higher priority.
    func rank(_ source: MarkingSource) -> Int { priority.firstIndex(of: source) ?? MarkingSource.allCases.count }
    /// Whether `source` wins over `other` where they clash.
    func ranks(_ source: MarkingSource, above other: MarkingSource) -> Bool { rank(source) < rank(other) }

    /// Rank repeated words and shared phrases by each count (once, twice…) rather than as a whole, using
    /// `detailedPriority`. Off, every count of a kind shares the kind's place in `priority`.
    var splitCountPriorities = false
    /// The ranking with counts split, highest first; empty until first changed. Use `detailedPriority`.
    var detailedPriorityOrder = [PriorityItem]()
    /// The split ranking: as saved, else `priority` with each kind split in place; always every row once.
    var detailedPriority: [PriorityItem] {
        let base = detailedPriorityOrder.isEmpty ? priority.flatMap(\.items) : detailedPriorityOrder
        var seen = Set<PriorityItem>()
        let saved = base.filter { seen.insert($0).inserted }
        return saved + priority.flatMap(\.items).filter { !seen.contains($0) }
    }
    /// A row's place in the ranking in use: lower is higher priority.
    func rank(_ item: PriorityItem) -> Int {
        splitCountPriorities ? detailedPriority.firstIndex(of: item) ?? PriorityItem.allCases.count : rank(item.kind)
    }
    /// Whether `item` wins over `other` where they clash.
    func ranks(_ item: PriorityItem, above other: PriorityItem) -> Bool { rank(item) < rank(other) }
    /// Whether the word index lists shared phrases (found for it, marked or not) or words; words by default.
    var concordanceOfPhrases = false
    /// Whether the word index lists the words of the turned-on word lists, one section per list (over
    /// `concordanceOfPhrases`). Optional so studies saved before the choice existed still open.
    private var savedConcordanceOfWordLists: Bool?
    var concordanceOfWordLists: Bool {
        get { savedConcordanceOfWordLists ?? false }
        set { savedConcordanceOfWordLists = newValue ? true : nil }
    }
    /// The lists the word index and Word lists cards used, by id, when that was chosen apart from the
    /// lists' switches. Only read, by `adoptSavedListChoice`, so settings saved with it keep their choice.
    private var savedCardWordLists: [UUID]?
    /// Turns a choice saved by an older version into Style Only: a list that's on but wasn't chosen for the
    /// index and cards is set to Style Only. (A list chosen but switched off can't be kept: it's simply off.)
    mutating func adoptSavedListChoice() {
        guard let chosen = savedCardWordLists else { return }
        for index in wordLists.indices where wordLists[index].enabled && !chosen.contains(wordLists[index].id) {
            wordLists[index].styleOnly = true
        }
        savedCardWordLists = nil
    }
    /// Whether the word index and a Word lists card side use `list`: every list that's on, except Style Only.
    func usesList(_ list: WordList) -> Bool { list.enabled && !list.styleOnly }
    /// Puts the list `id` in the word index and Word lists cards (switching it on, not Style Only), or
    /// leaves it out of them (Style Only).
    mutating func setUsesList(_ id: UUID, _ used: Bool) {
        guard let index = wordLists.firstIndex(where: { $0.id == id }) else { return }
        if used { wordLists[index].enabled = true }
        wordLists[index].styleOnly = !used
    }
    /// The lists the word index and a Word lists card side use, as indexes into `wordLists`.
    var usedListIndices: [Int] { wordLists.indices.filter { usesList(wordLists[$0]) } }
    /// The lists the word index and Word lists cards use, in list order.
    var usedLists: [WordList] { usedListIndices.map { wordLists[$0] } }
    /// The used lists' names as one ("Faith words and Place Names"), for the word index's title; nil when
    /// none is chosen.
    var usedListsName: String? {
        let names = usedLists.map(\.name)
        return names.isEmpty ? nil : ListFormatter.localizedString(byJoining: names)
    }
    /// What the word index lists.
    enum IndexEntries: Hashable { case words, phrases, wordLists }
    var indexEntries: IndexEntries {
        get { concordanceOfWordLists ? .wordLists : concordanceOfPhrases ? .phrases : .words }
        set {
            concordanceOfWordLists = newValue == .wordLists
            concordanceOfPhrases = newValue == .phrases
        }
    }
    /// Only the word index entries containing this (ignoring case and accents); blank lists them all.
    var concordanceFilter = ""
    /// How the words that set each verse apart at its start and at its end are marked.
    var uniqueBeginning = UniqueMarking()
    var uniqueEnding = UniqueMarking(color: NSColor(srgbRed: 150/255, green: 220/255, blue: 235/255, alpha: 1))
    /// Unique endings take the beginnings' styles, color, marker and priorities (keeping their own on/off
    /// switch), so one set of settings styles both.
    var uniqueEndingMatchesBeginning = true
    /// The ending marking actually used: the beginnings' when matching them.
    var effectiveUniqueEnding: UniqueMarking {
        guard uniqueEndingMatchesBeginning else { return uniqueEnding }
        var matched = uniqueBeginning
        matched.enabled = uniqueEnding.enabled
        return matched
    }
    /// The Unique verse sections switch: on while either side is marked. Turning it on or off
    /// switches both opening and closing words, so no separate setting needs saving.
    var marksUniqueSections: Bool {
        get { uniqueBeginning.enabled || uniqueEnding.enabled }
        set {
            uniqueBeginning.enabled = newValue
            uniqueEnding.enabled = newValue
        }
    }
    @SRGBColor var blue = NSColor(srgbRed: 21/255, green: 89/255, blue: 179/255, alpha: 1)
    @SRGBColor var green = NSColor(srgbRed: 24/255, green: 129/255, blue: 74/255, alpha: 1)
    @SRGBColor var red = NSColor(srgbRed: 197/255, green: 42/255, blue: 49/255, alpha: 1)
    /// Each count's color can be switched off on its own; those words then stay black.
    var colorOnce = true, colorTwice = true, colorThreeTimes = true
    /// The word counts (1, 2, 3) left unmarked on the Compare tab: no color, style, markers or references.
    /// Separate from the color checkboxes, which only take the color away. Older settings have none.
    private var savedUnmarkedWordCounts: [Int]?
    /// Whether words used `count` times are marked (once to three times; more are never marked).
    func marksWordCount(_ count: Int) -> Bool { (1...3).contains(count) && !(savedUnmarkedWordCounts ?? []).contains(count) }
    mutating func setMarksWordCount(_ count: Int, _ marked: Bool) {
        var unmarked = Set(savedUnmarkedWordCounts ?? [])
        if marked { unmarked.remove(count) } else { unmarked.insert(count) }
        savedUnmarkedWordCounts = unmarked.isEmpty ? nil : unmarked.sorted()
    }
    /// Bold, italics and a double underline for each count, whether or not colors are on. (The single
    /// underline is the unique beginnings and endings.)
    var styleOnce = CountStyle(), styleTwice = CountStyle(), styleThreeTimes = CountStyle()
    /// Whether counts are shown by coloring the text or by highlighting it (black text on a color).
    var colorStyle = ColorStyle.text
    /// Highlight colors, in the same families as the text colors: the standard highlighter blue, green
    /// and pink.
    @SRGBColor var highlightOnce = NSColor(srgbRed: 166/255, green: 211/255, blue: 255/255, alpha: 1)
    @SRGBColor var highlightTwice = NSColor(srgbRed: 182/255, green: 235/255, blue: 165/255, alpha: 1)
    @SRGBColor var highlightThreeTimes = NSColor(srgbRed: 255/255, green: 179/255, blue: 203/255, alpha: 1)
    /// How opaque the highlights are, from `highlightOpacityRange`; 1 is solid. One value covers every
    /// highlight unless `separateHighlightOpacities` is on, when each count uses its own.
    var highlightOpacity = 1.0, separateHighlightOpacities = false
    var highlightOnceOpacity = 1.0, highlightTwiceOpacity = 1.0, highlightThreeTimesOpacity = 1.0
    static let highlightOpacityRange = 0.1...1.0

    /// The opacity a count's highlight actually uses (unclamped).
    func opacity(separate: Double) -> Double { separateHighlightOpacities ? separate : highlightOpacity }
    /// Words and phrases to highlight, each list in its own color. The first list containing a word wins.
    var wordLists = [WordList]()
    /// The user's notes, by verse reference ("John 3:16"), so a note follows its verse into any list and
    /// translation. Shown under the verse in exports and on the backs of its flash cards. Like word lists,
    /// they're the user's content and survive Reset All Settings.
    var verseNotes = [String: String]()
    /// Words the word lists leave unmarked in particular verses, where the context gives them another
    /// meaning (a list of animals and "bear" in "bear fruit"): by verse reference, the words' lowercased
    /// spellings, sorted. Like the notes, they follow the verse into any list and translation and survive
    /// Reset All Settings.
    var listExclusions = [String: [String]]()
    /// Whether the word lists leave the word spelled `form` (lowercased) unmarked in the verse `reference`.
    func excludesFromLists(_ form: String, in reference: String) -> Bool {
        listExclusions[reference]?.contains(form) ?? false
    }
    /// Leaves the word spelled `form` unmarked by the word lists in the verse `reference` (dropping any
    /// list it was marked as by hand there), or (`excluded` false) marked again.
    mutating func setExcludedFromLists(_ form: String, in reference: String, _ excluded: Bool) {
        var forms = Set(listExclusions[reference] ?? [])
        if excluded { forms.insert(form); setAddedToList(form, in: reference, nil) } else { forms.remove(form) }
        listExclusions[reference] = forms.isEmpty ? nil : forms.sorted()
    }
    /// Words marked by hand as a word list's in particular verses, where the context makes them the list's
    /// word though the list doesn't hold them everywhere ("bear" as an animal in 2 Kings 2:24): by verse
    /// reference, each lowercased spelling's list (by id). Kept like `listExclusions`.
    var listAdditions = [String: [String: UUID]]()
    /// The list (by id) the word spelled `form` is marked as by hand in the verse `reference`.
    func addedList(_ form: String, in reference: String) -> UUID? {
        listAdditions[reference]?[form]
    }
    /// Marks the word spelled `form` as the list `list`'s in the verse `reference` (no longer left
    /// unmarked there), or with nil drops the mark.
    mutating func setAddedToList(_ form: String, in reference: String, _ list: UUID?) {
        var forms = listAdditions[reference] ?? [:]
        forms[form] = list
        listAdditions[reference] = forms.isEmpty ? nil : forms
        if list != nil, var excluded = listExclusions[reference], let at = excluded.firstIndex(of: form) {
            excluded.remove(at: at)
            listExclusions[reference] = excluded.isEmpty ? nil : excluded
        }
    }
    /// Whether exports show the verse notes.
    var includeNotes = true
    /// Leave out the cross-references of words whose count color is switched off (one color, or all).
    var referencesOnlyForColoredWords = true
    var htmlSize = 12.0, pdfSize = 12.0, rtfSize = 12.0
    var pdfFrontSize = 12.0, pdfBackSize = 12.0
    /// The font family of PDF exports (verses, flash cards and word indexes); bold and italic come from the
    /// same family. A family that isn't installed falls back to Times New Roman.
    var pdfFont = Options.defaultPDFFont
    static let defaultPDFFont = "Times New Roman"
    /// Fonts offered first in the font menu: book faces that print well, where installed.
    static let suggestedPDFFonts = ["Times New Roman", "Georgia", "Palatino", "Baskerville", "Hoefler Text",
                                    "Charter", "Iowan Old Style", "Helvetica Neue", "Avenir Next", "Optima", "Gill Sans"]
    var ankiFrontSize = 22.0, ankiBackSize = 22.0
    /// With a phrase comparison, how verses on flash cards (Verse text, Verse with reference) are colored: by
    /// their shared phrases, like the verse exports, or by how often each word occurs.
    var flashcardVerseColoring = FlashcardVerseColoring.phrases
    var cardFrontContent = CardContent.verseReference
    var cardBackContent = CardContent.verseText
    var cardPhraseCounts = CardPhraseCounts()
    var cardWordCounts = CardWordCounts()
    /// The side that decides what each card is about: a word- or phrase-based side (the front, when both
    /// are), otherwise the front, which makes one card per verse.
    var cardFocus: CardContent { cardFrontContent.isFocused ? cardFrontContent : cardBackContent.isFocused ? cardBackContent : cardFrontContent }
    var htmlLinks = false, pdfLinks = false, rtfLinks = true
    /// Verse PDFs default to Letter; flash-card PDFs default to the custom card dimensions.
    var customPage = false, flashcardCustomPage = true, width = 5.0, height = 3.0
    var flashcards = false, centerFlashcards = true, flashcardScaling = FlashcardScaling.off, ignoreSizesWhenScaling = false, allowBreaks = false
    /// PDF background images, as BackgroundStore names: `backgroundImage` goes on every page (flash-card
    /// fronts too); `backBackgroundImage` on flash-card backs when they don't share the front's image.
    var backgroundImage: String? = nil, backBackgroundImage: String? = nil
    var sameBackgroundBothSides = true
    /// How background images are sized. A new setting name (the old vector-only "backgroundScaling" is
    /// ignored when loading), so photos stay at their actual size for people who never chose otherwise.
    var backgroundFit = BackgroundFit.actualSize
    /// An outline of color around each letter of PDF text, so it reads clearly over background images.
    /// Transparency 0 is a solid outline, 1 invisible; thickness is how far it reaches beyond a thin base
    /// border, and softness how blurred its outer edge is, both in points.
    var textOutline = false
    var outlineTransparency = 0.4, outlineThickness = 0.0, outlineSoftness = 3.0
    /// Whether the outline uses `outlineColor` or a color picked per text color for the most contrast.
    var outlineColorMode = OutlineColorMode.custom
    @SRGBColor var outlineColor = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    static let outlineThicknessRange = 0.0...10.0, outlineSoftnessRange = 0.0...32.0
    /// How many rings of fading color a soft edge has for each point it reaches (see SoftnessRings):
    /// more is smoother, fewer is quicker. Each side has its own.
    var outlineSoftnessResolution = Options.defaultSoftnessResolution, backOutlineSoftnessResolution = Options.defaultSoftnessResolution
    static let outlineSoftnessResolutionRange = 0.5...8.0, defaultSoftnessResolution = 2.5
    /// With flash cards, whether the backs use the outline above (the front's) or their own, below.
    var sameOutlineBothSides = true
    /// Flash-card backs' own outline, used when `sameOutlineBothSides` is off; like the front's settings.
    var backTextOutline = false
    var backOutlineTransparency = 0.4, backOutlineThickness = 0.0, backOutlineSoftness = 3.0
    var backOutlineColorMode = OutlineColorMode.custom
    @SRGBColor var backOutlineColor = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

    /// One side's outline settings, gathered: the front's (and every page that isn't a flash card's back),
    /// or with flash cards the back's.
    struct Outline: Equatable {
        var enabled: Bool, transparency: Double, thickness: Double, softness: Double, resolution: Double
        var colorMode: OutlineColorMode, color: NSColor
    }
    var frontOutline: Outline {
        Outline(enabled: textOutline, transparency: outlineTransparency, thickness: outlineThickness, softness: outlineSoftness,
                resolution: outlineSoftnessResolution, colorMode: outlineColorMode, color: outlineColor)
    }
    var backOutline: Outline {
        guard flashcards, !sameOutlineBothSides else { return frontOutline }
        return Outline(enabled: backTextOutline, transparency: backOutlineTransparency, thickness: backOutlineThickness,
                       softness: backOutlineSoftness, resolution: backOutlineSoftnessResolution,
                       colorMode: backOutlineColorMode, color: backOutlineColor)
    }
    /// Gives the backs their own outline, starting as a copy of the front's so nothing changes until edited.
    mutating func separateBackOutline() {
        backTextOutline = textOutline; backOutlineTransparency = outlineTransparency
        backOutlineThickness = outlineThickness; backOutlineSoftness = outlineSoftness
        backOutlineSoftnessResolution = outlineSoftnessResolution
        backOutlineColorMode = outlineColorMode; backOutlineColor = outlineColor
        sameOutlineBothSides = false
    }
    var usesCustomPage: Bool { flashcards ? flashcardCustomPage : customPage }
    /// PNG pages are transparent unless this is on; then they have the PDF's background images. Optional
    /// so studies saved before the choice existed still open (as transparent).
    private var savedPNGBackground: Bool?
    var pngBackground: Bool {
        get { savedPNGBackground ?? false }
        set { savedPNGBackground = newValue ? true : nil }
    }
    /// The same for SVG pages, which embed the background image in each page.
    private var savedSVGBackground: Bool?
    var svgBackground: Bool {
        get { savedSVGBackground ?? false }
        set { savedSVGBackground = newValue ? true : nil }
    }
    /// Whether pages saved as `format` (PNG or SVG) have a background image.
    func pageImagesHaveBackground(_ format: ExportKind) -> Bool {
        format == .png ? pngBackground : format == .svg ? svgBackground : false
    }
    /// These settings for pages saved as `format`: PNG and SVG pages leave out the background images
    /// (transparent) unless that format is set to have them.
    func forPages(_ format: ExportKind) -> Options {
        format.isPageImages && !pageImagesHaveBackground(format) ? transparent : self
    }
    /// These settings for PNG pages: the same layout with nothing behind the text, so the page is transparent.
    var transparent: Options {
        var options = self
        options.backgroundImage = nil
        options.backBackgroundImage = nil
        return options
    }
    var pageSize: CGSize { usesCustomPage ? CGSize(width: width * 72, height: height * 72) : CGSize(width: 612, height: 792) }
}
extension Options {
    /// A reference written with the selected Psalm wording and book-name length.
    func reference(for verse: Verse) -> String {
        "\(displayedBookName(verse.book)) \(verse.chapter):\(verse.number)"
    }

    func displayedBookName(_ original: String) -> String {
        let book = singularPsalm && original == "Psalms" ? "Psalm" : original
        switch bookNameDisplay {
        case .full:
            return book
        case .shortest:
            return Self.shortBookNames[bookKey(book)] ?? Self.limitedBookName(book, letters: 3)
        case .maximum:
            return Self.limitedBookName(book, letters: max(1, bookNameMaxLetters))
        }
    }

    /// Familiar compact forms. A custom Bible book not in this table gets a readable three-letter fallback.
    private static let shortBookNames: [String: String] = [
        "genesis": "Gen", "exodus": "Ex", "leviticus": "Lev", "numbers": "Num", "deuteronomy": "Deut",
        "joshua": "Josh", "judges": "Judg", "ruth": "Ruth", "1samuel": "1 Sam", "2samuel": "2 Sam",
        "1kings": "1 Kgs", "2kings": "2 Kgs", "1chronicles": "1 Chr", "2chronicles": "2 Chr",
        "ezra": "Ezra", "nehemiah": "Neh", "esther": "Est", "job": "Job", "psalm": "Ps", "psalms": "Ps",
        "proverbs": "Prov", "ecclesiastes": "Eccl", "songofsolomon": "Song", "isaiah": "Isa",
        "jeremiah": "Jer", "lamentations": "Lam", "ezekiel": "Ezek", "daniel": "Dan", "hosea": "Hos",
        "joel": "Joel", "amos": "Amos", "obadiah": "Obad", "jonah": "Jonah", "micah": "Mic",
        "nahum": "Nah", "habakkuk": "Hab", "zephaniah": "Zeph", "haggai": "Hag",
        "zechariah": "Zech", "malachi": "Mal", "matthew": "Matt", "mark": "Mark", "luke": "Luke",
        "john": "Jn", "acts": "Acts", "romans": "Rom", "1corinthians": "1 Cor", "2corinthians": "2 Cor",
        "galatians": "Gal", "ephesians": "Eph", "philippians": "Phil", "colossians": "Col",
        "1thessalonians": "1 Thess", "2thessalonians": "2 Thess", "1timothy": "1 Tim", "2timothy": "2 Tim",
        "titus": "Titus", "philemon": "Phlm", "hebrews": "Heb", "james": "Jas", "1peter": "1 Pet",
        "2peter": "2 Pet", "1john": "1 Jn", "2john": "2 Jn", "3john": "3 Jn", "jude": "Jude",
        "revelation": "Rev",
    ]

    /// Limits alphabetic characters while preserving a leading ordinal number and avoiding trailing spaces.
    private static func limitedBookName(_ book: String, letters: Int) -> String {
        let prefix = book.prefix { $0.isNumber || $0.isWhitespace }
        let name = book.dropFirst(prefix.count)
        var used = 0
        let shortened = name.prefix { character in
            if character.isLetter {
                guard used < letters else { return false }
                used += 1
            }
            return true
        }
        let result = String(prefix + shortened).trimmingCharacters(in: .whitespaces)
        return result.isEmpty ? book : result
    }

    /// Loads saved settings: a setting missing from `data` keeps its default, unknown settings are ignored,
    /// and a damaged entry falls back to its default without losing the others.
    /// Saved settings' earlier names and their current ones: the text shadow became the text outline.
    static let renamedKeys = [
        "textShadow": "textOutline", "shadowTransparency": "outlineTransparency", "shadowSize": "outlineThickness",
        "shadowFade": "outlineSoftness", "shadowColorMode": "outlineColorMode", "shadowColor": "outlineColor",
    ]
    static func decodingWithDefaults(from data: Data) -> Options? {
        // Saved shared-phrase settings fill their gaps from the earlier phrase defaults (colored, plain,
        // unnumbered), not today's, so older settings and studies look as they did.
        var base = Options()
        guard var saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if saved["phraseMarking"] != nil { base.phraseMarking = .legacy }
        guard let defaults = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any] else { return nil }
        func decode(_ values: [String: Any]) -> Options? {
            guard let data = try? JSONSerialization.data(withJSONObject: values),
                  var options = try? JSONDecoder().decode(Options.self, from: data) else { return nil }
            options.migrateLegacyMarkers()
            return options
        }
        /// Saved groups of settings (such as a count's style) keep their saved entries and take defaults
        /// for any added since.
        func merge(_ defaultValue: Any, _ savedValue: Any) -> Any {
            guard let defaultGroup = defaultValue as? [String: Any], let savedGroup = savedValue as? [String: Any] else { return savedValue }
            return defaultGroup.merging(savedGroup, uniquingKeysWith: merge)
        }
        // Settings saved under an earlier name carry over to the new one.
        for (old, new) in renamedKeys where saved[new] == nil {
            if let value = saved.removeValue(forKey: old) { saved[new] = value }
        }
        saved = saved.reduce(into: [:]) { result, entry in result[entry.key] = defaults[entry.key].map { merge($0, entry.value) } ?? entry.value }
        if let options = decode(defaults.merging(saved) { _, saved in saved }) { return options }
        // Something is damaged: take the saved entries one at a time, keeping each that still decodes.
        var merged = defaults
        for (key, value) in saved {
            var trial = merged
            trial[key] = value
            if decode(trial) != nil { merged = trial }
        }
        return decode(merged)
    }
}

/// An NSColor saved as its sRGB components `[red, green, blue]`, so Options can use synthesized Codable.
@propertyWrapper struct SRGBColor: Codable, Equatable {
    var wrappedValue: NSColor
    init(wrappedValue: NSColor) { self.wrappedValue = wrappedValue }
    init(from decoder: Decoder) throws {
        let rgb = try decoder.singleValueContainer().decode([Double].self)
        guard rgb.count == 3 else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Expected [red, green, blue]")) }
        wrappedValue = NSColor(srgbRed: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1)
    }
    func encode(to encoder: Encoder) throws {
        let color = wrappedValue.usingColorSpace(.sRGB) ?? .black
        var container = encoder.singleValueContainer()
        try container.encode([color.redComponent, color.greenComponent, color.blueComponent].map(Double.init))
    }
}
