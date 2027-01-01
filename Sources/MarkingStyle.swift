import AppKit

enum MarkerPosition: String, Codable, Sendable {
    case superscript, `subscript`
}

enum OccurrenceMarker: String, Codable, Sendable {
    case numbers, letters
    /// Only in older settings: custom superscripts and subscripts in place of the numbers. They're now
    /// each count's own markers; loading converts this to numbers (see `CountStyle.migrateLegacyMarkers`).
    case custom

    func text(for count: Int) -> String {
        guard self == .letters, (1...4).contains(count) else { return String(count) }
        return ["A", "B", "C", "D"][count - 1]
    }
}

enum ColorStyle: String, CaseIterable, Codable, Identifiable {
    /// Offered after "Color": the text itself, or the background behind it.
    case text = "Text"
    case highlight = "Background"
    var id: Self { self }
}

/// Where the other verses sharing a word or phrase are listed: right after it, or gathered at the end of
/// its verse (labeled with the word or phrase), which keeps the verse itself easier to read.
enum ReferencePlacement: String, CaseIterable, Codable, Identifiable {
    case afterWord = "After each word"
    case endOfVerse = "At the end of the verse"
    var id: Self { self }
}

enum OutlineColorMode: String, CaseIterable, Codable, Identifiable {
    case custom = "Custom color"
    /// Black or white, whichever contrasts more with each piece of text (so dark text gets a light outline).
    case contrasting = "Contrast with text"
    var id: Self { self }

    /// Black or white, whichever has the higher WCAG contrast ratio against `text`.
    static func contrasting(with text: NSColor) -> NSColor {
        let rgb = text.usingColorSpace(.sRGB) ?? .black
        func linear(_ c: CGFloat) -> CGFloat { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let luminance = 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent) + 0.0722 * linear(rgb.blueComponent)
        // Contrast against black is (L + 0.05) / 0.05, against white 1.05 / (L + 0.05).
        return (luminance + 0.05) / 0.05 >= 1.05 / (luminance + 0.05) ? .black : .white
    }
}

/// The kinds of marking a word can have. `Options.priorityOrder` ranks them: when two want the same text
/// color, underline, or count number and other verses, the higher one's shows; overlapping backgrounds
/// blend with the higher one on top. Bold and italics always combine.
enum MarkingSource: String, CaseIterable, Codable, Identifiable {
    case lists = "Word lists", opening = "Opening words", closing = "Closing words", phrases = "Shared phrases", words = "Word frequency"
    var id: Self { self }
    var title: String { rawValue }
    static let defaultOrder: [MarkingSource] = [.lists, .opening, .closing, .phrases, .words]
    /// This kind split by count (with "Rank each count separately"): words once, twice and three times;
    /// phrases twice, three and four times. Lists and opening/closing words stay whole.
    var items: [PriorityItem] {
        switch self {
        case .lists: [.lists]
        case .opening: [.opening]
        case .closing: [.closing]
        case .words: [.wordsOnce, .wordsTwice, .wordsThreeTimes]
        case .phrases: [.phrasesTwice, .phrasesThreeTimes, .phrasesFourTimes]
        }
    }
}

/// One row of the priority ranking when counts are ranked separately: a kind of marking, with repeated
/// words and shared phrases split by how many times they're used.
enum PriorityItem: String, CaseIterable, Codable, Identifiable {
    case lists, opening, closing
    case wordsOnce, wordsTwice, wordsThreeTimes
    case phrasesTwice, phrasesThreeTimes, phrasesFourTimes
    var id: Self { self }

    var kind: MarkingSource {
        switch self {
        case .lists: .lists
        case .opening: .opening
        case .closing: .closing
        case .wordsOnce, .wordsTwice, .wordsThreeTimes: .words
        case .phrasesTwice, .phrasesThreeTimes, .phrasesFourTimes: .phrases
        }
    }
    var title: String {
        switch self {
        case .lists, .opening, .closing: kind.title
        case .wordsOnce: "Word frequency · once"
        case .wordsTwice: "Word frequency · twice"
        case .wordsThreeTimes: "Word frequency · 3 times"
        case .phrasesTwice: "Shared phrases · twice"
        case .phrasesThreeTimes: "Shared phrases · 3 times"
        case .phrasesFourTimes: "Shared phrases · 4 times"
        }
    }
    /// Dense index (0..<allCases.count) for O(1) array-backed rank lookups.
    var denseIndex: Int {
        switch self {
        case .lists: 0
        case .opening: 1
        case .closing: 2
        case .wordsOnce: 3
        case .wordsTwice: 4
        case .wordsThreeTimes: 5
        case .phrasesTwice: 6
        case .phrasesThreeTimes: 7
        case .phrasesFourTimes: 8
        }
    }

