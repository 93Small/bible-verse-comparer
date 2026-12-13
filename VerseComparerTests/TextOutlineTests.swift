import Testing
import Foundation
import AppKit
import PDFKit
@testable import Bible_Verse_Comparer

/// The PDF text outline. Pages are rendered to grayscale and their pixels counted, so these check
/// what's actually drawn.
@Suite("PDF text outline")
struct TextOutlineTests {
    static let pair = Comparison([
        Verse(book: "John", chapter: 1, number: 1, text: "Shared words, here."),
        Verse(book: "John", chapter: 1, number: 2, text: "Shared words, there."),
    ])

    func render(_ configure: (inout Options) -> Void) throws -> PDFDocument {
        var options = Options()
        options.customPage = true; options.width = 5; options.height = 3
        // The default white outline is invisible on a white test page, so measure a black one.
        options.outlineColor = .black
        configure(&options)
        return try #require(PDFDocument(data: try Documents(comparison: Self.pair, options: options).pdf().data))
    }

    /// Page 0 rendered at 2× in 8-bit gray on white: 0 is black, 255 white.
    func grayPixels(_ document: PDFDocument) throws -> [UInt8] {
        let page = try #require(document.page(at: 0))
        let bounds = page.bounds(for: .mediaBox)
        let (width, height) = (Int(bounds.width) * 2, Int(bounds.height) * 2)
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                             space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: 2, y: 2)
        page.draw(with: .mediaBox, to: context)
        let data = try #require(context.data)
        return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height))
    }

    /// Pixels with any ink at all.
    func inked(_ pixels: [UInt8]) -> Int { pixels.count { $0 < 250 } }
    /// Pixels that are gray, neither near-white nor near-black: the soft part of an outline.
    func softGray(_ pixels: [UInt8]) -> Int { pixels.count { $0 > 40 && $0 < 220 } }

    @Test func outlineAddsInkAroundTheText() throws {
        let plain = inked(try grayPixels(render { _ in }))
        let outlined = inked(try grayPixels(render { $0.textOutline = true }))
        #expect(plain > 0)
        #expect(outlined > plain + plain / 4, "plain: \(plain), outlined: \(outlined)")
    }

    @Test func fullyTransparentOutlineChangesNothing() throws {
        let plain = try grayPixels(render { _ in })
        let invisible = try grayPixels(render { $0.textOutline = true; $0.outlineTransparency = 1 })
        #expect(inked(invisible) == inked(plain))
    }

    @Test func turnedOffSlidersDoNothing() throws {
        let plain = try grayPixels(render { _ in })
        let off = try grayPixels(render { $0.textOutline = false; $0.outlineTransparency = 0; $0.outlineThickness = 10; $0.outlineSoftness = 20 })
        #expect(off == plain)
    }

    /// More softness spreads the outline wider and softer.
    @Test func moreSoftnessMeansASofterWiderOutline() throws {
        let sharp = try grayPixels(render { $0.textOutline = true; $0.outlineTransparency = 0; $0.outlineSoftness = 0; $0.outlineThickness = 2 })
        let soft = try grayPixels(render { $0.textOutline = true; $0.outlineTransparency = 0; $0.outlineSoftness = 12; $0.outlineThickness = 2 })
        #expect(inked(soft) > inked(sharp))
        #expect(softGray(soft) > softGray(sharp))
    }

    /// A bigger size makes the border around the letters thicker, so it covers more of the page.
    @Test func moreSizeMakesTheBorderThicker() throws {
        let near = inked(try grayPixels(render { $0.textOutline = true; $0.outlineTransparency = 0; $0.outlineSoftness = 0; $0.outlineThickness = 0.5 }))
        let far = inked(try grayPixels(render { $0.textOutline = true; $0.outlineTransparency = 0; $0.outlineSoftness = 0; $0.outlineThickness = 3 }))
        #expect(far > near, "thin: \(near), thick: \(far)")
    }

    /// Less transparency makes the outline darker.
    @Test func lessTransparencyIsDarker() throws {
        func totalDarkness(_ transparency: Double) throws -> Int {
            try grayPixels(render { $0.textOutline = true; $0.outlineTransparency = transparency; $0.outlineSoftness = 4 })
                .reduce(0) { $0 + (255 - Int($1)) }
        }
        #expect(try totalDarkness(0) > totalDarkness(0.7))
    }

    /// Damaged settings can't produce absurd outlines: values are clamped to the slider ranges.
    @Test func outOfRangeValuesAreClamped() throws {
        let extreme = try grayPixels(render { $0.textOutline = true; $0.outlineTransparency = -5; $0.outlineThickness = 1e9; $0.outlineSoftness = 1e9 })
        let maximum = try grayPixels(render {
            $0.textOutline = true; $0.outlineTransparency = 0
            $0.outlineThickness = Options.outlineThicknessRange.upperBound; $0.outlineSoftness = Options.outlineSoftnessRange.upperBound
        })
        #expect(extreme == maximum)
    }

    // MARK: Outline color

    /// Pixels that are clearly red, in an sRGB rendering of page 0.
    func redPixels(_ document: PDFDocument, page number: Int = 0) throws -> Int {
        let page = try #require(document.page(at: number))
        let bounds = page.bounds(for: .mediaBox)
        let (width, height) = (Int(bounds.width) * 2, Int(bounds.height) * 2)
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: 2, y: 2)
        page.draw(with: .mediaBox, to: context)
        let bytes = UnsafeBufferPointer(start: try #require(context.data).assumingMemoryBound(to: UInt8.self), count: width * height * 4)
        return stride(from: 0, to: bytes.count, by: 4).count { bytes[$0] > 200 && bytes[$0 + 1] < 80 && bytes[$0 + 2] < 80 }
    }

    @Test func customOutlineColorIsUsed() throws {
        func outline(_ color: NSColor) -> (inout Options) -> Void {
            { $0.textOutline = true; $0.outlineTransparency = 0; $0.outlineThickness = 3; $0.outlineSoftness = 0; $0.outlineColor = color }
        }
        #expect(try redPixels(render(outline(.red))) > 100)
        #expect(try redPixels(render(outline(.black))) == 0)
    }

    @Test func contrastingPicksBlackOrWhite() {
        #expect(OutlineColorMode.contrasting(with: .black) == .white)
        #expect(OutlineColorMode.contrasting(with: NSColor(srgbRed: 21/255, green: 89/255, blue: 179/255, alpha: 1)) == .white, "the default blue")
        #expect(OutlineColorMode.contrasting(with: .white) == .black)
        #expect(OutlineColorMode.contrasting(with: .yellow) == .black)
    }

    /// Black text gets a white outline, which can't be seen on a white page; light text gets a dark one.
    @Test func contrastingOutlinesFollowEachTextColor() throws {
        let contrasting: (inout Options) -> Void = { $0.textOutline = true; $0.outlineColorMode = .contrasting; $0.outlineTransparency = 0; $0.outlineThickness = 2 }
        let plain = try grayPixels(render { _ in })
        // The letters' edges are smoothed against the white border instead of the page, which can change a
        // pixel or two; anything more would mean the white border covered the text.
        let whiteBordered = inked(try grayPixels(render(contrasting)))
        #expect(abs(whiteBordered - inked(plain)) <= inked(plain) / 200, "white outlines on a white page: \(inked(plain)) → \(whiteBordered)")

        func lightColors(_ options: inout Options) { options.blue = .yellow; options.green = .yellow; options.red = .yellow }
        let lightPlain = inked(try grayPixels(render(lightColors)))
        let lightOutlined = inked(try grayPixels(render { lightColors(&$0); contrasting(&$0) }))
        #expect(lightOutlined > lightPlain, "yellow words get dark outlines: \(lightPlain) → \(lightOutlined)")
    }

    @Test func settingsSavedBeforeOutlinesStillLoad() throws {
        let options = try #require(Options.decodingWithDefaults(from: Data(#"{"pdfSize": 14}"#.utf8)))
        #expect(!options.textOutline)
        #expect(options.outlineTransparency == Options().outlineTransparency)
        #expect(options.outlineColorMode == .custom)
        #expect(options.outlineColor == NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1), "white by default")
        #expect(options.pdfSize == 14)
    }
}

