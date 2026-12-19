import AppKit
import ImageIO
import UniformTypeIdentifiers

/// How a background image (photo, PDF or SVG) is sized on the page. Every option centers it.
enum BackgroundFit: String, Codable, CaseIterable, Identifiable {
    /// The image's real size: cropped by the page edges when bigger, with blank margins when smaller.
    case actualSize = "Actual size"
    /// As large as possible while showing the whole image; proportions kept.
    case scaleToFit = "Scale to fit"
    /// The page's width or height; proportions kept, so the other direction may be cropped or have margins.
    case fitWidth = "Fit width", fitHeight = "Fit height"
    var id: String { rawValue }

    /// "Stretch to fit" (which distorted the image) was removed; settings that chose it scale to fit.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let fit = BackgroundFit(rawValue: raw == "Stretch to fit" ? BackgroundFit.scaleToFit.rawValue : raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown image size \(raw)"))
        }
        self = fit
    }

    /// The rectangle, centered on the page, an image of `natural` size is drawn into.
    func rect(for natural: CGSize, on page: CGSize) -> CGRect {
        let size: CGSize
        switch self {
        case .actualSize: size = natural
        case .scaleToFit, .fitWidth, .fitHeight:
            let factor: CGFloat
            switch self {
            case .fitWidth: factor = page.width / natural.width
            case .fitHeight: factor = page.height / natural.height
            default: factor = min(page.width / natural.width, page.height / natural.height)
            }
            size = CGSize(width: natural.width * factor, height: natural.height * factor)
        }
        return CGRect(x: (page.width - size.width) / 2, y: (page.height - size.height) / 2, width: size.width, height: size.height)
    }
}

/// Copies of the background images the user chose, kept in the app's own storage. The sandbox only
/// grants access to the original file while the open panel's choice is fresh, and the copy keeps working
/// if the original is moved or deleted. Each import gets its own folder, so names never clash; a
/// stored name is "<UUID>/<original file name>".
struct BackgroundStore: Sendable {
    let folder: URL

    static let shared = BackgroundStore(folder: (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        ?? FileManager.default.temporaryDirectory).appendingPathComponent("Backgrounds", isDirectory: true))
    static let maxFileSize = 50 * 1_048_576
    static let supportedTypes: [UTType] = [.image, .pdf, .svg]

    /// The stored file for a name, or nil if the name isn't one this store created (a damaged or edited
    /// setting must never point outside the store).
    func url(for name: String) -> URL? {
        let parts = name.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, UUID(uuidString: String(parts[0])) != nil,
              !parts[1].isEmpty, parts[1] != ".", parts[1] != ".." else { return nil }
        return folder.appendingPathComponent(String(parts[0]), isDirectory: true).appendingPathComponent(String(parts[1]))
    }

    /// Checks that the file is a readable image of reasonable size, then copies it into the store.
    func importImage(from source: URL) throws -> String {
        let accessing = source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }
        let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= Self.maxFileSize else { throw AppFailure("“\(source.lastPathComponent)” is larger than 50 MB. Choose a smaller image.") }
        _ = try PageBackground(contentsOf: source)
        let name = UUID().uuidString + "/" + source.lastPathComponent
        guard let destination = url(for: name) else { throw AppFailure("“\(source.lastPathComponent)” can't be used as a file name.") }
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: source, to: destination)
        return name
    }

    /// Deletes stored images that no setting uses any more.
    func removeUnused(keeping names: [String?]) {
        let keep = Set(names.compactMap { $0?.split(separator: "/").first.map(String.init) })
        guard let items = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for item in items where !keep.contains(item.lastPathComponent) { try? FileManager.default.removeItem(at: item) }
    }
}

/// A background image loaded and ready to draw behind a PDF page's text. A PDF renderer loads each
/// background once, so a photo is embedded in the file once however many pages show it.
struct PageBackground {
    private enum Content {
        /// A bitmap and its real size in points (from its pixel count and resolution).
        case photo(CGImage, CGSize)
        /// The document is kept with its page: a CGPDFPage doesn't keep its document alive, and once the
        /// document is released the page draws nothing.
        case pdf(CGPDFDocument, CGPDFPage, CGRect)
        case svg(NSImage)
    }
    private let content: Content
    /// The file it was loaded from (an SVG is embedded in SVG pages as it is).
    private let url: URL

    /// Bitmaps with more pixels than this would need hundreds of megabytes once decoded.
    static let maxPixels = 60_000_000

