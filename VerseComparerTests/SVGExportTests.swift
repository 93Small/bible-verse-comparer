import Testing
import Foundation
import AppKit
@testable import Bible_Verse_Comparer

/// SVG export: each page (or card side) as a transparent vector drawing, read back as XML.
@Suite("SVG export")
struct SVGExportTests {
    static let comparison = Comparison(bundledBible.select("John 3:16-17\nRomans 5:8").verses)

    /// The pages of `options`, recorded as SVG.
    static func pages(_ options: Options, concordance: Bool = false) throws -> [String] {
        var documents = Documents(comparison: comparison, options: options.transparent)
        documents.recordsSVG = true
        return concordance ? try documents.concordancePages().svgPages : try documents.pdf().svgPages
    }

    /// The page parsed as XML: its root `svg` element.
    static func root(_ page: String) throws -> XMLElement {
        let document = try XMLDocument(data: Data(page.utf8))
        return try #require(document.rootElement())
    }

    /// Every element named `name` in the drawing.
    static func elements(_ name: String, in element: XMLElement) -> [XMLElement] {
        let children = (element.children ?? []).compactMap { $0 as? XMLElement }
        return children.filter { $0.localName == name } + children.flatMap { elements(name, in: $0) }
    }

    @Test func versePagesAreTransparentDrawingsTheSizeOfThePage() throws {
        let pages = try Self.pages(Options())
        let pdf = try Documents(comparison: Self.comparison, options: Options().transparent).pdf()
        #expect(pages.count == (PDFDocumentPages.count(pdf.data)), "one drawing per PDF page")
        let svg = try Self.root(pages[0])
        #expect(svg.name == "svg")
        #expect(svg.attribute(forName: "viewBox")?.stringValue == "0 0 612 792")
        #expect(svg.attribute(forName: "width")?.stringValue == "612pt")
        // Nothing covers the page: no rectangle as large as it, and no images.
        let rects = Self.elements("rect", in: svg)
        #expect(!rects.contains { Double($0.attribute(forName: "width")?.stringValue ?? "0") ?? 0 > 500 })
        #expect(Self.elements("image", in: svg).isEmpty)
        // The letters are shapes, not text needing a font.
        #expect(Self.elements("text", in: svg).isEmpty)
        let paths = Self.elements("path", in: svg)
        #expect(paths.count > 3)
        #expect(paths.allSatisfy { ($0.attribute(forName: "d")?.stringValue ?? "").hasPrefix("M") })
    }

