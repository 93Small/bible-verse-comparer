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
