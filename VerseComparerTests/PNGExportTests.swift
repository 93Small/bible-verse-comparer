import Testing
import Foundation
import AppKit
import ImageIO
import UniformTypeIdentifiers
@testable import Bible_Verse_Comparer

/// PNG export: each page (or card side) as an image with a transparent background, read back and sampled.
@Suite("PNG export")
struct PNGExportTests {
    static let comparison = Comparison(bundledBible.select("John 3:16-17\nRomans 5:8").verses)

    /// A decoded PNG and the alpha at a pixel (0 transparent, 255 solid), counted from the top left.
    struct Decoded {
        let image: CGImage
        let pixels: [UInt8]
        init(_ data: Data) throws {
            let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
            #expect(CGImageSourceGetType(source) as String? == UTType.png.identifier)
            image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            // The context owns its memory; the pixels are copied out once drawn (top row first).
            let context = try #require(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                                 space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            let bytes = try #require(context.data)
            pixels = [UInt8](UnsafeBufferPointer(start: bytes.assumingMemoryBound(to: UInt8.self), count: image.width * image.height * 4))
        }
        func alpha(x: Int, y: Int) -> UInt8 { pixels[(y * image.width + x) * 4 + 3] }
        var opaquePixels: Int { stride(from: 3, to: pixels.count, by: 4).reduce(0) { $0 + (pixels[$1] > 200 ? 1 : 0) } }
        var transparentPixels: Int { stride(from: 3, to: pixels.count, by: 4).reduce(0) { $0 + (pixels[$1] == 0 ? 1 : 0) } }
    }

    @Test func versePagesAreTransparentImagesAtThreeHundredPixelsPerInch() throws {
        let pdf = try Documents(comparison: Self.comparison, options: Options().transparent).pdf()
        let images = try PNGPages.images(fromPDF: pdf.data)
        #expect(images.count == 1)
        let page = try Decoded(images[0])
        // A Letter page (8.5 × 11 in) at 300 pixels per inch, with an alpha channel.
        #expect(page.image.width == 2550 && page.image.height == 3300)
        #expect(page.image.alphaInfo != .none && page.image.alphaInfo != .noneSkipFirst && page.image.alphaInfo != .noneSkipLast)
        #expect(page.alpha(x: 0, y: 0) == 0, "the margin is transparent")
        #expect(page.transparentPixels > page.pixels.count / 4 * 9 / 10, "most of the page is transparent")
        #expect(page.opaquePixels > 1_000, "the text is drawn solid")
        // The resolution is recorded, so print-aware apps open it at the page's size.
        let source = try #require(CGImageSourceCreateWithData(images[0] as CFData, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect((properties[kCGImagePropertyDPIWidth] as? Double).map { abs($0 - 300) < 1 } == true)
    }

    @Test func flashCardsGiveAFrontAndBackImagePerCard() throws {
        var options = Options().transparent
        options.flashcards = true
        let pdf = try Documents(comparison: Self.comparison, options: options).pdf()
        let images = try PNGPages.images(fromPDF: pdf.data)
        #expect(images.count == 6, "three verses, two sides each")
        for image in images { #expect(try Decoded(image).alpha(x: 0, y: 0) == 0) }
        #expect(PNGPages.fileNames("Cards", count: images.count, flashcards: true)
                == ["Cards 01 front.png", "Cards 01 back.png", "Cards 02 front.png", "Cards 02 back.png", "Cards 03 front.png", "Cards 03 back.png"])
    }

    @Test func wordIndexPagesToo() throws {
        let data = try Documents(comparison: Self.comparison, options: Options().transparent).concordancePDF()
        let images = try PNGPages.images(fromPDF: data)
        #expect(!images.isEmpty)
        #expect(try Decoded(images[0]).alpha(x: 5, y: 5) == 0)
    }

