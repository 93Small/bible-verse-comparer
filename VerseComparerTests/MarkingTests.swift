import Testing
import Foundation
import AppKit
import PDFKit
@testable import Bible_Verse_Comparer

@Suite("Optional word colors and unique-part underlines")
struct EmphasisOptionTests {
    /// Verse 1 starts like verse 2 ("Alpha beta") and ends like verse 3 ("eta theta"), so its unique
    /// beginning is "Alpha beta gamma" and its unique ending "delta eta theta", with "middle" between.
    static let comparison = Comparison([
        Verse(book: "Test", chapter: 1, number: 1, text: "Alpha beta gamma middle delta eta theta."),
        Verse(book: "Test", chapter: 1, number: 2, text: "Alpha beta zeta."),
        Verse(book: "Test", chapter: 1, number: 3, text: "Iota eta theta."),
    ])

    func runs(_ configure: (inout Options) -> Void) -> [Run] {
        var options = Options()
        configure(&options)
        return Documents(comparison: Self.comparison, options: options).verse(0)
    }
    func underlinedWords(_ runs: [Run]) -> [String] {
        runs.filter { $0.underline && !$0.text.hasPrefix("/") && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }.map(\.text)
    }
    func slashes(_ runs: [Run]) -> Int { runs.count { $0.text.hasPrefix("/") } }

    @Test func bothUnderlinesAreOnByDefault() {
        let runs = runs { _ in }
        #expect(underlinedWords(runs) == ["Alpha", "beta", "gamma", "delta", "eta", "theta"])
        #expect(slashes(runs) == 2)
    }

    @Test func eachUnderlineCanBeTurnedOff() {
        let noBeginning = runs { $0.uniqueBeginning.enabled = false }
        #expect(underlinedWords(noBeginning) == ["delta", "eta", "theta"])
        #expect(slashes(noBeginning) == 1)

        let noEnding = runs { $0.uniqueEnding.enabled = false }
        #expect(underlinedWords(noEnding) == ["Alpha", "beta", "gamma"])
        #expect(slashes(noEnding) == 1)

        let neither = runs { $0.uniqueBeginning.enabled = false; $0.uniqueEnding.enabled = false }
        #expect(underlinedWords(neither).isEmpty)
        #expect(slashes(neither) == 0)
        #expect(neither.filter { !$0.subscripted }.map(\.text).joined() == "Alpha beta gamma middle delta eta theta.", "the text itself is unchanged")
    }

    @Test func theSectionSwitchTurnsBothSidesOnAndOff() {
        var options = Options()
        #expect(options.marksUniqueSections)
        options.marksUniqueSections = false
        #expect(!options.uniqueBeginning.enabled && !options.uniqueEnding.enabled)
        #expect(underlinedWords(runs { $0.marksUniqueSections = false }).isEmpty)

        options.uniqueEnding.enabled = true
        #expect(options.marksUniqueSections, "on while either side is marked")
        options.marksUniqueSections = true
        #expect(options.uniqueBeginning.enabled && options.uniqueEnding.enabled)
    }

    @Test func uniqueBeginningAndEndingCardsFollowTheOptions() {
        var options = Options()
        var documents = Documents(comparison: Self.comparison, options: options)
        #expect(documents.card(.uniqueBeginning, index: 0).contains { $0.underline })
        #expect(documents.card(.uniqueEnding, index: 0).contains { $0.underline })
        options.uniqueBeginning.enabled = false; options.uniqueEnding.enabled = false
        documents = Documents(comparison: Self.comparison, options: options)
        #expect(!documents.card(.uniqueBeginning, index: 0).contains { $0.underline })
        #expect(!documents.card(.uniqueEnding, index: 0).contains { $0.underline })
    }

    @Test func wordColorsCanBeTurnedOff() {
        let colored = runs { _ in }
        #expect(colored.contains { $0.color == .blue } && colored.contains { $0.color == .green })

        var options = Options()
        options.colorOnce = false; options.colorTwice = false; options.colorThreeTimes = false; options.countMarkers = true
        let documents = Documents(comparison: Self.comparison, options: options)
        let plain = documents.verse(0)
        #expect(plain.allSatisfy { $0.color == .black || $0.color == .darkGray }, "cross-references keep their gray")
        #expect(plain.contains { $0.superscripted && $0.text == "1" }, "count markers still show the counts")
        #expect(documents.legend().allSatisfy { $0.color == .black })
        #expect(!documents.legend().map(\.text).joined().contains("black"))
        let concordance = Concordance(Self.comparison)
        #expect(concordance.entries.flatMap(documents.concordanceRuns).allSatisfy { $0.color == .black || $0.color == .darkGray })
        let html = String(decoding: documents.html(), as: UTF8.self)
        #expect(html.contains("Alpha"))
    }

    @Test func settingsSavedBeforeTheseOptionsKeepThemOn() throws {
        let options = try #require(Options.decodingWithDefaults(from: Data(#"{"pdfSize": 14}"#.utf8)))
        #expect(options.uniqueBeginning.enabled && options.uniqueEnding.enabled)
        #expect(options.uniqueBeginning.underline && options.uniqueBeginning.shownMarker == "/")
    }
}

@Suite("Switching single colors off")
struct ColorToggleTests {
    /// "alpha" once, "beta" twice, "gamma" three times.
    static let comparison = Comparison([
        Verse(book: "Test", chapter: 1, number: 1, text: "Alpha beta gamma."),
        Verse(book: "Test", chapter: 1, number: 2, text: "Beta gamma one."),
        Verse(book: "Test", chapter: 1, number: 3, text: "Gamma two three."),
    ])

    func colors(_ configure: (inout Options) -> Void) -> [RunColor?] {
        var options = Options()
        configure(&options)
        let runs = Documents(comparison: Self.comparison, options: options).verse(0)
        return ["Alpha", "beta", "gamma"].map { word in runs.first { $0.text == word }?.color }
    }

    @Test func allColorsAreOnByDefault() {
        #expect(colors { _ in } == [.blue, .green, .red])
    }

    @Test func eachColorCanBeSwitchedOffAlone() {
        #expect(colors { $0.colorOnce = false } == [.black, .green, .red])
        #expect(colors { $0.colorTwice = false } == [.blue, .black, .red])
        #expect(colors { $0.colorThreeTimes = false } == [.blue, .green, .black])
    }