    /// The row for a word used `count` times (once to three times), or a phrase shared `count` times (two to four).
    static func word(_ count: Int) -> PriorityItem? {
        switch count {
        case 1: .wordsOnce
        case 2: .wordsTwice
        case 3: .wordsThreeTimes
        default: nil
        }
    }
    static func phrase(_ count: Int) -> PriorityItem? {
        switch count {
        case 2: .phrasesTwice
        case 3: .phrasesThreeTimes
        case 4: .phrasesFourTimes
        default: nil
        }
    }
}

/// How a verse's unique beginning (or ending) is marked: the words that set it apart from the others.
struct UniqueMarking: Equatable, Codable {
    var enabled = true
    var underline = true, bold = false, italic = false, colored = false
    @SRGBColor var color = NSColor(srgbRed: 255/255, green: 214/255, blue: 102/255, alpha: 1)
    /// Whether `color` colors the words themselves or goes behind them.
    var colorStyle = ColorStyle.highlight
    /// The mark after a unique beginning (before a unique ending), such as "/".
    var showMarker = true
    var marker = "/"

    static let maximumMarkerLength = 8
    /// The marker to show, or nil when it's off or blank. Long markers are cut to `maximumMarkerLength`.
    var shownMarker: String? {
        let trimmed = marker.trimmingCharacters(in: .whitespacesAndNewlines)
        return enabled && showMarker && !trimmed.isEmpty ? String(trimmed.prefix(Self.maximumMarkerLength)) : nil
    }
}

/// Optional annotations shared by frequency settings and word lists.
struct CustomMarkers: Codable, Equatable, Sendable {
    var bookends = WordList.Bookends()
    var superscriptText: String?
    var subscriptText: String?

    var isActive: Bool {
        bookends.enabled || superscriptText?.isEmpty == false || subscriptText?.isEmpty == false
    }
}

/// How the words of one count are styled, on top of (or instead of) their color.
struct CountStyle: Equatable, Codable, Sendable {
    var bold = false, italic = false, underline = false
    // Older studies have no custom markers. Keep the empty style equivalent to plain.
    var savedMarkers: CustomMarkers? = nil
    var markers: CustomMarkers {
        get { savedMarkers ?? CustomMarkers() }
        set { savedMarkers = newValue == CustomMarkers() ? nil : newValue }
    }

    /// Text before and after each word or phrase of this count, like "[" and "]". A style of its own, like
    /// bold, so it shows whatever the occurrence markers are. Older studies have none.
    private var savedBookends: WordList.Bookends? = nil
    var bookends: WordList.Bookends {
        get { savedBookends ?? WordList.Bookends() }
        set { savedBookends = newValue == WordList.Bookends() ? nil : newValue }
    }

    /// The style as drawn: its markers (bookends, superscript, subscript), which show like bold does,
    /// whatever the occurrence markers are.
    var displayed: CountStyle {
        var style = self
        style.markers.bookends = bookends
        return style
    }
    /// Whether this count has bookends, a superscript or a subscript.
    var hasMarkers: Bool { displayed.markers.isActive }

    /// Bookends, superscripts and subscripts used to be "Custom" occurrence markers, shown only while that
    /// style was chosen. They're the count's own now: kept (bookends switched on) if they were showing,
    /// and otherwise cleared (bookends kept, off), so nothing appears that wasn't shown before.
    mutating func migrateLegacyMarkers(shown: Bool) {
        if markers.bookends != WordList.Bookends() {
            var moved = markers.bookends
            moved.enabled = moved.enabled && shown
            if savedBookends == nil { bookends = moved }
            markers.bookends = WordList.Bookends()
        }
        if !shown {
            markers.superscriptText = nil
            markers.subscriptText = nil
        }
    }