    /// A background image would fill the page, so PNG pages leave it out; the PDF keeps it.
    @Test func backgroundImagesAreLeftOut() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PNGExportTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = BackgroundStore(folder: folder.appendingPathComponent("Store", isDirectory: true))
        // A red 50 × 50 point PDF, scaled to fit the page.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("red.pdf")
        var box = CGRect(x: 0, y: 0, width: 50, height: 50)
        let context = try #require(CGContext(source as CFURL, mediaBox: &box, nil))
        context.beginPDFPage(nil); context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); context.fill(box); context.endPDFPage(); context.closePDF()
        var options = Options()
        options.backgroundImage = try store.importImage(from: source)
        options.backgroundFit = .scaleToFit
        options.flashcards = true
        options.sameBackgroundBothSides = false
        options.backBackgroundImage = options.backgroundImage

        func firstImage(_ options: Options) throws -> Decoded {
            var documents = Documents(comparison: Self.comparison, options: options)
            documents.backgroundStore = store
            return try Decoded(try PNGPages.images(fromPDF: try documents.pdf().data, pixelsPerInch: 72)[0])
        }
        let withBackground = try firstImage(options)
        let center = (x: withBackground.image.width / 2, y: withBackground.image.height / 2)
        #expect(withBackground.alpha(x: center.x, y: center.y) == 255, "the PDF page has its background")
        let transparent = options.transparent
        #expect(transparent.backgroundImage == nil && transparent.backBackgroundImage == nil)
        let page = try firstImage(transparent)
        #expect(page.alpha(x: 2, y: 2) == 0 && page.alpha(x: 2, y: center.y) == 0)

        // Transparent is the default; PNG pages can be set to keep the background, SVG pages can't.
        #expect(options.forPages(.png) == transparent && options.forPages(.svg) == transparent)
        #expect(options.forPages(.pdf) == options)
        options.pngBackground = true
        #expect(options.forPages(.png) == options)
        #expect(options.forPages(.svg).backgroundImage == nil)
        let png = try firstImage(options.forPages(.png))
        #expect(png.alpha(x: center.x, y: center.y) == 255, "the PNG page has its background")
        // The choice is saved, and settings saved without it stay transparent.
        let restored = try #require(Options.decodingWithDefaults(from: JSONEncoder().encode(options)))
        #expect(restored.pngBackground)
        #expect(!Options().pngBackground)
    }

    @Test func fileNamesSortInPageOrder() {
        #expect(PNGPages.fileNames("Verses", count: 3, flashcards: false) == ["Verses 01.png", "Verses 02.png", "Verses 03.png"])
        let many = PNGPages.fileNames("Verses", count: 120, flashcards: false)
        #expect(many.first == "Verses 001.png" && many.last == "Verses 120.png")
        #expect(many == many.sorted())
    }

    @Test func imagesAreWrittenIntoAFolder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PNG Export \(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let images = try PNGPages.images(fromPDF: try Documents(comparison: Self.comparison, options: Options().transparent).pdf().data, pixelsPerInch: 72)
        try PNGPages.write(images, named: "My Verses", flashcards: false, to: folder)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["My Verses 01.png"])
        // Exporting again replaces the images.
        try PNGPages.write(images, named: "My Verses", flashcards: false, to: folder)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 1)
    }

    @Test func offeredForEveryContentWithThePDFSettings() {
        for content in ExportContent.allCases { #expect(content.formats.contains(.png)) }
        #expect(ExportKind.png.isPaged && ExportKind.pdf.isPaged && !ExportKind.html.isPaged)
    }

    /// The app previews and saves PNG from the transparent pages.
    @MainActor @Test func theAppPreviewsPNGAsTransparentPages() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.input = "John 3:16"
        model.compare()
        await model.finishPendingWork()
        model.format = .png
        await model.finishPendingWork()
        let data = try #require(model.pdfData)
        let page = try Decoded(try PNGPages.images(fromPDF: data, pixelsPerInch: 72)[0])
        #expect(page.alpha(x: 0, y: 0) == 0)
        #expect(page.opaquePixels > 100)
    }
}
