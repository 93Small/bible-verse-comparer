import AppKit

enum MarkerPosition: String, Codable, Sendable {
    case superscript, `subscript`
}

enum OccurrenceMarker: String, Codable, Sendable {
    case numbers, letters, custom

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
    /// The row for a word used `count` times (once to three times), or a phrase shared `count` times (two to four).
    static func word(_ count: Int) -> PriorityItem? { [1: .wordsOnce, 2: .wordsTwice, 3: .wordsThreeTimes][count] }
    static func phrase(_ count: Int) -> PriorityItem? { [2: .phrasesTwice, 3: .phrasesThreeTimes, 4: .phrasesFourTimes][count] }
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

    /// Text before and after each word or phrase of this count, like "(" and ")". A style of its own, like
    /// bold, so it shows whatever the occurrence markers are. Older studies have none.
    private var savedBookends: WordList.Bookends? = nil
    var bookends: WordList.Bookends {
        get { savedBookends ?? WordList.Bookends() }
        set { savedBookends = newValue == WordList.Bookends() ? nil : newValue }
    }

    /// The style as drawn: its bookends always, and its custom superscript and subscript only while the
    /// occurrence markers are Custom (otherwise they're kept for later).
    func displayed(custom: Bool) -> CountStyle {
        var style = self
        var shown = custom ? markers : CustomMarkers()
        shown.bookends = bookends
        style.markers = shown
        return style
    }

    /// Bookends used to be one of the custom occurrence markers. They move to the style, on only if they
    /// were showing (`custom`), so nothing appears that wasn't shown before.
    mutating func moveLegacyBookends(custom: Bool) {
        guard markers.bookends != WordList.Bookends() else { return }
        var moved = markers.bookends
        moved.enabled = moved.enabled && custom
        if savedBookends == nil { bookends = moved }
        markers.bookends = WordList.Bookends()
    }

    static let plain = CountStyle()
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
    var colorTwice = true, colorThreeTimes = true, colorFourTimes = true
    /// Bold, italics and a thick underline per count. (Word counts underline double, unique parts single.)
    var styleTwice = CountStyle(), styleThreeTimes = CountStyle(), styleFourTimes = CountStyle()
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
        set { savedMarkerStyle = newValue == .numbers && !hasCustomMarkers ? nil : newValue }
    }

    private var hasCustomMarkers: Bool {
        [styleTwice, styleThreeTimes, styleFourTimes].contains { $0.savedMarkers?.isActive == true }
    }

    var usesAutomaticMarkers: Bool { countMarkers && markerStyle != .custom }
    var usesCustomMarkers: Bool { countMarkers && markerStyle == .custom }

    mutating func migrateLegacyMarkers() {
        // Custom annotations used to work independently of the occurrence switch.
        if savedMarkerStyle == nil && hasCustomMarkers {
            markerStyle = countMarkers ? .numbers : .custom
            countMarkers = true
        }
        let custom = usesCustomMarkers
        styleTwice.moveLegacyBookends(custom: custom)
        styleThreeTimes.moveLegacyBookends(custom: custom)
        styleFourTimes.moveLegacyBookends(custom: custom)
    }
    var showReferences = true, referencesOnlyForColored = true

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
        return [
            MarkingStyle(id: UUID(uuidString: "6C1E0D62-0000-4000-8000-000000000001")!, name: "Standard", options: standard),
            MarkingStyle(id: UUID(uuidString: "6C1E0D62-0000-4000-8000-000000000002")!, name: "Easy reading (no references or dividers)", options: reading),
            MarkingStyle(id: UUID(uuidString: "6C1E0D62-0000-4000-8000-000000000003")!, name: "Other verses at the end of each verse", options: endNotes),
            MarkingStyle(id: UUID(uuidString: "6C1E0D62-0000-4000-8000-000000000004")!, name: "Highlighter", options: highlighter),
            MarkingStyle(id: UUID(uuidString: "6C1E0D62-0000-4000-8000-000000000005")!, name: "Black and white with count numbers", options: print),
        ]
    }()
}

extension Options {
    /// These settings with the marking of `style` (everything a MarkingStyle covers) in place of their own.
    func withMarking(from style: Options) -> Options {
        var result = self
        result.useColors = style.useColors
        result.markWords = style.markWords
        result.showWordReferences = style.showWordReferences
        result.referencesOnlyForColoredWords = style.referencesOnlyForColoredWords
        result.referencePlacement = style.referencePlacement
        result.directions = style.directions
        result.countMarkers = style.countMarkers
        result.colorStyle = style.colorStyle
        result.blue = style.blue; result.green = style.green; result.red = style.red
        result.colorOnce = style.colorOnce; result.colorTwice = style.colorTwice; result.colorThreeTimes = style.colorThreeTimes
        result.styleOnce = style.styleOnce; result.styleTwice = style.styleTwice; result.styleThreeTimes = style.styleThreeTimes
        result.markerStyle = style.markerStyle
        result.markerPosition = style.markerPosition
        result.highlightOnce = style.highlightOnce; result.highlightTwice = style.highlightTwice; result.highlightThreeTimes = style.highlightThreeTimes
        result.highlightOpacity = style.highlightOpacity
        result.separateHighlightOpacities = style.separateHighlightOpacities
        result.highlightOnceOpacity = style.highlightOnceOpacity
        result.highlightTwiceOpacity = style.highlightTwiceOpacity
        result.highlightThreeTimesOpacity = style.highlightThreeTimesOpacity
        // Whether phrases are marked follows the comparison, so a style keeps how they look but not that switch.
        let markPhrases = result.markPhrases
        result.phraseMarking = style.phraseMarking
        result.markPhrases = markPhrases
        result.uniqueBeginning = style.uniqueBeginning
        result.uniqueEnding = style.uniqueEnding
        result.uniqueEndingMatchesBeginning = style.uniqueEndingMatchesBeginning
        result.priorityOrder = style.priorityOrder
        result.splitCountPriorities = style.splitCountPriorities
        result.detailedPriorityOrder = style.detailedPriorityOrder
        return result
    }

    /// Whether these settings mark verses exactly as `style` does.
    func marksLike(_ style: Options) -> Bool { withMarking(from: style) == self }
}