    /// The custom markers' fate for a group with these occurrence-marker settings: shown before if
    /// the style was Custom and the markers on, or (oldest settings, with no style saved) always.
    static func legacyMarkersShown(savedStyle: OccurrenceMarker?, countMarkers: Bool) -> Bool {
        switch savedStyle {
        case nil: true
        case .custom: countMarkers
        default: false
        }
    }

    static let plain = CountStyle()
    /// A plain style with its bookends on (shared phrases' default).
    static let bookended: CountStyle = {
        var style = CountStyle()
        style.bookends.enabled = true
        return style
    }()
}


/// How shared phrases are marked: like word counts, with their own colors (text or highlight), styles,
/// count markers and cross-references, so words and phrases can be marked at the same time.
struct PhraseMarking: Equatable, Codable {
    /// Highlights by default, so phrases show behind word colors when both are marked.
    var colorStyle = ColorStyle.highlight
    // Families of their own (orange, teal, purple), so a phrase never shares a color with a word count
    // (blue, green, red), as text or as highlight.
    @SRGBColor var twice = NSColor(srgbRed: 178/255, green: 94/255, blue: 0/255, alpha: 1)
    @SRGBColor var threeTimes = NSColor(srgbRed: 0/255, green: 122/255, blue: 122/255, alpha: 1)
    @SRGBColor var fourTimes = NSColor(srgbRed: 124/255, green: 58/255, blue: 160/255, alpha: 1)
    @SRGBColor var highlightTwice = NSColor(srgbRed: 255/255, green: 214/255, blue: 165/255, alpha: 1)
    @SRGBColor var highlightThreeTimes = NSColor(srgbRed: 160/255, green: 226/255, blue: 215/255, alpha: 1)
    @SRGBColor var highlightFourTimes = NSColor(srgbRed: 215/255, green: 187/255, blue: 255/255, alpha: 1)
    var opacity = 1.0, separateOpacities = false
    var twiceOpacity = 1.0, threeTimesOpacity = 1.0, fourTimesOpacity = 1.0
    /// Off by default: phrases are shown by their bookends and numbers, leaving color to the words.
    var colorTwice = false, colorThreeTimes = false, colorFourTimes = false
    /// The phrase counts (2, 3, 4) left unmarked on the Compare tab, apart from the color checkboxes.
    /// Older settings have none.
    private var savedUnmarkedCounts: [Int]?
    /// Whether phrases shared `count` times are marked (two to four times; others never are).
    func marksCount(_ count: Int) -> Bool { (2...PhraseMark.mostListed).contains(count) && !(savedUnmarkedCounts ?? []).contains(count) }
    mutating func setMarksCount(_ count: Int, _ marked: Bool) {
        var unmarked = Set(savedUnmarkedCounts ?? [])
        if marked { unmarked.remove(count) } else { unmarked.insert(count) }
        savedUnmarkedCounts = unmarked.isEmpty ? nil : unmarked.sorted()
    }
    /// Bold, italics and a thick underline per count. (Word counts underline double, unique parts single.)
    /// Bookended by default, so each phrase's start and end show.
    var styleTwice = CountStyle.bookended, styleThreeTimes = CountStyle.bookended, styleFourTimes = CountStyle.bookended
    var countMarkers = true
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

    /// Whether every shared phrase a word belongs to gets its bookends, custom marks and occurrence number,
    /// overlapping ones and ones inside longer ones too; off, only the longest gets them, as the colors do.
    /// Older settings have none: on.
    private var savedShowsOverlaps: Bool?
    var showsOverlaps: Bool {
        get { savedShowsOverlaps ?? true }
        set { savedShowsOverlaps = newValue ? nil : false }
    }
    /// Whether a phrase's occurrence number goes at its start too (before its opening bookend), not only at
    /// its end, so the two ends of each phrase can be matched up. On by default; older settings have none: off.
    private var savedMarkersOnBothEnds: Bool? = true
    var markersOnBothEnds: Bool {
        get { savedMarkersOnBothEnds ?? false }
        set { savedMarkersOnBothEnds = newValue ? true : nil }
    }