    @Test func markersAndReferencesStayWhenAColorIsOff() {
        var options = Options()
        options.countMarkers = true; options.colorTwice = false; options.referencesOnlyForColoredWords = false
        let documents = Documents(comparison: Self.comparison, options: options)
        let runs = documents.verse(0)
        #expect(runs.contains { $0.superscripted && $0.text == "2" })
        #expect(runs.contains { $0.target == 1 }, "beta still lists the other verse")
        #expect(documents.legend().first { $0.text == "twice" }?.color == .black)
    }

    @Test func referencesFollowTheColorsByDefault() {
        var options = Options()
        options.colorTwice = false
        let runs = Documents(comparison: Self.comparison, options: options).verse(0)
        // "beta" (twice) loses its reference; "gamma" (three times) keeps its two.
        #expect(runs.compactMap(\.target) == [1, 2])
        options.colorOnce = false; options.colorThreeTimes = false
        #expect(Documents(comparison: Self.comparison, options: options).verse(0).allSatisfy { $0.target == nil }, "no colors, no references")
    }

    @Test func fourTimesPhraseColorCanBeSwitchedOff() {
        var options = Options()
        options.phraseMarking.colorFourTimes = false
        let runs = Documents(comparison: PhraseComparisonTests.repeated(4), options: options).verse(0)
        #expect(runs.first { $0.text == "Alpha" }?.color == .black && runs.first { $0.text == "Alpha" }?.background == nil)
    }

    @Test func settingsSavedBeforeTheTogglesKeepEveryColorOn() throws {
        let options = try #require(Options.decodingWithDefaults(from: Data(#"{"pdfSize": 14}"#.utf8)))
        #expect(options.colorOnce && options.colorTwice && options.colorThreeTimes)
        #expect(options.referencesOnlyForColoredWords)
        // Saved before phrase marking existed: phrases take today's defaults.
        #expect(options.phraseMarking == PhraseMarking())
    }
}

@Suite("Phrase colors fall back when one is switched off")
struct PhraseColorFallbackTests {
    func colors(_ comparison: Comparison, verse: Int, _ words: [String], _ configure: (inout Options) -> Void = { _ in }) -> [RunColor?] {
        var options = Options.phrasesInText
        configure(&options)
        let runs = Documents(comparison: comparison, options: options).verse(verse)
        return words.map { word in runs.first { $0.text == word }?.color }
    }

    /// The whole phrase occurs twice; "the LORD" also occurs in a third verse.
    static let longest = Comparison([
        Verse(book: "Test", chapter: 1, number: 1, text: "And the LORD said."),
        Verse(book: "Test", chapter: 1, number: 2, text: "And the LORD said."),
        Verse(book: "Test", chapter: 1, number: 3, text: "Praise the LORD."),
    ], unit: .longestPhrases())

    @Test func longestPhrasesFallBackToAShorterColoredRun() {
        #expect(colors(Self.longest, verse: 0, ["And", "the", "LORD", "said"]) == [.phraseTwice, .phraseTwice, .phraseTwice, .phraseTwice], "the longest run wins when its color is on")
        #expect(colors(Self.longest, verse: 0, ["And", "the", "LORD", "said"]) { $0.phraseMarking.colorTwice = false } == [.black, .phraseThreeTimes, .phraseThreeTimes, .black],
                "with twice off, “the LORD” shows as its three-times run")
    }

    @Test func noColorOnMeansBlack() {
        #expect(colors(Self.longest, verse: 0, ["And", "the", "LORD", "said"]) { $0.phraseMarking.colorTwice = false; $0.phraseMarking.colorThreeTimes = false } == [.black, .black, .black, .black])
    }
}

@Suite("Highlighting instead of coloring")
struct HighlightStyleTests {
    static var highlighted: Options {
        var options = Options()
        options.colorStyle = .highlight
        return options
    }
    static let comparison = ColorToggleTests.comparison

    @Test func textColorIsTheDefault() {
        #expect(Options().colorStyle == .text)
        let html = String(decoding: Documents(comparison: Self.comparison, options: Options()).html(), as: UTF8.self)
        #expect(!html.contains("background-color"))
    }

    @Test func htmlHighlightsBehindBlackText() {
        let html = String(decoding: Documents(comparison: Self.comparison, options: Self.highlighted).html(), as: UTF8.self)
        #expect(html.contains("color:#000000;background-color:#a6d3ff\"><u>Alpha"), "once: blue highlight, black text (underlined: it begins the verse)")
        #expect(html.contains("background-color:#b6eba5\">beta"), "twice: green highlight")
        #expect(html.contains("background-color:#ffb3cb\">gamma"), "three times: pink highlight")
    }

    @Test func rtfAndStyledTextHighlight() {
        let documents = Documents(comparison: Self.comparison, options: Self.highlighted)
        let rtf = String(decoding: documents.rtf(), as: UTF8.self)
        #expect(rtf.contains("\\red166\\green211\\blue255;"), "the highlight is in the color table")
        #expect(rtf.contains("\\chcbpat") && rtf.contains("\\cb"))
        let text = documents.attributed(documents.verse(0), size: 12)
        let range = (text.string as NSString).range(of: "Alpha")
        #expect(text.attribute(.backgroundColor, at: range.location, effectiveRange: nil) != nil)
        #expect((text.attribute(.foregroundColor, at: range.location, effectiveRange: nil) as? NSColor) == .black)
    }

    @Test func switchedOffColorsAreNotHighlighted() {
        var options = Self.highlighted
        options.colorTwice = false
        let html = String(decoding: Documents(comparison: Self.comparison, options: options).html(), as: UTF8.self)
        #expect(!html.contains("#b6eba5"))
    }