    /// With Background → Image, each page embeds the background, sized and centered like the PDF's:
    /// a PDF as a picture, an SVG as it is, a photo as JPEG.
    @Test func backgroundImagesCanBeEmbedded() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SVGExportTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = BackgroundStore(folder: folder.appendingPathComponent("Store", isDirectory: true))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A red 50 × 50 point PDF, an SVG and a JPEG photo.
        let pdfFile = folder.appendingPathComponent("red.pdf")
        var box = CGRect(x: 0, y: 0, width: 50, height: 50)
        let context = try #require(CGContext(pdfFile as CFURL, mediaBox: &box, nil))
        context.beginPDFPage(nil); context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); context.fill(box); context.endPDFPage(); context.closePDF()
        let svgFile = folder.appendingPathComponent("blue.svg")
        try Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="100" height="50"><rect width="100" height="50" fill="blue"/></svg>"#.utf8).write(to: svgFile)
        let photoFile = folder.appendingPathComponent("green.jpg")
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 72, pixelsHigh: 36, bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false,
                                                   isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try #require(bitmap.representation(using: .jpeg, properties: [:])).write(to: photoFile)

        func image(_ page: String) throws -> XMLElement? { Self.elements("image", in: try Self.root(page)).first }
        func href(_ element: XMLElement?) -> String { element?.attribute(forName: "xlink:href")?.stringValue ?? element?.attribute(forName: "href")?.stringValue ?? "" }
        func pages(_ options: Options) throws -> [String] {
            var documents = Documents(comparison: Self.comparison, options: options.forPages(.svg))
            documents.backgroundStore = store
            documents.recordsSVG = true
            return try documents.pdf().svgPages
        }

        var options = Options()
        options.backgroundImage = try store.importImage(from: pdfFile)
        options.backgroundFit = .scaleToFit
        #expect(!options.svgBackground, "transparent by default")
        #expect(try image(pages(options)[0]) == nil)

        options.svgBackground = true
        let page = try pages(options)
        let pdfImage = try #require(try image(page[0]))
        // Scaled to fit a Letter page: 612 points square, centered.
        #expect(pdfImage.attribute(forName: "x")?.stringValue == "0" && pdfImage.attribute(forName: "y")?.stringValue == "90")
        #expect(pdfImage.attribute(forName: "width")?.stringValue == "612" && pdfImage.attribute(forName: "height")?.stringValue == "612")
        #expect(href(pdfImage).hasPrefix("data:image/png;base64,"))
        // It goes under everything else on the page.
        let root = try Self.root(page[0])
        #expect((root.children?.first as? XMLElement)?.localName == "image")

        // Flash cards: an SVG on the fronts, a photo on the backs.
        options.flashcards = true
        options.sameBackgroundBothSides = false
        options.backgroundImage = try store.importImage(from: svgFile)
        options.backBackgroundImage = try store.importImage(from: photoFile)
        let cards = try pages(options)
        let front = try #require(try image(cards[0])), back = try #require(try image(cards[1]))
        #expect(href(front).hasPrefix("data:image/svg+xml;base64,"))
        #expect(href(back).hasPrefix("data:image/jpeg;base64,"))
        let embedded = try #require(Data(base64Encoded: String(href(front).dropFirst("data:image/svg+xml;base64,".count))))
        #expect(String(decoding: embedded, as: UTF8.self).contains("fill=\"blue\""), "the SVG is embedded as it is")

        // The choice is saved, separately from PNG's.
        let restored = try #require(Options.decodingWithDefaults(from: JSONEncoder().encode(options)))
        #expect(restored.svgBackground && !restored.pngBackground)
    }

    @Test func highlightsAreRectanglesInTheirColors() throws {
        let page = try Self.pages(Options())[0]
        // Romans 5:8 and John 3:16 share words ("God", "love"…), which are highlighted.
        #expect(page.contains("<rect "))
    }

    @Test func flashCardsGiveAFrontAndBackDrawingPerCard() throws {
        var options = Options()
        options.flashcards = true
        let pages = try Self.pages(options)
        #expect(pages.count == 6, "three verses, two sides each")
        for page in pages { #expect(try Self.root(page).name == "svg") }
        #expect(PNGPages.fileNames("Cards", count: 2, flashcards: true, ext: "svg") == ["Cards 01 front.svg", "Cards 01 back.svg"])
    }

    @Test func wordIndexPagesToo() throws {
        let pages = try Self.pages(Options(), concordance: true)
        #expect(!pages.isEmpty)
        #expect(try Self.root(pages[0]).name == "svg")
    }

    @Test func outlinesAreGroupedStrokes() throws {
        var options = Options()
        options.textOutline = true
        options.outlineSoftness = 4
        let page = try Self.pages(options)[0]
        let svg = try Self.root(page)
        let groups = Self.elements("g", in: svg)
        #expect(!groups.isEmpty)
        #expect(groups[0].attribute(forName: "stroke-linejoin")?.stringValue == "round")
        #expect(page.contains("stroke-width="))
    }

    @Test func otherFormatsDontRecordSVG() throws {
        #expect(try Documents(comparison: Self.comparison, options: Options()).pdf().svgPages.isEmpty)
    }

    @Test func drawingsAreWrittenIntoAFolder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SVG Export \(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pages = try Self.pages(Options()).map { Data($0.utf8) }
        try PNGPages.write(pages, named: "My Verses", flashcards: false, ext: "svg", to: folder)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["My Verses 01.svg"])
    }

    @Test func offeredForEveryContentWithThePDFSettings() {
        for content in ExportContent.allCases { #expect(content.formats.last == .svg) }
        #expect(ExportKind.svg.isPaged && ExportKind.svg.isPageImages && !ExportKind.pdf.isPageImages)
    }

    @Test func numbersAreShort() {
        #expect(SVGPages.number(12) == "12")
        #expect(SVGPages.number(12.5) == "12.5")
        #expect(SVGPages.number(-0.001) == "0")
        #expect(SVGPages.number(3.14159) == "3.14")
    }
}

/// How many pages a PDF has.
enum PDFDocumentPages {
    static func count(_ data: Data) -> Int {
        CGDataProvider(data: data as CFData).flatMap { CGPDFDocument($0) }?.numberOfPages ?? 0
    }
}