    /// The defaults before phrases were bookended and numbered at both ends by default: colored, plain,
    /// unnumbered. Settings saved then take these for anything they leave out, so they look as they did.
    static var legacy: PhraseMarking {
        var marking = PhraseMarking()
        marking.colorTwice = true; marking.colorThreeTimes = true; marking.colorFourTimes = true
        marking.styleTwice = .plain; marking.styleThreeTimes = .plain; marking.styleFourTimes = .plain
        marking.countMarkers = false
        marking.markersOnBothEnds = false
        marking.referencesOnlyForColored = true
        return marking
    }

    mutating func migrateLegacyMarkers() {
        let shown = CountStyle.legacyMarkersShown(savedStyle: savedMarkerStyle, countMarkers: countMarkers)
        styleTwice.migrateLegacyMarkers(shown: shown)
        styleThreeTimes.migrateLegacyMarkers(shown: shown)
        styleFourTimes.migrateLegacyMarkers(shown: shown)
        // Custom took the numbers' place, so with it on, the numbers were hidden.
        if savedMarkerStyle == .custom {
            countMarkers = false
            savedMarkerStyle = nil
        }
    }
    /// With phrase colors off by default, references show for every phrase unless chosen otherwise.
    var showReferences = true, referencesOnlyForColored = false

    func opacity(separate: Double) -> Double { separateOpacities ? separate : opacity }
}

/// A named set of marking settings (colors, styles, count numbers, references, opening and closing words,
/// priorities), to switch between ways of marking at once, such as one for reading and one for printing.
/// Output, flash-card and page settings, and word lists, aren't part of a style.
struct MarkingStyle: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    /// The settings the style was saved from; only the marking ones are used.
    var options: Options

    /// Saved styles, read leniently: each style's settings load like the app's own (defaults for settings
    /// added since, earlier names carried over), and a damaged style is skipped rather than losing them all.
    static func decodingSaved(from data: Data) -> [MarkingStyle] {
        guard let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return entries.compactMap { entry in
            guard let name = entry["name"] as? String,
                  let settings = entry["options"].flatMap({ try? JSONSerialization.data(withJSONObject: $0) }),
                  let options = Options.decodingWithDefaults(from: settings) else { return nil }
            let id = (entry["id"] as? String).flatMap(UUID.init(uuidString:)) ?? UUID()
            return MarkingStyle(id: id, name: name, options: options)
        }
    }

    /// The styles that come with the app.
    static let builtIn: [MarkingStyle] = {
        // Stable preset IDs keep existing selections recognizable across launches.
        func presetID(_ number: UInt8) -> UUID {
            UUID(uuid: (0x6C, 0x1E, 0x0D, 0x62, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, number))
        }
        let standard = Options()
        var reading = standard
        reading.showWordReferences = false
        reading.phraseMarking.showReferences = false
        reading.uniqueBeginning.showMarker = false
        reading.uniqueEnding.showMarker = false
        var endNotes = standard
        endNotes.referencePlacement = .endOfVerse
        var highlighter = standard
        highlighter.colorStyle = .highlight
        highlighter.phraseMarking.colorStyle = .highlight
        var print = standard
        print.useColors = false
        print.countMarkers = true
        print.phraseMarking.countMarkers = true
        // Without colors, bookends show where each shared phrase starts and ends.
        print.phraseMarking.styleTwice.bookends.enabled = true
        print.phraseMarking.styleThreeTimes.bookends.enabled = true
        print.phraseMarking.styleFourTimes.bookends.enabled = true
        var contrast = reading
        contrast.useColors = false
        contrast.countMarkers = true
        contrast.styleOnce.bold = true
        contrast.styleTwice.underline = true
        contrast.styleThreeTimes.bold = true
        contrast.styleThreeTimes.underline = true

        var minimal = reading
        minimal.marksUniqueSections = false
        minimal.colorOnce = false
        minimal.colorThreeTimes = false
        minimal.phraseMarking.countMarkers = false
        minimal.phraseMarking.styleTwice = .plain
        minimal.phraseMarking.styleThreeTimes = .plain
        minimal.phraseMarking.styleFourTimes = .plain

        var memorization = reading
        memorization.markWords = false
        memorization.marksUniqueSections = true
        memorization.uniqueBeginning.bold = true
        memorization.uniqueEndingMatchesBeginning = true
        memorization.phraseMarking.countMarkers = false
        return [
            MarkingStyle(id: presetID(1), name: "Standard", options: standard),
            MarkingStyle(id: presetID(2), name: "Easy reading (no references or dividers)", options: reading),
            MarkingStyle(id: presetID(3), name: "Other verses at the end of each verse", options: endNotes),
            MarkingStyle(id: presetID(4), name: "Highlighter", options: highlighter),
            MarkingStyle(id: presetID(5), name: "Print (black and white, count numbers)", options: print),
            MarkingStyle(id: presetID(6), name: String(localized: "High Contrast"), options: contrast),
            MarkingStyle(id: presetID(7), name: String(localized: "Minimal Markings"), options: minimal),
            MarkingStyle(id: presetID(8), name: String(localized: "Memorization"), options: memorization),
        ]
    }()
}