    /// The PDF fills highlights in itself; count pixels of the "once" highlight on the page.
    @Test func pdfDrawsTheHighlight() throws {
        func highlightPixels(_ options: Options) throws -> Int {
            var options = options
            options.customPage = true; options.width = 5; options.height = 3
            let document = try #require(PDFDocument(data: try Documents(comparison: Self.comparison, options: options).pdf().data))
            let page = try #require(document.page(at: 0))
            let bounds = page.bounds(for: .mediaBox)
            let (width, height) = (Int(bounds.width), Int(bounds.height))
            let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                                 space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            page.draw(with: .mediaBox, to: context)
            let bytes = UnsafeBufferPointer(start: try #require(context.data).assumingMemoryBound(to: UInt8.self), count: width * height * 4)
            return stride(from: 0, to: bytes.count, by: 4).count { abs(Int(bytes[$0]) - 166) < 25 && abs(Int(bytes[$0 + 1]) - 211) < 25 && bytes[$0 + 2] > 230 }
        }
        // Anti-aliased blue text edges can match a few pixels; highlights fill whole bands.
        let highlighted = try highlightPixels(Self.highlighted), colored = try highlightPixels(Options())
        #expect(highlighted > 200 && highlighted > colored * 10, "highlighted: \(highlighted), colored text: \(colored)")
    }

    /// In phrase mode the spaces inside a shared phrase are highlighted with it.
    @Test func phraseHighlightsCoverTheSpacesBetweenWords() {
        let comparison = Comparison(PhraseComparisonTests.verses, unit: .longestPhrases())
        var phrasesOnly = Options.classicPhrases
        phrasesOnly.markWords = false
        let highlighted = Documents(comparison: comparison, options: phrasesOnly).verse(0)
        let betweenInAndThe = highlighted.firstIndex { $0.text == "In" }.map { highlighted[$0 + 1] }
        #expect(betweenInAndThe?.text == " " && betweenInAndThe?.background == .phraseTwice, "phrases highlight by default")
        let colored = Documents(comparison: comparison, options: .phrasesInText).verse(0)
        #expect(colored.firstIndex { $0.text == "In" }.map { colored[$0 + 1].background } == .some(nil), "text-color mode leaves spaces alone")
    }

    @Test func oneOpacityCoversEveryHighlightByDefault() {
        var options = Self.highlighted
        #expect(!options.separateHighlightOpacities)
        options.highlightOpacity = 0.5
        options.highlightTwiceOpacity = 0.9   // ignored until separate opacities are on
        let html = String(decoding: Documents(comparison: Self.comparison, options: options).html(), as: UTF8.self)
        #expect(html.contains("rgba(166,211,255,0.50)") && html.contains("rgba(182,235,165,0.50)") && html.contains("rgba(255,179,203,0.50)"))
    }

    @Test func highlightOpacityAppliesToEachColor() {
        var options = Self.highlighted
        options.separateHighlightOpacities = true
        options.highlightTwiceOpacity = 0.5
        let documents = Documents(comparison: Self.comparison, options: options)
        let html = String(decoding: documents.html(), as: UTF8.self)
        #expect(html.contains("background-color:rgba(182,235,165,0.50)\">beta"), "twice at half strength")
        #expect(html.contains("background-color:#a6d3ff"), "once stays solid")
        // RTF can't store transparency, so it gets the color blended with white: 182 → 218.5, 235 → 245, 165 → 210.
        let rtf = String(decoding: documents.rtf(), as: UTF8.self)
        #expect(rtf.contains("\\red219\\green245\\blue210;") || rtf.contains("\\red218\\green245\\blue210;"))
        let text = documents.attributed(documents.verse(0), size: 12)
        let beta = (text.string as NSString).range(of: "beta")
        let background = text.attribute(.backgroundColor, at: beta.location, effectiveRange: nil) as? NSColor
        #expect(abs((background?.alphaComponent ?? 0) - 0.5) < 0.01)
    }

    @Test func outOfRangeOpacityIsClamped() {
        var options = Self.highlighted
        options.highlightOpacity = -3
        let html = String(decoding: Documents(comparison: Self.comparison, options: options).html(), as: UTF8.self)
        #expect(html.contains("rgba(166,211,255,0.10)"))
    }

    @Test func settingsSavedBeforeHighlightingKeepTextColor() throws {
        let options = try #require(Options.decodingWithDefaults(from: Data(#"{"pdfSize": 14}"#.utf8)))
        #expect(options.colorStyle == .text)
        #expect(options.highlightOpacity == 1 && !options.separateHighlightOpacities)
    }
}

struct CountStyleTests {
    /// "alpha" once, "beta" twice, "gamma" three times.
    static let comparison = ColorToggleTests.comparison

    /// Count styles on their own: the unique beginnings and endings (whose underline takes priority) are off.
    static var styled: Options {
        var options = Options()
        options.uniqueBeginning.enabled = false
        options.uniqueEnding.enabled = false
        options.styleOnce = CountStyle(italic: true)
        options.styleTwice = CountStyle(bold: true)
        options.styleThreeTimes = CountStyle(underline: true)
        return options
    }

    func run(_ word: String, _ runs: [Run]) -> Run? { runs.first { $0.text == word } }

    @Test func offByDefault() {
        let runs = Documents(comparison: Self.comparison, options: Options()).verse(0)
        #expect(runs.allSatisfy { !$0.italic && !$0.doubleUnderline })
        #expect(run("beta", runs)?.bold == false)
    }

    @Test func eachCountGetsItsStyle() {
        let runs = Documents(comparison: Self.comparison, options: Self.styled).verse(0)
        #expect(run("Alpha", runs)?.italic == true)
        #expect(run("beta", runs)?.bold == true)
        #expect(run("gamma", runs)?.doubleUnderline == true)
        #expect(run("beta", runs)?.italic == false)
    }

    @Test func stylesWorkWithColorsOff() {
        var options = Self.styled
        options.colorOnce = false; options.colorThreeTimes = false
        let runs = Documents(comparison: Self.comparison, options: options).verse(0)
        #expect(run("Alpha", runs)?.color == .black && run("Alpha", runs)?.italic == true)
    }

    @Test func everyFormatShowsTheStyles() throws {
        let documents = Documents(comparison: Self.comparison, options: Self.styled)
        let html = String(decoding: documents.html(), as: UTF8.self)
        #expect(html.contains("<em>Alpha</em>") && html.contains("<strong>beta</strong>") && html.contains("underline double"))
        let rtf = String(decoding: documents.rtf(), as: UTF8.self)
        #expect(rtf.contains("\\i ") && rtf.contains("\\uldb"))
        let text = documents.preview()
        var italic = false, double = false
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, _, _ in
            if let font = attributes[.font] as? NSFont, font.fontDescriptor.symbolicTraits.contains(.italic) { italic = true }
            if attributes[.underlineStyle] as? Int == NSUnderlineStyle.double.rawValue { double = true }
        }
        #expect(italic && double)
        #expect(PDFDocument(data: try documents.pdf().data)?.string?.contains("Alpha") == true)
    }

