import Testing
import Foundation
import AppKit
import PDFKit
@testable import Bible_Verse_Comparer

/// The PDF text shadow. Pages are rendered to grayscale and their pixels counted, so these check
/// what's actually drawn.
@Suite("PDF text shadow")
struct TextShadowTests {
    static let pair = Comparison([
        Verse(book: "John", chapter: 1, number: 1, text: "Shared words, here."),
        Verse(book: "John", chapter: 1, number: 2, text: "Shared words, there."),
    ])

    func render(_ configure: (inout Options) -> Void) throws -> PDFDocument {
        var options = Options()
        options.customPage = true; options.width = 5; options.height = 3
        // The default white shadow is invisible on a white test page, so measure a black one.
        options.shadowColor = .black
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
    /// Pixels that are gray, neither near-white nor near-black: the soft part of a shadow.
    func softGray(_ pixels: [UInt8]) -> Int { pixels.count { $0 > 40 && $0 < 220 } }

    @Test func shadowAddsInkAroundTheText() throws {
        let plain = inked(try grayPixels(render { _ in }))
        let shadowed = inked(try grayPixels(render { $0.textShadow = true }))
        #expect(plain > 0)
        #expect(shadowed > plain + plain / 4, "plain: \(plain), shadowed: \(shadowed)")
    }

    @Test func fullyTransparentShadowChangesNothing() throws {
        let plain = try grayPixels(render { _ in })
        let invisible = try grayPixels(render { $0.textShadow = true; $0.shadowTransparency = 1 })
        #expect(inked(invisible) == inked(plain))
    }

    @Test func turnedOffSlidersDoNothing() throws {
        let plain = try grayPixels(render { _ in })
        let off = try grayPixels(render { $0.textShadow = false; $0.shadowTransparency = 0; $0.shadowSize = 10; $0.shadowFade = 20 })
        #expect(off == plain)
    }

    /// More fade spreads the shadow wider and softer.
    @Test func moreFadeMeansASofterWiderShadow() throws {
        let sharp = try grayPixels(render { $0.textShadow = true; $0.shadowTransparency = 0; $0.shadowFade = 0; $0.shadowSize = 2 })
        let soft = try grayPixels(render { $0.textShadow = true; $0.shadowTransparency = 0; $0.shadowFade = 12; $0.shadowSize = 2 })
        #expect(inked(soft) > inked(sharp))
        #expect(softGray(soft) > softGray(sharp))
    }

    /// A bigger size moves the shadow further from the letters, so it covers more new ground.
    @Test func moreSizeMovesTheShadowFurther() throws {
        let near = inked(try grayPixels(render { $0.textShadow = true; $0.shadowTransparency = 0; $0.shadowFade = 0; $0.shadowSize = 0.5 }))
        let far = inked(try grayPixels(render { $0.textShadow = true; $0.shadowTransparency = 0; $0.shadowFade = 0; $0.shadowSize = 3 }))
        #expect(far > near, "near: \(near), far: \(far)")
    }

    /// Less transparency makes the shadow darker.
    @Test func lessTransparencyIsDarker() throws {
        func totalDarkness(_ transparency: Double) throws -> Int {
            try grayPixels(render { $0.textShadow = true; $0.shadowTransparency = transparency; $0.shadowFade = 4 })
                .reduce(0) { $0 + (255 - Int($1)) }
        }
        #expect(try totalDarkness(0) > totalDarkness(0.7))
    }

    /// Damaged settings can't produce absurd shadows: values are clamped to the slider ranges.
    @Test func outOfRangeValuesAreClamped() throws {
        let extreme = try grayPixels(render { $0.textShadow = true; $0.shadowTransparency = -5; $0.shadowSize = 1e9; $0.shadowFade = 1e9 })
        let maximum = try grayPixels(render {
            $0.textShadow = true; $0.shadowTransparency = 0
            $0.shadowSize = Options.shadowSizeRange.upperBound; $0.shadowFade = Options.shadowFadeRange.upperBound
        })
        #expect(extreme == maximum)
    }

    // MARK: Shadow color

    /// Pixels that are clearly red, in an sRGB rendering of page 0.
    func redPixels(_ document: PDFDocument) throws -> Int {
        let page = try #require(document.page(at: 0))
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

    @Test func customShadowColorIsUsed() throws {
        func shadow(_ color: NSColor) -> (inout Options) -> Void {
            { $0.textShadow = true; $0.shadowTransparency = 0; $0.shadowSize = 3; $0.shadowFade = 0; $0.shadowColor = color }
        }
        #expect(try redPixels(render(shadow(.red))) > 100)
        #expect(try redPixels(render(shadow(.black))) == 0)
    }

    @Test func contrastingPicksBlackOrWhite() {
        #expect(ShadowColorMode.contrasting(with: .black) == .white)
        #expect(ShadowColorMode.contrasting(with: NSColor(srgbRed: 21/255, green: 89/255, blue: 179/255, alpha: 1)) == .white, "the default blue")
        #expect(ShadowColorMode.contrasting(with: .white) == .black)
        #expect(ShadowColorMode.contrasting(with: .yellow) == .black)
    }

    /// Black text gets a white shadow, which can't be seen on a white page; light text gets a dark one.
    @Test func contrastingShadowsFollowEachTextColor() throws {
        let contrasting: (inout Options) -> Void = { $0.textShadow = true; $0.shadowColorMode = .contrasting; $0.shadowTransparency = 0; $0.shadowSize = 2 }
        let plain = try grayPixels(render { _ in })
        #expect(inked(try grayPixels(render(contrasting))) == inked(plain), "white shadows on a white page")

        func lightColors(_ options: inout Options) { options.blue = .yellow; options.green = .yellow; options.red = .yellow }
        let lightPlain = inked(try grayPixels(render(lightColors)))
        let lightShadowed = inked(try grayPixels(render { lightColors(&$0); contrasting(&$0) }))
        #expect(lightShadowed > lightPlain, "yellow words get dark shadows: \(lightPlain) → \(lightShadowed)")
    }

    @Test func settingsSavedBeforeShadowsStillLoad() throws {
        let options = try #require(Options.decodingWithDefaults(from: Data(#"{"pdfSize": 14}"#.utf8)))
        #expect(!options.textShadow)
        #expect(options.shadowTransparency == Options().shadowTransparency)
        #expect(options.shadowColorMode == .custom)
        #expect(options.shadowColor == NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1), "white by default")
        #expect(options.pdfSize == 14)
    }
}