extension Options {
    /// These settings with the marking of `style` (everything a MarkingStyle covers) in place of their own.
    func withMarking(from style: Options) -> Options {
        var result = self
        for group in Self.markingGroups { group.copy(&result, style) }
        return result
    }

    /// What a marking style covers, in groups a person would recognize, each copying its settings from a
    /// style. A style is all of them; a changed marking is described by the groups that differ.
    static let markingGroups: [(name: String, copy: @Sendable (inout Options, Options) -> Void)] = [
        ("colors on or off", { $0.useColors = $1.useColors }),
        ("word colors", { result, style in
            result.markWords = style.markWords
            result.colorStyle = style.colorStyle
            result.blue = style.blue; result.green = style.green; result.red = style.red
            result.colorOnce = style.colorOnce; result.colorTwice = style.colorTwice; result.colorThreeTimes = style.colorThreeTimes
            result.highlightOnce = style.highlightOnce; result.highlightTwice = style.highlightTwice; result.highlightThreeTimes = style.highlightThreeTimes
            result.highlightOpacity = style.highlightOpacity
            result.separateHighlightOpacities = style.separateHighlightOpacities
            result.highlightOnceOpacity = style.highlightOnceOpacity
            result.highlightTwiceOpacity = style.highlightTwiceOpacity
            result.highlightThreeTimesOpacity = style.highlightThreeTimesOpacity
        }),
        ("word styles", { result, style in
            result.styleOnce = style.styleOnce; result.styleTwice = style.styleTwice; result.styleThreeTimes = style.styleThreeTimes
        }),
        ("occurrence markers", { result, style in
            result.countMarkers = style.countMarkers
            result.markerStyle = style.markerStyle
            result.markerPosition = style.markerPosition
        }),
        ("cross-references", { result, style in
            result.showWordReferences = style.showWordReferences
            result.referencesOnlyForColoredWords = style.referencesOnlyForColoredWords
            result.referencePlacement = style.referencePlacement
            result.directions = style.directions
        }),
        ("shared phrases", { result, style in
            // Whether phrases are marked follows the comparison, so a style keeps how they look but not that
            // switch, nor whether overlapping phrases are shown (a Compare tab choice).
            let markPhrases = result.markPhrases, showsOverlaps = result.phraseMarking.showsOverlaps
            result.phraseMarking = style.phraseMarking
            result.markPhrases = markPhrases
            result.phraseMarking.showsOverlaps = showsOverlaps
        }),
        ("opening and closing words", { result, style in
            result.uniqueBeginning = style.uniqueBeginning
            result.uniqueEnding = style.uniqueEnding
            result.uniqueEndingMatchesBeginning = style.uniqueEndingMatchesBeginning
        }),
        ("marking priority", { result, style in
            result.priorityOrder = style.priorityOrder
            result.splitCountPriorities = style.splitCountPriorities
            result.detailedPriorityOrder = style.detailedPriorityOrder
        }),
    ]

    /// The groups of marking settings (see `markingGroups`) that differ from `style`'s.
    func markingDifferences(from style: Options) -> [String] {
        Self.markingGroups.compactMap { group in
            var copy = self
            group.copy(&copy, style)
            return copy == self ? nil : group.name
        }
    }

    /// Whether these settings mark verses exactly as `style` does.
    func marksLike(_ style: Options) -> Bool { withMarking(from: style) == self }
}