    @Test func sharedPhrasesAreStyledAcrossTheirSpaces() {
        var options = Options.phrasesInText
        options.phraseMarking.styleTwice = CountStyle(underline: true)
        options.uniqueBeginning.enabled = false
        let runs = Documents(comparison: Comparison(PhraseComparisonTests.verses, unit: .longestPhrases()), options: options).verse(0)
        let afterIn = runs.firstIndex { $0.text == "In" }.map { runs[$0 + 1] }
        #expect(afterIn?.text == " " && afterIn?.thickUnderline == true, "the space inside “In the beginning”: phrases underline thick")
    }

    @Test func savedWithoutStylesMeansPlain() throws {
        let saved = try #require(Options.decodingWithDefaults(from: Data(#"{"pdfSize": 14}"#.utf8)))
        #expect(saved.styleOnce == .plain && saved.styleThreeTimes == .plain)
        // With no phrase settings saved, phrases take today's bookended defaults; saved ones without styles are plain.
        #expect(saved.phraseMarking.styleFourTimes == .bookended)
        let savedPhrases = try #require(Options.decodingWithDefaults(from: Data(#"{"pdfSize": 14, "phraseMarking": {"countMarkers": false}}"#.utf8)))
        #expect(savedPhrases.phraseMarking.styleFourTimes == .plain)
    }
}

/// "Alpha beta gamma" opens only verse 1 ("Alpha" used twice, "gamma" once); "delta eta theta" ends
/// only verse 1 (see EmphasisOptionTests).
struct UniqueMarkingTests {
    static let comparison = EmphasisOptionTests.comparison

    func runs(_ configure: (inout Options) -> Void) -> [Run] {
        var options = Options()
        configure(&options)
        return Documents(comparison: Self.comparison, options: options).verse(0)
    }
    func word(_ text: String, _ runs: [Run]) -> Run? { runs.first { $0.text == text } }

    @Test func beginningsAndEndingsTurnOffSeparately() {
        let runs = runs { $0.uniqueBeginning.enabled = false }
        #expect(word("Alpha", runs)?.underline == false)
        #expect(word("theta", runs)?.underline == true)
        #expect(runs.filter { $0.text == "/" }.count == 1, "only the ending's marker")
    }

    @Test func eachSideHasItsOwnStyle() {
        let runs = runs {
            $0.uniqueEndingMatchesBeginning = false
            $0.uniqueBeginning.underline = false; $0.uniqueBeginning.bold = true
            $0.uniqueEnding.underline = false; $0.uniqueEnding.italic = true
        }
        #expect(word("Alpha", runs)?.bold == true && word("Alpha", runs)?.underline == false)
        #expect(word("theta", runs)?.italic == true && word("theta", runs)?.bold == false)
        #expect(word("middle", runs)?.bold == false && word("middle", runs)?.italic == false)
    }

    @Test func markersCanChangeOrBeTurnedOff() {
        let custom = runs { $0.uniqueEndingMatchesBeginning = false; $0.uniqueBeginning.marker = "|"; $0.uniqueEnding.marker = "»" }
        let text = custom.filter { !$0.subscripted }.map(\.text).joined()
        #expect(text.contains("gamma| middle") && text.contains("middle» delta"))
        let none = runs { $0.uniqueEndingMatchesBeginning = false; $0.uniqueBeginning.showMarker = false; $0.uniqueEnding.marker = "  " }
        #expect(!none.contains { $0.text == "/" || $0.text == "|" }, "off, or blank, shows no marker")
        #expect(UniqueMarking(marker: "abcdefghijk").shownMarker == "abcdefgh", "long markers are cut")
    }

    @Test func colorAsTextOrHighlight() throws {
        var options = Options()
        options.uniqueBeginning.colored = true
        options.uniqueBeginning.colorStyle = .text
        var documents = Documents(comparison: Self.comparison, options: options)
        #expect(word("Alpha", documents.verse(0))?.color == .uniqueBeginning)
        let html = String(decoding: documents.html(), as: UTF8.self)
        #expect(html.contains(hex(options.uniqueBeginning.color)))

        options.uniqueBeginning.colorStyle = .highlight
        documents = Documents(comparison: Self.comparison, options: options)
        let text = documents.preview()
        var highlighted = false
        text.enumerateAttribute(.backgroundColor, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if let color = value as? NSColor, hex(color) == hex(options.uniqueBeginning.color) { highlighted = true }
        }
        #expect(highlighted)
    }

    /// "gamma" is used once (blue) and is in the unique beginning.
    @Test func priorityDecidesForCountedWords() {
        #expect(word("gamma", runs { _ in })?.color == .blue, "with the unique color off, counts keep their colors")
        // A unique highlight goes behind the count's text color; a unique text color competes with it.
        let highlighted = runs { $0.uniqueBeginning.colored = true }
        #expect(word("gamma", highlighted)?.background == .uniqueBeginning && word("gamma", highlighted)?.color == .blue)
        let uniqueFirst = runs { $0.uniqueBeginning.colored = true; $0.uniqueBeginning.colorStyle = .text }
        #expect(word("gamma", uniqueFirst)?.color == .uniqueBeginning, "opening words rank above counts by default")
        let countFirst = runs { $0.uniqueBeginning.colored = true; $0.uniqueBeginning.colorStyle = .text; $0.priorityOrder = [.lists, .phrases, .words, .opening, .closing] }
        #expect(word("gamma", countFirst)?.color == .blue)
        #expect(word("middle", runs { _ in })?.color == .blue || word("middle", runs { _ in })?.color == .black)

        // Bold and italics combine whatever the priority.
        let styled = runs { $0.styleOnce = CountStyle(bold: true, underline: true); $0.uniqueBeginning.italic = true }
        #expect(word("gamma", styled)?.bold == true && word("gamma", styled)?.italic == true)
        #expect(word("gamma", styled)?.underline == true && word("gamma", styled)?.doubleUnderline == false, "both underline: Unique first by default")
        let countFirst2 = runs { $0.styleOnce = CountStyle(underline: true); $0.priorityOrder = [.words, .opening] }
        #expect(word("gamma", countFirst2)?.doubleUnderline == true && word("gamma", countFirst2)?.underline == false)
        let onlyCount = runs { $0.styleOnce = CountStyle(underline: true); $0.uniqueBeginning.underline = false }
        #expect(word("gamma", onlyCount)?.doubleUnderline == true, "only the count underlines: it shows")
    }

