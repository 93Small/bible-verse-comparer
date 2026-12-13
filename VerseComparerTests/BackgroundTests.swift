import Testing
import Foundation
import AppKit
import PDFKit
import ImageIO
import UniformTypeIdentifiers
@testable import Bible_Verse_Comparer

/// PDF background images. Pages are rendered and sampled, so these check what's actually drawn.
@Suite("PDF background images")
struct BackgroundTests {
    /// A store in its own temporary folder, so tests never touch the user's real backgrounds.
    let store = BackgroundStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent("BackgroundTests-\(UUID().uuidString)", isDirectory: true))
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("BackgroundSources-\(UUID().uuidString)", isDirectory: true)

    static let pair = Comparison([
        Verse(book: "John", chapter: 1, number: 1, text: "Shared words, here."),
        Verse(book: "John", chapter: 1, number: 2, text: "Shared words, there."),
    ])

    // MARK: Test images

    /// A solid-color PNG of `pixels` × `pixels` at 72 dpi, so 1 pixel = 1 point.
    func png(_ color: CGColor, pixels: Int, name: String) throws -> URL {
        let context = try #require(CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(color)
        context.fill(CGRect(x: 0, y: 0, width: pixels, height: pixels))
        let image = try #require(context.makeImage())
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let url = scratch.appendingPathComponent(name)
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyDPIWidth: 72, kCGImagePropertyDPIHeight: 72] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return url
    }

    /// A one-page vector PDF of `size` points filled with `color`.
    func vectorPDF(_ color: CGColor, size: CGSize, name: String) throws -> URL {
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let url = scratch.appendingPathComponent(name)
        var box = CGRect(origin: .zero, size: size)
        let context = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        context.setFillColor(color)
        context.fill(box)
        context.endPDFPage()
        context.closePDF()
        return url
    }

    func svg(_ fill: String, width: Int, height: Int, name: String) throws -> URL {
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let url = scratch.appendingPathComponent(name)
        try Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="\#(width)" height="\#(height)" viewBox="0 0 \#(width) \#(height)"><rect width="\#(width)" height="\#(height)" fill="\#(fill)"/></svg>"#.utf8).write(to: url)
        return url
    }

    static let red = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
    static let blue = CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
    static let green = CGColor(srgbRed: 0, green: 0.8, blue: 0, alpha: 1)

    // MARK: Rendering and sampling

    /// A 5 × 3 inch (360 × 216 pt) card PDF, optionally as flash cards.
    func render(_ configure: (inout Options) -> Void, comparison: Comparison = BackgroundTests.pair) throws -> PDFDocument {
        var options = Options()
        options.customPage = true; options.width = 5; options.height = 3
        configure(&options)
        var documents = Documents(comparison: comparison, options: options)
        documents.backgroundStore = store
        return try #require(PDFDocument(data: try documents.pdf().data))
    }

    /// The color at a point in PDF coordinates (origin bottom-left), as a coarse name.
    func color(_ document: PDFDocument, page: Int, at point: CGPoint) throws -> String {
        let pdfPage = try #require(document.page(at: page))
        let bounds = pdfPage.bounds(for: .mediaBox)
        let image = pdfPage.thumbnail(of: bounds.size, for: .mediaBox)
        let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        let scale = CGFloat(rep.pixelsWide) / bounds.width
        let sample = try #require(rep.colorAt(x: Int(point.x * scale), y: Int((bounds.height - point.y) * scale))?.usingColorSpace(.sRGB))
        let (r, g, b) = (sample.redComponent, sample.greenComponent, sample.blueComponent)
        // Color management shifts colors a little (an SVG's "red" renders about 0.94, 0.34, 0.19), so
        // classify by which channel clearly dominates rather than by exact values.
        if r > 0.9 && g > 0.9 && b > 0.9 { return "white" }
        if r > g + 0.4 && r > b + 0.4 { return "red" }
        if b > r + 0.4 && b > g + 0.4 { return "blue" }
        if g > r + 0.3 && g > b + 0.3 { return "green" }
        return "other(\(r), \(g), \(b))"
    }

    // MARK: Photos

    /// A 100 × 100 pt photo sits in the middle of the 360 × 216 card at its real size.
    @Test func smallPhotoIsCenteredAtRealSize() throws {
        let name = try store.importImage(from: try png(Self.red, pixels: 100, name: "small.png"))
        let pdf = try render { $0.backgroundImage = name }
        #expect(try color(pdf, page: 0, at: CGPoint(x: 140, y: 150)) == "red", "inside the centered square (130–230 × 58–158)")
        #expect(try color(pdf, page: 0, at: CGPoint(x: 120, y: 108)) == "white", "just left of it")
        #expect(try color(pdf, page: 0, at: CGPoint(x: 5, y: 5)) == "white", "page corner")
    }

    /// A photo bigger than the page is centered too, and the page edges crop it.
    @Test func largePhotoIsCenteredAndCropped() throws {
        let name = try store.importImage(from: try png(Self.red, pixels: 1000, name: "large.png"))
        let pdf = try render { $0.backgroundImage = name }
        #expect(try color(pdf, page: 0, at: CGPoint(x: 3, y: 3)) == "red")
        #expect(try color(pdf, page: 0, at: CGPoint(x: 357, y: 213)) == "red")
    }

    /// The text outline is for text only: the image itself gets none (square at 130–230 × 58–158, so a
    /// 10 pt outline around it would show at x 230–240, y 48–58).
    @Test func textOutlineDoesNotOutlineTheBackground() throws {
        let name = try store.importImage(from: try png(Self.red, pixels: 100, name: "unoutlined.png"))
        let pdf = try render { $0.backgroundImage = name; $0.textOutline = true; $0.outlineColor = .black; $0.outlineTransparency = 0; $0.outlineThickness = 10; $0.outlineSoftness = 0 }
        #expect(try color(pdf, page: 0, at: CGPoint(x: 140, y: 70)) == "red")
        #expect(try color(pdf, page: 0, at: CGPoint(x: 236, y: 52)) == "white")
    }

    // MARK: Flash cards

    @Test func flashcardsShareOneImageByDefault() throws {
        let name = try store.importImage(from: try png(Self.red, pixels: 1000, name: "shared.png"))
        let pdf = try render { $0.flashcards = true; $0.backgroundImage = name }
        #expect(pdf.pageCount == 4)
        for page in 0..<4 { #expect(try color(pdf, page: page, at: CGPoint(x: 10, y: 10)) == "red") }
    }

    @Test func flashcardBacksCanHaveTheirOwnImage() throws {
        let front = try store.importImage(from: try png(Self.red, pixels: 1000, name: "front.png"))
        let back = try store.importImage(from: try png(Self.blue, pixels: 1000, name: "back.png"))
        let pdf = try render { $0.flashcards = true; $0.sameBackgroundBothSides = false; $0.backgroundImage = front; $0.backBackgroundImage = back }
        #expect(try color(pdf, page: 0, at: CGPoint(x: 10, y: 10)) == "red", "front")
        #expect(try color(pdf, page: 1, at: CGPoint(x: 10, y: 10)) == "blue", "back")
        #expect(try color(pdf, page: 2, at: CGPoint(x: 10, y: 10)) == "red", "next front")
        #expect(try color(pdf, page: 3, at: CGPoint(x: 10, y: 10)) == "blue", "next back")
    }

    @Test func flashcardBacksCanBeLeftBlank() throws {
        let front = try store.importImage(from: try png(Self.red, pixels: 1000, name: "front-only.png"))
        let pdf = try render { $0.flashcards = true; $0.sameBackgroundBothSides = false; $0.backgroundImage = front }
        #expect(try color(pdf, page: 0, at: CGPoint(x: 10, y: 10)) == "red")
        #expect(try color(pdf, page: 1, at: CGPoint(x: 10, y: 10)) == "white")
    }

    // MARK: Vector images

    /// A 100 × 50 vector on a 360 × 216 card. Fit width → 360 × 180, centered (y 18–198).
    @Test func vectorFitWidthFillsTheWidth() throws {
        let name = try store.importImage(from: try vectorPDF(Self.green, size: CGSize(width: 100, height: 50), name: "wide.pdf"))
        let pdf = try render { $0.backgroundImage = name; $0.backgroundFit = .fitWidth }
        #expect(try color(pdf, page: 0, at: CGPoint(x: 3, y: 30)) == "green", "reaches the left edge")
        #expect(try color(pdf, page: 0, at: CGPoint(x: 357, y: 30)) == "green", "reaches the right edge")
        #expect(try color(pdf, page: 0, at: CGPoint(x: 180, y: 8)) == "white", "band below it")
        #expect(try color(pdf, page: 0, at: CGPoint(x: 180, y: 208)) == "white", "band above it")
    }

    /// Fit height → 432 × 216: full height, wider than the page, centered (x −36…396).
    @Test func vectorFitHeightFillsTheHeight() throws {
        let name = try store.importImage(from: try vectorPDF(Self.green, size: CGSize(width: 100, height: 50), name: "tall.pdf"))
        let pdf = try render { $0.backgroundImage = name; $0.backgroundFit = .fitHeight }
        #expect(try color(pdf, page: 0, at: CGPoint(x: 3, y: 3)) == "green")
        #expect(try color(pdf, page: 0, at: CGPoint(x: 357, y: 213)) == "green")
    }

    /// A narrow vector with Fit height is centered with blank sides.
    @Test func vectorFitHeightCentersNarrowImages() throws {
        let name = try store.importImage(from: try vectorPDF(Self.green, size: CGSize(width: 50, height: 100), name: "narrow.pdf"))
        let pdf = try render { $0.backgroundImage = name; $0.backgroundFit = .fitHeight }
        // 50 × 100 scaled to height 216 → 108 wide, x 126–234.
        #expect(try color(pdf, page: 0, at: CGPoint(x: 130, y: 200)) == "green")
        #expect(try color(pdf, page: 0, at: CGPoint(x: 20, y: 200)) == "white")
    }

    // MARK: Scale to fit and stretch to fit (photos and vectors)

    /// A 1000 × 1000 photo scaled to fit a 360 × 216 card → 216 × 216, centered (x 72–288).
    @Test func scaleToFitShowsTheWholePhoto() throws {
        let name = try store.importImage(from: try png(Self.red, pixels: 1000, name: "scale.png"))
        let pdf = try render { $0.backgroundImage = name; $0.backgroundFit = .scaleToFit }
        #expect(try color(pdf, page: 0, at: CGPoint(x: 76, y: 200)) == "red", "inside, near its left edge")
        #expect(try color(pdf, page: 0, at: CGPoint(x: 284, y: 10)) == "red", "inside, near its right edge")
        #expect(try color(pdf, page: 0, at: CGPoint(x: 40, y: 108)) == "white", "margin on the left")
        #expect(try color(pdf, page: 0, at: CGPoint(x: 320, y: 108)) == "white", "margin on the right")
    }

    /// A small photo scaled to fit grows to the page's height (100 → 216).
    @Test func scaleToFitEnlargesSmallPhotos() throws {
        let name = try store.importImage(from: try png(Self.red, pixels: 100, name: "grow.png"))
        let pdf = try render { $0.backgroundImage = name; $0.backgroundFit = .scaleToFit }
        #expect(try color(pdf, page: 0, at: CGPoint(x: 180, y: 4)) == "red")
        #expect(try color(pdf, page: 0, at: CGPoint(x: 180, y: 212)) == "red")
        #expect(try color(pdf, page: 0, at: CGPoint(x: 20, y: 108)) == "white")
    }

    /// Stretch to fit fills the whole card, even though the square photo has a different shape.
    @Test func stretchToFitFillsThePage() throws {
        let name = try store.importImage(from: try png(Self.red, pixels: 100, name: "stretch.png"))
        let pdf = try render { $0.backgroundImage = name; $0.backgroundFit = .stretchToFit }
        for point in [CGPoint(x: 3, y: 3), CGPoint(x: 357, y: 3), CGPoint(x: 3, y: 213), CGPoint(x: 357, y: 213)] {
            #expect(try color(pdf, page: 0, at: point) == "red", "corner \(point)")
        }
    }

    @Test func vectorsStretchAndScaleToo() throws {
        let name = try store.importImage(from: try vectorPDF(Self.green, size: CGSize(width: 50, height: 100), name: "tall-vector.pdf"))
        let stretched = try render { $0.backgroundImage = name; $0.backgroundFit = .stretchToFit }
        #expect(try color(stretched, page: 0, at: CGPoint(x: 3, y: 3)) == "green")
        #expect(try color(stretched, page: 0, at: CGPoint(x: 357, y: 213)) == "green")
        // 50 × 100 scaled to fit 360 × 216 → 108 × 216, x 126–234.
        let scaled = try render { $0.backgroundImage = name; $0.backgroundFit = .scaleToFit }
        #expect(try color(scaled, page: 0, at: CGPoint(x: 130, y: 4)) == "green")
        #expect(try color(scaled, page: 0, at: CGPoint(x: 20, y: 108)) == "white")
    }

    /// The sizing math on its own, for each option.
    @Test func fitRectangles() {
        let page = CGSize(width: 360, height: 216), wide = CGSize(width: 100, height: 50)
        #expect(BackgroundFit.actualSize.rect(for: wide, on: page) == CGRect(x: 130, y: 83, width: 100, height: 50))
        #expect(BackgroundFit.stretchToFit.rect(for: wide, on: page) == CGRect(x: 0, y: 0, width: 360, height: 216))
        #expect(BackgroundFit.scaleToFit.rect(for: wide, on: page) == CGRect(x: 0, y: 18, width: 360, height: 180))
        #expect(BackgroundFit.fitWidth.rect(for: wide, on: page) == CGRect(x: 0, y: 18, width: 360, height: 180))
        #expect(BackgroundFit.fitHeight.rect(for: wide, on: page) == CGRect(x: -36, y: 0, width: 432, height: 216))
    }

    @Test func svgBackgroundsScaleToo() throws {
        let name = try store.importImage(from: try svg("red", width: 100, height: 50, name: "wide.svg"))
        let pdf = try render { $0.backgroundImage = name; $0.backgroundFit = .fitWidth }
        #expect(try color(pdf, page: 0, at: CGPoint(x: 3, y: 30)) == "red")
        #expect(try color(pdf, page: 0, at: CGPoint(x: 180, y: 8)) == "white")
    }

    /// The vector stays a vector: the PDF embeds no bitmap for it.
    @Test func vectorBackgroundsStayVectors() throws {
        let name = try store.importImage(from: try vectorPDF(Self.green, size: CGSize(width: 100, height: 50), name: "vector.pdf"))
        var options = Options()
        options.backgroundImage = name
        var documents = Documents(comparison: Self.pair, options: options)
        documents.backgroundStore = store
        let data = try documents.pdf().data
        #expect(data.range(of: Data("/Subtype /Image".utf8)) == nil)
    }

    // MARK: File size, safety, errors

    /// A photo shown on hundreds of pages is stored in the PDF once, not once per page.
    @Test func photoIsEmbeddedOnceForManyPages() throws {
        // Random pixels don't compress, so a repeated copy would be obvious in the file size.
        let pixels = 300
        var bytes = [UInt8](repeating: 0, count: pixels * pixels * 4)
        for i in bytes.indices { bytes[i] = i % 4 == 3 ? 255 : UInt8.random(in: 0...255) }
        let context = try #require(CGContext(data: &bytes, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: pixels * 4,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let url = scratch.appendingPathComponent("noise.png")
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        let name = try store.importImage(from: url)

        func pdfSize(_ comparison: Comparison) throws -> Int {
            var options = Options()
            options.flashcards = true; options.customPage = true; options.width = 5; options.height = 3; options.backgroundImage = name
            var documents = Documents(comparison: comparison, options: options)
            documents.backgroundStore = store
            return try documents.pdf().data.count
        }
        let few = try pdfSize(Self.pair)                                                     // 4 pages
        let many = try pdfSize(Comparison(bundledBible.select("Psalms 119").verses))         // 352 pages
        #expect(many < few + 1_500_000, "4 pages: \(few) bytes; 352 pages: \(many) bytes")
    }

    @Test func importCopiesTheFileAndRejectsNonImages() throws {
        let source = try png(Self.red, pixels: 10, name: "tiny.png")
        let name = try store.importImage(from: source)
        try FileManager.default.removeItem(at: source)
        #expect(FileManager.default.fileExists(atPath: try #require(store.url(for: name)).path), "the copy survives the original's deletion")
        #expect(name.hasSuffix("/tiny.png"))

        let text = scratch.appendingPathComponent("notes.txt")
        try Data("not an image".utf8).write(to: text)
        #expect(throws: AppFailure.self) { try store.importImage(from: text) }
    }

    /// Damaged or edited settings can't point outside the store.
    @Test func storedNamesCannotEscapeTheStore() {
        #expect(store.url(for: "../../etc/passwd") == nil)
        #expect(store.url(for: "\(UUID().uuidString)/..") == nil)
        #expect(store.url(for: "not-a-uuid/file.png") == nil)
        #expect(store.url(for: "\(UUID().uuidString)/a/b.png") == nil)
        #expect(store.url(for: "\(UUID().uuidString)/ok.png") != nil)
    }

    @Test func missingImageGivesAClearError() throws {
        let name = try store.importImage(from: try png(Self.red, pixels: 10, name: "gone.png"))
        try FileManager.default.removeItem(at: try #require(store.url(for: name)))
        #expect { try render { $0.backgroundImage = name } } throws: { error in
            error.localizedDescription.contains("gone.png") && error.localizedDescription.contains("missing")
        }
    }

    @Test func concordancePDFsGetTheBackgroundToo() throws {
        let name = try store.importImage(from: try png(Self.red, pixels: 1000, name: "concordance.png"))
        var options = Options()
        options.customPage = true; options.width = 5; options.height = 3; options.backgroundImage = name
        var documents = Documents(comparison: Self.pair, options: options)
        documents.backgroundStore = store
        let pdf = try #require(PDFDocument(data: try documents.concordancePDF()))
        #expect(try color(pdf, page: 0, at: CGPoint(x: 357, y: 3)) == "red")
    }
}