extension TextOutlineTests {
    /// The outline is a border of its color all around each letter, not a copy beside it: the page just
    /// left of the text, where the old offset shadow never reached, is inked too.
    @Test func theBorderSurroundsTheLetters() throws {
        let plain = try grayPixels(render { _ in })
        let bordered = try grayPixels(render { $0.textOutline = true; $0.outlineTransparency = 0; $0.outlineSoftness = 0; $0.outlineThickness = 2 })
        // The first inked column of each: the border starts further left than the text.
        let width = Int(try #require(render { _ in }.page(at: 0)).bounds(for: .mediaBox).width) * 2
        func firstColumn(_ pixels: [UInt8]) -> Int { pixels.indices.filter { pixels[$0] < 250 }.map { $0 % width }.min() ?? width }
        #expect(firstColumn(bordered) < firstColumn(plain) - 2, "plain starts at \(firstColumn(plain)), bordered at \(firstColumn(bordered))")
    }
}

extension TextOutlineTests {
    /// Settings saved when this was the text shadow keep their values under the outline's names.
    @Test func settingsSavedAsTheTextShadowCarryOver() throws {
        let saved = #"{"textShadow": true, "shadowTransparency": 0.1, "shadowSize": 4, "shadowFade": 7, "shadowColorMode": "Contrast with text", "shadowColor": [1, 0, 0]}"#
        let options = try #require(Options.decodingWithDefaults(from: Data(saved.utf8)))
        #expect(options.textOutline)
        #expect(options.outlineTransparency == 0.1 && options.outlineThickness == 4 && options.outlineSoftness == 7)
        #expect(options.outlineColorMode == .contrasting)
        #expect(hex(options.outlineColor) == "#ff0000")
        // Saved again, only the new names are written.
        let rewritten = String(decoding: try JSONEncoder().encode(options), as: UTF8.self)
        #expect(rewritten.contains("outlineThickness") && !rewritten.contains("shadowSize"))
    }