    @Test func spacesInsideARunAreMarkedToo() {
        let runs = runs { _ in }
        let afterAlpha = runs.firstIndex { $0.text == "Alpha" }.flatMap { index in runs[(index + 1)...].first { !$0.superscripted && !$0.subscripted } }
        #expect(afterAlpha?.text == " " && afterAlpha?.underline == true)
    }

    @Test func cardSidesUseTheirSidesStyle() {
        var options = Options()
        options.uniqueEndingMatchesBeginning = false
        options.uniqueEnding.italic = true
        let card = Documents(comparison: Self.comparison, options: options).card(.uniqueEnding, index: 0)
        #expect(card.first?.italic == true && card.first?.underline == true)
    }

    @Test func endingsMatchBeginningsByDefault() {
        #expect(Options().uniqueEndingMatchesBeginning)
        let matched = runs { $0.uniqueBeginning.bold = true; $0.uniqueBeginning.marker = "|"; $0.uniqueEnding.italic = true }
        #expect(word("theta", matched)?.bold == true && word("theta", matched)?.italic == false, "the ending's own style is ignored")
        #expect(matched.filter { $0.text == "|" }.count == 2, "both markers use the beginnings' character")
        let endingOff = runs { $0.uniqueEnding.enabled = false; $0.uniqueBeginning.bold = true }
        #expect(word("theta", endingOff)?.bold == false && word("Alpha", endingOff)?.bold == true, "each side keeps its own switch")
        let separate = runs { $0.uniqueEndingMatchesBeginning = false; $0.uniqueBeginning.bold = true; $0.uniqueEnding.italic = true }
        #expect(word("theta", separate)?.italic == true && word("theta", separate)?.bold == false)
    }

    @Test func missingEntriesTakeTheirDefaults() throws {
        let partial = try #require(Options.decodingWithDefaults(from: Data(#"{"uniqueEnding": {"bold": true}}"#.utf8)))
        #expect(partial.uniqueEnding.bold && partial.uniqueEnding.underline && partial.uniqueEnding.marker == "/", "missing entries take their defaults")
    }
}

@Suite("Words and shared phrases marked together")
struct CombinedMarkingTests {
    /// Verses 1 and 2 share "In the beginning"; verses 1 and 3 share "the Word". "In" and "beginning" are
    /// each used twice; "was" twice; "God" twice.
    static let comparison = Comparison(PhraseComparisonTests.verses, unit: .longestPhrases())

    func runs(_ configure: (inout Options) -> Void = { _ in }) -> [Run] {
        var options = Options.classicPhrases
        options.uniqueBeginning.enabled = false
        options.uniqueEnding.enabled = false
        configure(&options)
        return Documents(comparison: Self.comparison, options: options).verse(0)
    }
    func word(_ text: String, _ runs: [Run]) -> Run? { runs.first { $0.text == text } }

    @Test func bothShowByDefault() {
        let runs = runs()
        // "beginning" is used twice (green text) and in "In the beginning", shared twice (green highlight).
        #expect(word("beginning", runs)?.color == .green && word("beginning", runs)?.background == .phraseTwice)
    }

    @Test func eitherCanBeOff() {
        let wordsOnly = runs { $0.markWords = true; $0.phraseMarking.colorTwice = false; $0.phraseMarking.colorThreeTimes = false; $0.phraseMarking.colorFourTimes = false; $0.phraseMarking.showReferences = false }
        #expect(word("beginning", wordsOnly)?.background == nil && word("beginning", wordsOnly)?.color == .green)
        let phrasesOnly = runs { $0.markWords = false }
        #expect(word("beginning", phrasesOnly)?.color == .black && word("beginning", phrasesOnly)?.background == .phraseTwice)
        let neither = Documents(comparison: Comparison(PhraseComparisonTests.verses), options: { var o = Options.classicPhrases; o.markWords = false; return o }()).verse(0)
        #expect(neither.allSatisfy { $0.color == .black && $0.background == nil })
    }

    @Test func prioritiesPickWhenBothWantTheSameStyle() {
        // Both as text colors: shared phrases rank above repeated words by default.
        let text = runs { $0.phraseMarking.colorStyle = .text }
        #expect(word("beginning", text)?.color == .phraseTwice)
        let wordsFirstText = runs { $0.phraseMarking.colorStyle = .text; $0.priorityOrder = [.words, .phrases] }
        #expect(word("beginning", wordsFirstText)?.color == .green)
        // Both as highlights: Phrases first by default.
        let highlights = runs { $0.colorStyle = .highlight }
        #expect(word("beginning", highlights)?.background == .phraseTwice)
        let wordsFirst = runs { $0.colorStyle = .highlight; $0.priorityOrder = [.words, .phrases] }
        #expect(word("beginning", wordsFirst)?.background == .green)
        // Underlines: double for words, thick for phrases; Phrases first by default.
        let both = runs { $0.styleTwice = CountStyle(bold: true, underline: true); $0.phraseMarking.styleTwice = CountStyle(italic: true, underline: true) }
        #expect(word("beginning", both)?.thickUnderline == true && word("beginning", both)?.doubleUnderline == false)
        #expect(word("beginning", both)?.bold == true && word("beginning", both)?.italic == true, "bold and italics combine")
        let wordUnderline = runs {
            $0.styleTwice = CountStyle(underline: true); $0.phraseMarking.styleTwice = CountStyle(underline: true); $0.priorityOrder = [.words, .phrases]
        }
        #expect(word("beginning", wordUnderline)?.doubleUnderline == true && word("beginning", wordUnderline)?.thickUnderline == false)
    }