    init(contentsOf url: URL) throws {
        self.url = url
        let name = url.lastPathComponent
        let type = UTType(filenameExtension: url.pathExtension)
        if type?.conforms(to: .pdf) == true {
            guard let document = CGPDFDocument(url as CFURL), document.isUnlocked, let page = document.page(at: 1) else {
                throw AppFailure("“\(name)” isn't a readable PDF (it may be damaged or password-protected).")
            }
            let box = page.getBoxRect(.cropBox)
            guard box.width > 0, box.height > 0 else { throw AppFailure("“\(name)” has an empty first page.") }
            content = .pdf(document, page, box)
        } else if type?.conforms(to: .svg) == true {
            guard let image = NSImage(contentsOf: url), image.size.width > 0, image.size.height > 0 else {
                throw AppFailure("This Mac can't read the SVG “\(name)”. Save it as a PDF from your design app and choose that instead.")
            }
            content = .svg(image)
        } else {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0,
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
                  width > 0, height > 0 else {
                throw AppFailure("“\(name)” isn't an image this Mac can read.")
            }
            guard width * height <= Self.maxPixels else { throw AppFailure("“\(name)” has too many pixels (\(width) × \(height)). Use a smaller image.") }
            // A full-size "thumbnail" applies the photo's rotation from its EXIF orientation.
            let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                           kCGImageSourceCreateThumbnailWithTransform: true,
                           kCGImageSourceThumbnailMaxPixelSize: max(width, height)] as CFDictionary
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { throw AppFailure("“\(name)” couldn't be decoded.") }
            // Real size in points: 72 points per inch, at the image's own resolution (72 dpi if unset).
            func dpi(_ key: CFString) -> Double { (properties[key] as? Double).flatMap { $0 > 0 ? $0 : nil } ?? 72 }
            let rotated = image.width != width
            let dpiX = dpi(rotated ? kCGImagePropertyDPIHeight : kCGImagePropertyDPIWidth)
            let dpiY = dpi(rotated ? kCGImagePropertyDPIWidth : kCGImagePropertyDPIHeight)
            content = .photo(image, CGSize(width: Double(image.width) * 72 / dpiX, height: Double(image.height) * 72 / dpiY))
        }
    }

    /// Draws the background on a page of `page` size, sized by `fit` and centered; anything outside the
    /// page is cropped. Vectors are drawn as vectors at any size.
    func draw(in context: CGContext, page: CGSize, fit: BackgroundFit) {
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: CGRect(origin: .zero, size: page))
        switch content {
        case .photo(let image, let size):
            context.draw(image, in: fit.rect(for: size, on: page))
        case .pdf(_, let pdfPage, let box):
            let rect = fit.rect(for: box.size, on: page)
            context.translateBy(x: rect.minX, y: rect.minY)
            context.scaleBy(x: rect.width / box.width, y: rect.height / box.height)
            context.translateBy(x: -box.minX, y: -box.minY)
            context.clip(to: box)
            context.drawPDFPage(pdfPage)
        case .svg(let image):
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            image.draw(in: fit.rect(for: image.size, on: page))
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    /// The image as SVG pages embed it, a data URL, with its natural size in points (sized by `fit` like
    /// the PDF's). A photo is JPEG (PNG when it has transparency) with its rotation applied; an SVG is
    /// embedded as it is, so it stays sharp; SVG can't hold a PDF, so a PDF's page is drawn at 300 pixels
    /// per inch.
    func svgEmbedding() throws -> (url: String, size: CGSize) {
        switch content {
        case .photo(let image, let size):
            return (try Self.dataURL(image), size)
        case .svg(let image):
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            return ("data:image/svg+xml;base64," + data.base64EncodedString(), image.size)
        case .pdf(_, let pdfPage, let box):
            // As many pixels as 300 per inch gives, within the photo limit.
            let scale = min(300.0 / 72, (Double(Self.maxPixels) / Double(box.width * box.height)).squareRoot())
            let width = max(1, Int((box.width * scale).rounded())), height = max(1, Int((box.height * scale).rounded()))
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                throw AppFailure("The background image “\(url.lastPathComponent)” couldn't be drawn for SVG.")
            }
            context.scaleBy(x: CGFloat(width) / box.width, y: CGFloat(height) / box.height)
            context.translateBy(x: -box.minX, y: -box.minY)
            context.drawPDFPage(pdfPage)
            guard let image = context.makeImage() else { throw AppFailure("The background image “\(url.lastPathComponent)” couldn't be drawn for SVG.") }
            return (try Self.dataURL(image), box.size)
        }
    }

    /// A bitmap as a data URL: JPEG when it's opaque (much smaller for photos), PNG when it has transparency.
    private static func dataURL(_ image: CGImage) throws -> String {
        let opaque = [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        let type = opaque ? UTType.jpeg : UTType.png
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            throw AppFailure("A background image couldn't be prepared for SVG.")
        }
        CGImageDestinationAddImage(destination, image, opaque ? [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary : nil)
        guard CGImageDestinationFinalize(destination) else { throw AppFailure("A background image couldn't be prepared for SVG.") }
        return "data:\(type.preferredMIMEType ?? "image/png");base64," + (data as Data).base64EncodedString()
    }
}
