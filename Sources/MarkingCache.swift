import AppKit

/// A value guarded by a lock, for caches read from background rendering.
final class Locked<Value>: @unchecked Sendable {
    private var value: Value
    private let lock = NSLock()
    init(_ value: Value) { self.value = value }
    func withLock<Result>(_ body: (inout Value) -> Result) -> Result {
        lock.lock(); defer { lock.unlock() }
        return body(&value)
    }
}

/// The marked verses of the last render, reused by the next one when only output settings changed
/// (format, sizes, font, page, background, links…): marking is about half the time of a render.
final class MarkingCache: @unchecked Sendable {
    private struct State {
        var comparison: UUID?
        var key: Options?
        var generation = 0
        var verses = [Int: [Run]]()
    }
    private let state = Locked(State())

    /// The generation to use for `comparison` marked with `options`: the current one if they're what
    /// it holds, else a new, empty one.
    func generation(for comparison: UUID, options: Options) -> Int {
        let key = options.markingKey
        return state.withLock { state in
            if state.comparison != comparison || state.key != key {
                state = State(comparison: comparison, key: key, generation: state.generation + 1)
            }
            return state.generation
        }
    }

    /// Verse `index`'s marked runs: saved ones if `generation` is still current, else made (and saved).
    func runs(_ index: Int, generation: Int, make: () -> [Run]) -> [Run] {
        if let saved = state.withLock({ $0.generation == generation ? $0.verses[index] : nil }) { return saved }
        let made = make()
        state.withLock { if $0.generation == generation { $0.verses[index] = made } }
        return made
    }
}

extension Options {
    /// These options with every output-only setting (sizes, font, page, links, background, outline, card
    /// layout and sides) at its default: two options with the same key mark the verses identically.
    var markingKey: Options {
        var key = self
        let plain = Options()
        key.htmlSize = plain.htmlSize; key.pdfSize = plain.pdfSize; key.rtfSize = plain.rtfSize
        key.pdfFrontSize = plain.pdfFrontSize; key.pdfBackSize = plain.pdfBackSize
        key.ankiFrontSize = plain.ankiFrontSize; key.ankiBackSize = plain.ankiBackSize
        key.pdfFont = plain.pdfFont
        key.htmlLinks = plain.htmlLinks; key.pdfLinks = plain.pdfLinks; key.rtfLinks = plain.rtfLinks
        key.customPage = plain.customPage; key.flashcardCustomPage = plain.flashcardCustomPage
        key.width = plain.width; key.height = plain.height
        key.flashcards = plain.flashcards; key.centerFlashcards = plain.centerFlashcards
        key.flashcardScaling = plain.flashcardScaling; key.ignoreSizesWhenScaling = plain.ignoreSizesWhenScaling
        key.allowBreaks = plain.allowBreaks
        key.backgroundImage = plain.backgroundImage; key.backBackgroundImage = plain.backBackgroundImage
        key.sameBackgroundBothSides = plain.sameBackgroundBothSides; key.backgroundFit = plain.backgroundFit
        key.textOutline = plain.textOutline; key.outlineTransparency = plain.outlineTransparency
        key.outlineThickness = plain.outlineThickness; key.outlineSoftness = plain.outlineSoftness
        key.outlineSoftnessResolution = plain.outlineSoftnessResolution; key.backOutlineSoftnessResolution = plain.backOutlineSoftnessResolution
        key.outlineColorMode = plain.outlineColorMode; key.outlineColor = plain.outlineColor
        key.sameOutlineBothSides = plain.sameOutlineBothSides; key.backTextOutline = plain.backTextOutline
        key.backOutlineTransparency = plain.backOutlineTransparency; key.backOutlineThickness = plain.backOutlineThickness
        key.backOutlineSoftness = plain.backOutlineSoftness; key.backOutlineColorMode = plain.backOutlineColorMode
        key.backOutlineColor = plain.backOutlineColor
        key.cardFrontContent = plain.cardFrontContent; key.cardBackContent = plain.cardBackContent
        key.cardPhraseCounts = plain.cardPhraseCounts; key.cardWordCounts = plain.cardWordCounts
        key.flashcardVerseColoring = plain.flashcardVerseColoring; key.concordanceOfPhrases = plain.concordanceOfPhrases
        key.concordanceOfWordLists = plain.concordanceOfWordLists; key.concordanceWordList = plain.concordanceWordList
        return key
    }

    /// The color and opacity list `index` highlights in: its own, or the list it shares a color with.
    func highlightColor(ofList index: Int) -> (color: NSColor, opacity: Double) {
        let list = colorLeader(ofList: index)
        return (list.color, list.opacity)
    }

    /// Whether list `index` colors its words' text rather than highlighting them (a list sharing another's
    /// color follows that list).
    func colorsText(ofList index: Int) -> Bool { colorLeader(ofList: index).colorStyle == .text }

    /// The list whose color list `index` uses: the one it shares with, else itself.
    private func colorLeader(ofList index: Int) -> WordList {
        let list = wordLists[index]
        if let leader = list.sharesColorWith, let shared = wordLists.first(where: { $0.id == leader }) { return shared }
        return list
    }

    /// The color list `index` colors its words in when it colors text: its color, solid, darkened just enough
    /// to read on white when it's a pale highlighter color (yellow and sand would hardly show as text).
    func textColor(ofList index: Int) -> NSColor {
        Self.readableOnWhite(highlightColor(ofList: index).color)
    }

    /// `color`, solid, darkened toward black until its luminance is low enough to read as text on white;
    /// a color already dark enough is unchanged.
    static func readableOnWhite(_ color: NSColor) -> NSColor {
        var c = (color.usingColorSpace(.sRGB) ?? .black).withAlphaComponent(1)
        func luminance(_ c: NSColor) -> Double {
            func linear(_ v: CGFloat) -> Double { let v = Double(v); return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
        }
        // A luminance of 0.18 or less is at least 4.5:1 against white, the contrast body text needs.
        var steps = 0
        while luminance(c) > 0.18, steps < 30, let darker = c.blended(withFraction: 0.08, of: .black)?.usingColorSpace(.sRGB) {
            c = darker
            steps += 1
        }
        return c
    }
}