    @Test func referencesAndMarkersFollowTheirPriority() {
        // "beginning" ends "In the beginning" (shared with verse 2) and is used twice (also verse 2):
        // both would list [Test 1:2] there, so one list shows.
        let both = runs { $0.countMarkers = true; $0.phraseMarking.countMarkers = true }
        func markers(_ runs: [Run]) -> [String] {
            let index = runs.firstIndex { $0.text == "beginning" } ?? 0
            return runs[(index + 1)...].prefix { $0.text != " " && !($0.text.first?.isLetter ?? false) }.filter(\.superscripted).map(\.text)
        }
        let index = both.firstIndex { $0.text == "beginning" } ?? 0
        let after = both[(index + 1)...].prefix { $0.text != " " && !($0.text.first?.isLetter ?? false) }
        #expect(markers(both).count == 2, "both markers show at the spot")
        #expect(after.filter { $0.text == "[" }.count == 1, "one list of references at the spot")
        // The higher-priority kind's marker comes first; swapping the priority swaps them.
        let wordsFirst = runs { $0.countMarkers = true; $0.phraseMarking.countMarkers = true; $0.priorityOrder = [.words, .phrases] }
        #expect(markers(wordsFirst) == markers(both).reversed(), "the higher priority marker comes first")
        // Each kind's references can be switched off on its own.
        let noPhraseReferences = runs { $0.markWords = false; $0.phraseMarking.showReferences = false }
        #expect(noPhraseReferences.allSatisfy { $0.target == nil })
    }

    @Test func concordanceListsWordsOrPhrases() {
        var options = Options()
        #expect(!options.concordanceOfPhrases, "a word index lists words unless phrases are chosen")
        options.concordanceOfPhrases = true
        #expect(Documents(comparison: Self.comparison, options: options).concordance().phrases)
        options.concordanceOfPhrases = false
        let words = Documents(comparison: Self.comparison, options: options).concordance()
        #expect(!words.phrases && words.entries.contains { $0.word == "beginning" })
    }
}

/// The master Colors switch: off, nothing is colored (counts, opening and closing words, word lists), but
/// bold, italics, underlines, count numbers and cross-references stay.
struct MasterColorSwitchTests {
    static let verses = [
        Verse(book: "T", chapter: 1, number: 1, text: "In the beginning was the Word."),
        Verse(book: "T", chapter: 1, number: 2, text: "In the beginning God created."),
        Verse(book: "T", chapter: 1, number: 3, text: "The Word was God."),
    ]

    static func options(colors: Bool) -> Options {
        var options = Options()
        options.markPhrases = true
        options.useColors = colors
        options.styleTwice.italic = true
        options.phraseMarking.styleTwice.bold = true
        options.countMarkers = true
        options.uniqueBeginning.colored = true
        options.wordLists = [WordList(name: "Names", entries: ["God"], color: .yellow)]
        return options
    }

    @Test func colorsOffKeepsEveryStyle() {
        let comparison = Comparison(Self.verses, unit: .longestPhrases())
        let on = Documents(comparison: comparison, options: Self.options(colors: true)).verse(0)
        let off = Documents(comparison: comparison, options: Self.options(colors: false)).verse(0)
        #expect(on.contains { $0.color != .black && $0.color != .darkGray } || on.contains { $0.background != nil }, "colors show when on")

        #expect(off.allSatisfy { $0.background == nil && $0.list == nil }, "no highlights or word-list colors")
        #expect(off.allSatisfy { $0.color == .black || $0.color == .darkGray }, "text is black (references stay gray)")
        // The same words are styled, numbered and cross-referenced either way.
        #expect(off.map(\.text) == on.map(\.text))
        #expect(off.map(\.bold) == on.map(\.bold) && off.map(\.italic) == on.map(\.italic))
        #expect(off.map(\.underline) == on.map(\.underline) && off.map(\.thickUnderline) == on.map(\.thickUnderline))
        #expect(off.contains { $0.bold } && off.contains { $0.italic })

        let god = Documents(comparison: comparison, options: Self.options(colors: false)).verse(1)
        #expect(god.allSatisfy { $0.list == nil }, "word lists don't highlight")
    }

    @Test func onByDefaultAndForOlderSettings() throws {
        #expect(Options().useColors)
        var saved = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(Options())) as? [String: Any])
        saved["useColors"] = nil
        let loaded = Options.decodingWithDefaults(from: try JSONSerialization.data(withJSONObject: saved))
        #expect(loaded?.useColors == true)
    }
}

/// Overlapping highlights (a word's and its phrase's, opening/closing words', word lists) are layered:
/// the priority's on top, the others showing through it when it's partly transparent.
struct LayeredHighlightTests {
    static let verses = [
        Verse(book: "T", chapter: 1, number: 1, text: "In the beginning was the Word."),
        Verse(book: "T", chapter: 1, number: 2, text: "In the beginning God created."),
        Verse(book: "T", chapter: 1, number: 3, text: "The Word was God."),
    ]

    static func options(opacity: Double) -> Options {
        var options = Options.classicPhrases
        options.markPhrases = true
        options.colorStyle = .highlight
        options.phraseMarking.colorStyle = .highlight
        options.highlightOpacity = opacity
        options.phraseMarking.opacity = opacity
        options.uniqueBeginning.enabled = false
        options.uniqueEnding.enabled = false
        return options
    }