@Suite("Background settings in the app")
@MainActor
struct BackgroundAppTests {
    @Test func chooseRemoveAndRestoreDefaults() throws {
        let store = BackgroundStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent("BackgroundAppTests-\(UUID().uuidString)", isDirectory: true))
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults, bibleFolder: nil, backgroundStore: store)
        let image = FileManager.default.temporaryDirectory.appendingPathComponent("chosen-\(UUID().uuidString).pdf")
        var box = CGRect(x: 0, y: 0, width: 10, height: 10)
        let context = try #require(CGContext(image as CFURL, mediaBox: &box, nil))
        context.beginPDFPage(nil); context.endPDFPage(); context.closePDF()
        defer { try? FileManager.default.removeItem(at: image) }

        model.setBackground(from: image)
        let first = try #require(model.options.backgroundImage)
        #expect(model.backgroundName() == image.lastPathComponent)

        // Choosing again replaces the copy; the old one is deleted.
        model.setBackground(from: image)
        let second = try #require(model.options.backgroundImage)
        #expect(second != first)
        #expect(!FileManager.default.fileExists(atPath: try #require(store.url(for: first)).path))

        model.content = .flashcards
        model.options.sameBackgroundBothSides = false
        model.setBackground(from: image, back: true)
        #expect(model.options.backBackgroundImage != nil)

        model.removeBackground()
        #expect(model.options.backgroundImage == nil)
        #expect(!FileManager.default.fileExists(atPath: try #require(store.url(for: second)).path))

        model.restoreDefaults()
        #expect(model.options.backBackgroundImage == nil)
        #expect((try? FileManager.default.contentsOfDirectory(atPath: store.folder.path))?.isEmpty ?? true, "all copies removed")
    }

    /// The previous build saved a vector-only "backgroundScaling" for everyone; it's ignored, so photos
    /// stay at their actual size rather than suddenly stretching to the page width.
    @Test func oldVectorScalingSettingIsIgnored() throws {
        let options = try #require(Options.decodingWithDefaults(from: Data(#"{"backgroundScaling": "Fit width", "pdfSize": 14}"#.utf8)))
        #expect(options.backgroundFit == .actualSize)
        #expect(options.pdfSize == 14)
    }

    @Test func settingsSavedBeforeBackgroundsStillLoad() throws {
        let options = try #require(Options.decodingWithDefaults(from: Data(#"{"pdfSize": 14}"#.utf8)))
        #expect(options.backgroundImage == nil && options.backBackgroundImage == nil)
        #expect(options.sameBackgroundBothSides)
        #expect(options.backgroundFit == .actualSize)
    }
}

/// Tests make models with their own settings; those must never tidy up the user's real background images.
@Suite("Background images stay safe from other models")
@MainActor
struct BackgroundStoreIsolationTests {
    @Test func modelsWithTheirOwnSettingsGetTheirOwnStore() throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults, bibleFolder: nil)
        #expect(model.backgroundStore.folder != BackgroundStore.shared.folder)
        model.restoreDefaults()
    }
}