    /// A marking style saved before the rename (or before any later new setting) still loads.
    @Test func olderSavedStylesStillLoad() throws {
        var old = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Options())) as? [String: Any])
        old["shadowSize"] = 3
        for key in ["textOutline", "outlineTransparency", "outlineThickness", "outlineSoftness", "outlineColorMode", "outlineColor", "titlePage"] {
            old.removeValue(forKey: key)
        }
        let saved = try JSONSerialization.data(withJSONObject: [["id": UUID().uuidString, "name": "Old style", "options": old]])
        let styles = MarkingStyle.decodingSaved(from: saved)
        #expect(styles.map(\.name) == ["Old style"])
        #expect(styles.first?.options.outlineThickness == 3)
        #expect(MarkingStyle.decodingSaved(from: Data("not json".utf8)).isEmpty)
    }
}

@Suite("Flash card fronts and backs with different outlines")
struct CardSideOutlineTests {
    let helper = TextOutlineTests()

    /// Flash cards, one verse per card: page 0 is the first front, page 1 its back.
    func cards(_ configure: (inout Options) -> Void) throws -> PDFDocument {
        try helper.render {
            $0.flashcards = true; $0.flashcardCustomPage = true
            $0.textOutline = true; $0.outlineTransparency = 0; $0.outlineThickness = 3; $0.outlineSoftness = 0
            $0.outlineColor = .red
            configure(&$0)
        }
    }

    @Test func bothSidesShareTheOutlineByDefault() throws {
        let document = try cards { _ in }
        #expect(try helper.redPixels(document, page: 0) > 100)
        #expect(try helper.redPixels(document, page: 1) > 100, "the back is outlined like the front")
    }

    @Test func theBackCanHaveNoOutline() throws {
        let document = try cards { $0.separateBackOutline(); $0.backTextOutline = false }
        #expect(try helper.redPixels(document, page: 0) > 100)
        #expect(try helper.redPixels(document, page: 1) == 0, "no outline on the back")
    }

    @Test func theBackCanHaveItsOwnOutline() throws {
        let document = try cards { $0.separateBackOutline(); $0.backOutlineColor = .black; $0.textOutline = false }
        #expect(try helper.redPixels(document, page: 0) == 0, "the front's outline is off")
        #expect(try helper.redPixels(document, page: 1) == 0, "the back's is black, not red")
        // The back's black outline adds ink the front, with no outline, doesn't have.
        let front = helper.inked(try helper.grayPixels(document))
        let plain = try helper.render { $0.flashcards = true; $0.flashcardCustomPage = true }
        #expect(front == helper.inked(try helper.grayPixels(plain)))
    }

    @Test func separatingStartsTheBackAsACopyOfTheFront() {
        var options = Options()
        options.textOutline = true; options.outlineThickness = 4; options.outlineColorMode = .contrasting
        options.flashcards = true
        options.separateBackOutline()
        #expect(!options.sameOutlineBothSides)
        #expect(options.backOutline == options.frontOutline)
        options.backOutlineThickness = 1
        #expect(options.backOutline.thickness == 1 && options.frontOutline.thickness == 4)
    }

    /// Pages that aren't flash cards (verses, word indexes) always use the front's outline.
    @Test func onlyFlashCardsHaveBacks() {
        var options = Options()
        options.separateBackOutline(); options.backTextOutline = true; options.textOutline = false
        options.flashcards = false
        #expect(options.backOutline == options.frontOutline)
    }
}

extension TextOutlineTests {
    /// Softness is drawn as shapes, never as images, so PDFs stay small and sharp.
    @Test func softnessStaysShapes() throws {
        var options = Options()
        options.customPage = true; options.width = 5; options.height = 3
        options.textOutline = true; options.outlineSoftness = 20; options.outlineTransparency = 0
        let pdf = try Documents(comparison: Self.pair, options: options).pdf().data
        #expect(!String(decoding: pdf, as: UTF8.self).contains("/Image"), "no images")
    }

    /// More softness takes more rings, so they stay too close together to see; a little takes few.
    @Test func ringsScaleWithSoftness() {
        #expect(SoftnessRings.count(0.5) == 2)
        #expect(SoftnessRings.count(4) == 5)
        #expect(SoftnessRings.count(19.6) == 25)
        #expect(SoftnessRings.count(Options.outlineSoftnessRange.upperBound) == 40)
        #expect(SoftnessRings.count(19.6, resolution: 1) == 10, "lower resolution, fewer rings")
        #expect(SoftnessRings.count(19.6, resolution: 8) == 79, "higher resolution, more rings")
        #expect(SoftnessRings.count(Options.outlineSoftnessRange.upperBound, resolution: 8) == 128, "most softness at the highest resolution reaches the most")
        #expect(SoftnessRings.count(1000) == SoftnessRings.maximum, "capped")
        #expect(SoftnessRings.count(4, resolution: 1000) == SoftnessRings.count(4, resolution: 8), "resolution clamped")
    }
}