    @Test func layeringBlendsLikeHighlighter() throws {
        let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 0.5), blue = NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 0.5)
        let mixed = try #require(Documents.layered([blue, red])?.usingColorSpace(.sRGB))
        #expect(abs(mixed.alphaComponent - 0.75) < 0.001, "half over half covers three quarters")
        #expect(mixed.redComponent > mixed.blueComponent, "the top (red) layer shows most")
        #expect(abs(mixed.redComponent - 2.0 / 3) < 0.001 && abs(mixed.blueComponent - 1.0 / 3) < 0.001)
        let solid = NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)
        #expect(Documents.layered([blue, solid]) == solid || Documents.layered([blue, solid])?.usingColorSpace(.sRGB)?.greenComponent == 1, "a solid top layer covers")
    }

    @Test func wordUnderItsPhrase() throws {
        let comparison = Comparison(Self.verses, unit: .longestPhrases())
        // "the" in "In the beginning": used 4 times (unmarked), so take "beginning" (twice, and in the shared phrase).
        let runs = Documents(comparison: comparison, options: Self.options(opacity: 0.5)).verse(0)
        let beginning = try #require(runs.first { $0.text == "beginning" })
        #expect(beginning.background == .phraseTwice, "the phrase's highlight is on top by default")
        #expect(beginning.backgroundsBelow == [.green], "the word's highlight is underneath")

        var wordsFirst = Self.options(opacity: 0.5)
        wordsFirst.priorityOrder = [.lists, .opening, .closing, .words, .phrases]
        let flipped = try #require(Documents(comparison: comparison, options: wordsFirst).verse(0).first { $0.text == "beginning" })
        #expect(flipped.background == .green && flipped.backgroundsBelow == [.phraseTwice])
    }

    @Test func outputsShowTheBlend() throws {
        let comparison = Comparison(Self.verses, unit: .longestPhrases())
        let half = String(decoding: Documents(comparison: comparison, options: Self.options(opacity: 0.5)).html(), as: UTF8.self)
        let solid = String(decoding: Documents(comparison: comparison, options: Self.options(opacity: 1)).html(), as: UTF8.self)
        func backgrounds(_ html: String) -> Set<String> {
            Set(html.components(separatedBy: "background-color:").dropFirst().map { String($0.prefix { $0 != "\"" }) })
        }
        // At half opacity the overlap is a color of its own; solid, it's just the phrase's.
        #expect(backgrounds(half).count > backgrounds(solid).count)
        let rtf = String(decoding: Documents(comparison: comparison, options: Self.options(opacity: 0.5)).rtf(), as: UTF8.self)
        let highlights = Set(rtf.components(separatedBy: "\\chcbpat").dropFirst().compactMap {
            Int($0.prefix { $0.isNumber })
        })
        #expect(highlights.count >= 3, "word, phrase and their blend: \(highlights)")
    }
}

/// The one priority order that replaced the separate word-vs-phrase and opening/closing choices.
struct PriorityOrderTests {
    func loaded(_ json: String) throws -> Options {
        try #require(Options.decodingWithDefaults(from: Data(json.utf8)))
    }

    @Test func nothingSavedMeansTheDefaultOrder() throws {
        // Nothing saved: the default order.
        #expect(try loaded("{}").priority == MarkingSource.defaultOrder)
    }

    @Test func savedOrderIsKeptAndCompleted() throws {
        var options = Options()
        options.priorityOrder = [.words, .opening]
        #expect(options.priority == [.words, .opening, .lists, .closing, .phrases], "missing kinds follow in their default order")
        let reloaded = try #require(Options.decodingWithDefaults(from: try JSONEncoder().encode(options)))
        #expect(reloaded.priority == options.priority)
    }

    @Test func wordListsLayerByRank() throws {
        // "God" is in a list and used twice (green highlight): with lists below words, the word's color is on top.
        let verses = [Verse(book: "T", chapter: 1, number: 1, text: "God said."), Verse(book: "T", chapter: 1, number: 2, text: "God saw.")]
        var options = Options()
        options.colorStyle = .highlight
        options.highlightOpacity = 0.5
        options.uniqueBeginning.enabled = false
        options.uniqueEnding.enabled = false
        var list = WordList(name: "Names", entries: ["God"], color: NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        list.opacity = 0.5
        options.wordLists = [list]
        let comparison = Comparison(verses)
        func shade(_ options: Options) throws -> NSColor {
            let html = String(decoding: Documents(comparison: comparison, options: options).html(), as: UTF8.self)
            let start = try #require(html.range(of: "God</span>")).lowerBound
            let style = try #require(html[..<start].range(of: "background-color:", options: .backwards))
            let css = html[style.upperBound...].prefix { $0 != "\"" }
            let parts = css.drop { $0 != "(" }.dropFirst().split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .init(charactersIn: " )"))) }
            return NSColor(srgbRed: parts[0] / 255, green: parts[1] / 255, blue: parts[2] / 255, alpha: parts[3])
        }
        let listOnTop = try shade(options)
        options.priorityOrder = [.words, .lists]
        let wordOnTop = try shade(options)
        #expect(listOnTop.blueComponent > wordOnTop.blueComponent, "the top layer shows most")
    }
}

/// "Rank each count separately": repeated words and shared phrases ranked by each count.
struct SplitPriorityTests {
    /// "beginning" is used twice and is in "In the beginning", shared twice.
    static let verses = [
        Verse(book: "T", chapter: 1, number: 1, text: "In the beginning was the Word."),
        Verse(book: "T", chapter: 1, number: 2, text: "In the beginning God created."),
        Verse(book: "T", chapter: 1, number: 3, text: "The Word was God."),
    ]

    func beginning(_ change: (inout Options) -> Void) -> Run? {
        var options = Options.classicPhrases
        options.markPhrases = true
        options.phraseMarking.colorStyle = .text
        options.uniqueBeginning.enabled = false
        options.uniqueEnding.enabled = false
        change(&options)
        return Documents(comparison: Comparison(Self.verses, unit: .longestPhrases()), options: options).verse(0).first { $0.text == "beginning" }
    }

    @Test func splitRowsStartFromTheKinds() {
        var options = Options()
        options.priorityOrder = [.words, .lists]
        options.splitCountPriorities = true
        #expect(options.detailedPriority == [.wordsOnce, .wordsTwice, .wordsThreeTimes, .lists, .opening, .closing, .phrasesTwice, .phrasesThreeTimes, .phrasesFourTimes])
        options.detailedPriorityOrder = [.phrasesFourTimes]
        #expect(options.detailedPriority.first == .phrasesFourTimes && options.detailedPriority.count == PriorityItem.allCases.count, "missing rows are added")
    }

    @Test func eachCountRanksOnItsOwn() {
        // Whole kinds: phrases above words, so the phrase's text color wins.
        #expect(beginning { _ in }?.color == .phraseTwice)
        // Split, with words used twice above phrases used twice: the word's color wins…
        let wordsTwiceFirst = beginning {
            $0.splitCountPriorities = true
            $0.detailedPriorityOrder = [.wordsTwice, .phrasesTwice]
        }
        #expect(wordsTwiceFirst?.color == .green)
        // …while words used once ranking above phrases doesn't matter here ("beginning" is used twice).
        let wordsOnceFirst = beginning {
            $0.splitCountPriorities = true
            $0.detailedPriorityOrder = [.wordsOnce, .phrasesTwice, .wordsTwice]
        }
        #expect(wordsOnceFirst?.color == .phraseTwice)
        // Off again: the five-row order applies, whatever the split one says.
        let off = beginning { $0.detailedPriorityOrder = [.wordsTwice, .phrasesTwice] }
        #expect(off?.color == .phraseTwice)
    }

    @Test func underlinesAndBackgroundsFollowTheSplitRanking() {
        let underlined = beginning {
            $0.styleTwice = CountStyle(underline: true)
            $0.phraseMarking.styleTwice = CountStyle(underline: true)
            $0.splitCountPriorities = true
            $0.detailedPriorityOrder = [.wordsTwice, .phrasesTwice]
        }
        #expect(underlined?.doubleUnderline == true && underlined?.thickUnderline == false && underlined?.underlineItem == .wordsTwice)
        let layered = beginning {
            $0.colorStyle = .highlight
            $0.phraseMarking.colorStyle = .highlight
            $0.splitCountPriorities = true
            $0.detailedPriorityOrder = [.wordsTwice, .phrasesTwice]
        }
        #expect(layered?.background == .green && layered?.backgroundsBelow == [.phraseTwice])
    }

    @Test func savedAndReloaded() throws {
        var options = Options()
        options.splitCountPriorities = true
        options.detailedPriorityOrder = [.phrasesThreeTimes, .wordsOnce]
        let reloaded = try #require(Options.decodingWithDefaults(from: try JSONEncoder().encode(options)))
        #expect(reloaded.splitCountPriorities && reloaded.detailedPriority == options.detailedPriority)
        #expect(Options().splitCountPriorities == false, "off by default")
    }
}

@Suite("Where other verses are listed")
struct ReferencePlacementTests {
    /// "beta" twice and "gamma" three times, so both list other verses.
    static let comparison = ColorToggleTests.comparison
    /// Without the opening and closing words' "/" markers, so the text reads plainly.
    static func plain(_ options: Options = Options()) -> Options {
        var options = options
        options.uniqueBeginning.enabled = false
        options.uniqueEnding.enabled = false
        return options
    }

    @Test func afterEachWordByDefault() {
        let runs = Documents(comparison: Self.comparison, options: Self.plain()).verse(0)
        let text = runs.map(\.text).joined()
        #expect(text.hasPrefix("Alpha beta[Test 1:2] gamma[Test 1:2, Test 1:3]"), "\(text)")
    }

    @Test func gatheredAtTheEndOfTheVerse() {
        var options = Self.plain()
        options.referencePlacement = .endOfVerse
        let runs = Documents(comparison: Self.comparison, options: options).verse(0)
        #expect(runs.map(\.text).joined() == "Alpha beta gamma. [beta: Test 1:2; gamma: Test 1:2, Test 1:3]")
        #expect(runs.compactMap(\.target) == [1, 1, 2], "the gathered references still link")
        #expect(runs.first { $0.text == "beta: " }?.italic == true)
    }

    @Test func phrasesAreNamedWhole() {
        var options = Self.plain(.phrasesInText)
        options.referencePlacement = .endOfVerse
        let runs = Documents(comparison: Comparison(PhraseComparisonTests.verses, unit: .longestPhrases()), options: options).verse(0)
        #expect(runs.map(\.text).joined().hasSuffix("[In the beginning: Test 1:2; the Word: Test 1:3]"), "\(runs.map(\.text).joined())")
    }
}

struct PhraseDefaultTests {
    @Test func phrasesAreBookendedAndNumberedAtBothEndsWithoutColor() {
        let options = Options()
        let phrase = options.phraseMarking
        #expect(!phrase.colorTwice && !phrase.colorThreeTimes && !phrase.colorFourTimes, "no phrase colors")
        #expect([phrase.styleTwice, phrase.styleThreeTimes, phrase.styleFourTimes].allSatisfy { $0.bookends == .init(enabled: true, opening: "[", closing: "]") })
        #expect(phrase.countMarkers && phrase.markerStyle == .numbers && phrase.markersOnBothEnds)
        let comparison = Comparison(PhraseComparisonTests.verses, unit: .longestPhrases())
        var plain = options
        plain.markWords = false
        plain.phraseMarking.showReferences = false
        plain.uniqueBeginning.enabled = false
        plain.uniqueEnding.enabled = false
        let runs = Documents(comparison: comparison, options: plain).verse(0)
        #expect(runs.map(\.text).joined() == "2[In the beginning]2 was 2[the Word]2.")
        #expect(runs.allSatisfy { $0.background == nil })
        // With colors off, phrase references still show.
        var referenced = plain
        referenced.phraseMarking.showReferences = true
        #expect(Documents(comparison: comparison, options: referenced).verse(0).contains { $0.target != nil })
    }

    @Test func olderSavedPhraseSettingsKeepTheirLook() throws {
        // Saved before these defaults: the phrase settings have the old colors and none of the new entries.
        var old = PhraseMarking.legacy
        old.markersOnBothEnds = false
        var options = Options()
        options.phraseMarking = old
        let decoded = try #require(Options.decodingWithDefaults(from: JSONEncoder().encode(options)))
        #expect(decoded.phraseMarking == .legacy)
        // Settings saved before shared phrases existed take today's defaults.
        let older = try #require(Options.decodingWithDefaults(from: JSONEncoder().encode(Options()).withoutKey("phraseMarking")))
        #expect(older.phraseMarking == PhraseMarking())
        // Today's settings come back as saved, including switching the new ones off.
        var current = Options()
        current.phraseMarking.markersOnBothEnds = false
        current.phraseMarking.styleTwice.bookends.enabled = false
        let reloaded = try #require(Options.decodingWithDefaults(from: JSONEncoder().encode(current)))
        #expect(reloaded.phraseMarking == current.phraseMarking)
        #expect(try #require(Options.decodingWithDefaults(from: JSONEncoder().encode(Options()))).phraseMarking == PhraseMarking())
    }
}
