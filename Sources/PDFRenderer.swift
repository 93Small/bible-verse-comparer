import AppKit
import CoreText
import ImageIO
import UniformTypeIdentifiers

/// A text outline's soft edge, drawn as shapes: rings of fading color, each the letters' own outline drawn
/// wider. How strong they build up to next to the solid outline (60%), how far they reach for each point
/// of softness (half, as far as a blur of that softness visibly reaches), and the most rings drawn.
enum SoftnessRings {
    static let buildUp: CGFloat = 0.6, reach: CGFloat = 0.5, maximum = 128
    /// How many rings a softness takes at a resolution (rings per point of reach): more the softer the
    /// edge, from 2 up to `maximum`. The default resolution, 2.5, puts them 0.4 pt apart, too close to see.
    static func count(_ softness: CGFloat, resolution: CGFloat = CGFloat(Options.defaultSoftnessResolution)) -> Int {
        let resolution = min(max(resolution, Options.outlineSoftnessResolutionRange.lowerBound), Options.outlineSoftnessResolutionRange.upperBound)
        return min(maximum, max(2, Int((softness * reach * resolution).rounded(.up))))
    }
}

/// Draws styled runs into a PDF: splits and measures words, breaks lines, fits flash-card text, and
/// moves to new pages as needed. One renderer produces one PDF.
final class PDFRenderer {
    /// One word or space: its run (color, links), its text attributes, and its measured width. Lines
    /// are drawn whole from their parts, so a part needs no CoreText line of its own.
    struct Part { let run: Run; let attributes: [NSAttributedString.Key: Any]; let width: CGFloat }
    /// Consecutive word parts (or consecutive spaces), which are kept together when breaking lines.
    struct Group { var parts: [Part]; var space: Bool; var width: CGFloat }

    private let documents: Documents
    private var options: Options { documents.options }
    private let size: CGSize, margin: CGFloat, available: CGFloat
    private let context: CGContext
    let data = NSMutableData()
    private(set) var overflow = [String]()
    /// Where each verse (or its flash card) starts, for jumping to it in the preview: its first appearance.
    private(set) var anchors = [Int: PDFAnchor]()
    private var pageCount = 0
    /// Top of the free space on the current page.
    private var top: CGFloat = 0
    private var pageOpen = false, closed = false
    /// Flash cards alternate front and back pages, which can have different backgrounds.
    enum Side { case front, back }
    private let frontBackground: PageBackground?, backBackground: PageBackground?
    /// The text outline, when the option is on: a border of the outline color around every letter, so
    /// the text stands on its own color over any background. `spread` is the border's extra thickness in
    /// points, `blur` softens its edge, and `colors` (solid; `opacity` applies to the whole outline) is
    /// indexed like the text colors, since each text color can get its own outline color.
    /// Each side's outline: flash-card backs can have their own (or none); every other page is a front.
    private typealias Outline = (spread: CGFloat, blur: CGFloat, opacity: CGFloat, colors: [CGColor], rings: Int)
    private let frontOutline: Outline?, backOutline: Outline?

    init(_ documents: Documents) throws {
        let options = documents.options, size = options.pageSize
        let requestedSizes = options.flashcards ? [options.pdfFrontSize, options.pdfBackSize] : [options.pdfSize]
        guard size.width.isFinite, size.height.isFinite, (144...1728).contains(size.width), (144...1728).contains(size.height), requestedSizes.allSatisfy({ $0.isFinite && (6...576).contains($0) }) else { throw AppFailure("Use page dimensions from 2 to 24 inches and text sizes from 6 to 576 points.") }
        // Loaded once here, so each image is embedded in the PDF once however many pages show it.
        func background(_ name: String?) throws -> PageBackground? {
            guard let name else { return nil }
            guard let url = documents.backgroundStore.url(for: name) else { throw AppFailure("A background image setting is damaged. Choose the image again.") }
            guard FileManager.default.fileExists(atPath: url.path) else { throw AppFailure("The background image “\(url.lastPathComponent)” is missing. Choose it again.") }
            return try PageBackground(contentsOf: url)
        }
        frontBackground = try background(options.backgroundImage)
        backBackground = options.flashcards && !options.sameBackgroundBothSides ? try background(options.backBackgroundImage) : frontBackground
        func outline(_ settings: Options.Outline) -> Outline? {
            guard settings.enabled else { return nil }
            // Clamped, since saved settings could hold out-of-range values.
            let spread = CGFloat(min(max(settings.thickness, Options.outlineThicknessRange.lowerBound), Options.outlineThicknessRange.upperBound))
            let blur = CGFloat(min(max(settings.softness, Options.outlineSoftnessRange.lowerBound), Options.outlineSoftnessRange.upperBound))
            let opacity = CGFloat(1 - min(max(settings.transparency, 0), 1))
            let colors = documents.textColors.map { text in
                (settings.colorMode == .contrasting ? OutlineColorMode.contrasting(with: text) : settings.color).withAlphaComponent(1).cgColor
            }
            return (spread, blur, opacity, colors, SoftnessRings.count(blur, resolution: CGFloat(settings.resolution)))
        }
        frontOutline = outline(options.frontOutline)
        backOutline = outline(options.backOutline)
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else { throw AppFailure("Could not create PDF buffer.") }
        var media = CGRect(origin: .zero, size: size)
        guard let context = CGContext(consumer: consumer, mediaBox: &media, nil) else { throw AppFailure("Could not create PDF context.") }
        self.documents = documents
        self.size = size
        margin = min(54, size.width * 0.1, size.height * 0.1)
        available = size.width - margin * 2
        self.context = context
    }

    /// Finishes the PDF; safe to call more than once (pdf() also calls it on errors).
    func close() {
        guard !closed else { return }
        if pageOpen { context.endPDFPage(); pageOpen = false }
        context.closePDF()
        closed = true
    }

    /// Draws one block of text; `reference` names it in error messages and `destination` marks it as a link target.
    /// `spacingAfter` is the gap below the block; `keepWithNext` reserves that much extra room below it,
    /// so a heading moves to the next page rather than being stranded at the bottom without its entries.
    /// `side` picks the background for any page this block starts (flash-card backs can differ).
    func draw(_ runs: [Run], reference: String, destination: Int?, forcePage: Bool, pointSize requestedSize: Double, scaleToFit: Bool = false, spacingAfter: CGFloat = 12, keepWithNext: CGFloat = 0, side: Side = .front) throws {
        // This side's outline: a flash card's back can have its own, or none.
        let outline = side == .back ? backOutline : frontOutline
        let fitted = options.flashcards && scaleToFit
        let maximum = options.ignoreSizesWhenScaling ? 576.0 : requestedSize
        let (lines, pointSize) = fitted ? try fittedLayout(runs, reference: reference, maximum: maximum) : (try layout(runs, reference: reference, pointSize: requestedSize), requestedSize)
        let lineHeight = CGFloat(pointSize * 23 / 12)
        let height = blockHeight(lines, pointSize: pointSize)
        if height > size.height - margin * 2 {
            guard options.allowBreaks && !options.flashcards else { throw AppFailure("\(reference) does not fit on one page. Increase page size or reduce PDF text size.") }
            overflow.append(reference)
        }
        if forcePage || !pageOpen || top - height - keepWithNext < margin { newPage(side) }
        let centered = options.flashcards && options.centerFlashcards
        let blockTop = centered ? (size.height + height) / 2 : top
        if let destination {
            context.addDestination(Self.destinationName(destination), at: CGPoint(x: margin, y: blockTop))
            if anchors[destination] == nil { anchors[destination] = PDFAnchor(page: pageCount - 1, point: CGPoint(x: margin, y: blockTop)) }
        }
        var baseline = blockTop - CGFloat(pointSize)
        for line in lines {
            if baseline - CGFloat(pointSize) / 4 - 2 < margin { newPage(side); baseline = top - CGFloat(pointSize) }
            let start = centered ? (size.width - line.reduce(CGFloat.zero) { $0 + $1.width }) / 2 : margin
            // Highlights and link areas use each part's measured position. CoreText doesn't draw text
            // backgrounds, so highlights are filled in first, as line-high bands under the text.
            var x = start
            for part in line {
                if let highlight = documents.background(for: part.run) {
                    context.setFillColor(highlight.cgColor)
                    context.fill(CGRect(x: x, y: baseline - CGFloat(pointSize) * 0.28, width: part.width, height: CGFloat(pointSize) * 1.18))
                }
                if options.pdfLinks, let target = part.run.target {
                    context.setDestination(Self.destinationName(target), for: CGRect(x: x, y: baseline - CGFloat(pointSize) / 4 - 2, width: part.width, height: CGFloat(pointSize)))
                }
                x += part.width
            }
            // The text goes down a whole line at a time (split only where a contrasting outline changes
            // color), which is far fewer drawing calls than one per word.
            x = start
            var index = line.startIndex
            var pieces = [(text: NSAttributedString, color: Int, origin: CGPoint)]()
            while index < line.endIndex {
                let outlineColor = outline?.colors[documents.colorIndex(of: line[index].run)]
                var end = index + 1
                while end < line.endIndex, outline?.colors[documents.colorIndex(of: line[end].run)] == outlineColor { end += 1 }
                let text = NSMutableAttributedString()
                var width = CGFloat.zero
                for part in line[index..<end] {
                    text.append(NSAttributedString(string: part.run.text, attributes: part.attributes))
                    width += part.width
                }
                pieces.append((text, documents.colorIndex(of: line[index].run), CGPoint(x: x, y: baseline)))
                x += width
                index = end
            }
            // The whole line's outline first, then its text, so no piece's outline covers a neighbor's letters.
            context.textMatrix = .identity
            if let outline { for piece in pieces { drawOutline(piece.text, outline: outline, color: piece.color, pointSize: CGFloat(pointSize), at: piece.origin) } }
            for piece in pieces {
                context.textPosition = piece.origin
                CTLineDraw(CTLineCreateWithAttributedString(piece.text as CFAttributedString), context)
            }
            baseline -= lineHeight
        }
        top = baseline + lineHeight - CGFloat(pointSize) / 4 - spacingAfter
    }

    /// Draws the outline of one piece of text, when it's on: the letters traced with a thick border of the
    /// outline color, for the text to be drawn on top of. The border is drawn in a transparency layer, so
    /// where neighboring letters' borders overlap it stays one even color, however transparent.
    /// `color` is the piece's text color index, which picks its outline color.
    private func drawOutline(_ text: NSAttributedString, outline: Outline, color: Int, pointSize: CGFloat, at origin: CGPoint) {
        guard outline.opacity > 0 else { return }
        let outlineColor = outline.colors[color]
        // The border is the same text, filled and stroked in the outline color (Core Text takes both colors
        // from the text's attributes, not the context). A stroke reaches half its width outside each
        // letter: a thin border at Size 0, thicker with Size. Its width is in percent of the font size,
        // negative to fill as well as stroke.
        let width = 2 * (pointSize / 12 + outline.spread)
        /// The text traced with a border `width` wide in `color`.
        func border(_ width: CGFloat, _ color: CGColor) -> CTLine {
            let border = NSMutableAttributedString(attributedString: text)
            let whole = NSRange(location: 0, length: border.length)
            border.addAttribute(NSAttributedString.Key(kCTForegroundColorAttributeName as String), value: color, range: whole)
            border.addAttribute(NSAttributedString.Key(kCTStrokeColorAttributeName as String), value: color, range: whole)
            border.addAttribute(NSAttributedString.Key(kCTStrokeWidthAttributeName as String), value: -100 * width / pointSize, range: whole)
            return CTLineCreateWithAttributedString(border as CFAttributedString)
        }
        context.saveGState()
        context.setAlpha(outline.opacity)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        if outline.blur > 0 {
            // Softness as shapes: faint rings, each the letters' own outline drawn wider than the last,
            // widest first. Where they overlap their color builds up, so the outline fades from solid at
            // the letters to nothing at its outer edge, following each letter's shape. A wider fade gets
            // more rings, so they stay too close together to see.
            let rings = outline.rings
            // Each ring's strength, so that together they always build up to the same strength next to the letters.
            let alpha = 1 - pow(1 - SoftnessRings.buildUp, 1 / CGFloat(rings))
            let faint = outlineColor.copy(alpha: alpha) ?? outlineColor
            for ring in stride(from: rings, through: 1, by: -1) {
                context.textPosition = origin
                let reach = outline.blur * SoftnessRings.reach * CGFloat(ring) / CGFloat(rings)
                CTLineDraw(border(width + 2 * reach, faint), context)
            }
        }
        context.textPosition = origin
        CTLineDraw(border(width, outlineColor), context)
        context.endTransparencyLayer()
        context.restoreGState()
    }

    private func newPage(_ side: Side) {
        if pageOpen { context.endPDFPage() }
        context.beginPDFPage(nil)
        pageCount += 1
        // The background goes down first, so the text is drawn on top of it.
        (side == .back ? backBackground : frontBackground)?.draw(in: context, page: size, fit: options.backgroundFit)
        pageOpen = true
        top = size.height - margin
    }

    /// Internal links are written as named PDF destinations while drawing, so the finished PDF never
    /// has to be re-parsed and re-serialized by PDFKit to add annotations.
    private static func destinationName(_ index: Int) -> CFString { "verse-\(index)" as CFString }

    /// Widths already measured, by text, font and size: words like "the" and the spaces between words
    /// repeat thousands of times, so most measuring becomes a lookup.
    private struct WidthKey: Hashable { let text: String, font: Int, size: Double }
    private var widths = [WidthKey: CGFloat]()

    /// Text attributes already built, by everything they depend on: a few dozen styles cover a whole
    /// document, so they're built once each rather than once per run.
    private struct StyleKey: Hashable { let font: Int, color: Int, background: Int?, below: [Int], underline: Bool, doubleUnderline: Bool, thickUnderline: Bool, subscripted: Bool, superscripted: Bool, list: Int?, size: Double }
    private var styles = [StyleKey: [NSAttributedString.Key: Any]]()
    private var fontsBySize = [Double: [NSFont]]()

    /// The run's text split into alternating runs of spaces and non-spaces.
    private static func fragments(_ text: String) -> [(text: Substring, space: Bool)] {
        var result = [(text: Substring, space: Bool)]()
        var start = text.startIndex
        var space = text.first?.isWhitespace ?? false
        for index in text.indices where text[index].isWhitespace != space {
            result.append((text[start..<index], space))
            start = index
            space.toggle()
        }
        if start < text.endIndex { result.append((text[start...], space)) }
        return result
    }

    /// Splits runs into word/space fragments and measures each one at `pointSize`.
    private func measure(_ runs: [Run], pointSize: Double) -> [Group] {
        let fonts = fontsBySize[pointSize] ?? documents.fonts(size: pointSize, family: options.pdfFont)
        fontsBySize[pointSize] = fonts
        var groups = [Group]()
        for run in runs {
            let font = run.fontIndex
            let style = StyleKey(font: font, color: run.color.rawValue, background: run.background?.rawValue, below: run.backgroundsBelow.map(\.rawValue), underline: run.underline, doubleUnderline: run.doubleUnderline, thickUnderline: run.thickUnderline, subscripted: run.subscripted, superscripted: run.superscripted, list: run.list, size: pointSize)
            let attrs = styles[style] ?? documents.attributes(run, size: pointSize, fonts: fonts)
            styles[style] = attrs
            for piece in Self.fragments(run.text) {
                var fragment = run
                fragment.text = String(piece.text)
                let space = piece.space
                let key = WidthKey(text: fragment.text, font: font, size: pointSize)
                let width: CGFloat
                if let known = widths[key] {
                    width = known
                } else {
                    let line = CTLineCreateWithAttributedString(NSAttributedString(string: fragment.text, attributes: attrs) as CFAttributedString)
                    width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
                    widths[key] = width
                }
                if groups.last?.space != space { groups.append(Group(parts: [], space: space, width: 0)) }
                groups[groups.count - 1].parts.append(Part(run: fragment, attributes: attrs, width: width))
                groups[groups.count - 1].width += width
            }
        }
        return groups
    }

    /// Breaks measured groups into lines. `scale` multiplies every measured width, so a layout measured
    /// once can be line-broken at other sizes (width is proportional to point size) without re-measuring.
    private func breakLines(_ groups: [Group], reference: String, scale: CGFloat = 1) throws -> [[Part]] {
        var lines = [[Part]](), current = [Part](), width: CGFloat = 0, pending: Group?
        for group in groups {
            if group.space {
                // A line break ends the line; each further one leaves a blank line (verses on a card's back, the key's lines).
                let breaks = group.parts.reduce(0) { $0 + $1.run.text.reduce(0) { $1.isNewline ? $0 + 1 : $0 } }
                if breaks > 0 {
                    lines.append(current)
                    lines += Array(repeating: [], count: breaks - 1)
                    current = []; width = 0; pending = nil
                } else {
                    pending = group
                }
                continue
            }
            let groupWidth = group.width * scale, pendingWidth = (pending?.width ?? 0) * scale
            guard groupWidth <= available else { throw AppFailure("\(reference): a complete word with punctuation/subscript is wider than the page. Increase page width or reduce text size.") }
            if width > 0 && width + pendingWidth + groupWidth > available { lines.append(current); current = []; width = 0 }
            if width > 0, let pending { current += pending.parts; width += pendingWidth }
            current += group.parts
            width += groupWidth
            pending = nil
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }

    private func layout(_ runs: [Run], reference: String, pointSize: Double) throws -> [[Part]] {
        try breakLines(measure(runs, pointSize: pointSize), reference: reference)
    }

    private func blockHeight(_ lines: [[Part]], pointSize: Double) -> CGFloat {
        CGFloat(pointSize * 1.25 + 2) + CGFloat(max(0, lines.count - 1)) * CGFloat(pointSize * 23 / 12)
    }

    /// Finds the largest size that fits a flash-card page. Four points remains the emergency scaling floor.
    /// The text is measured once at the maximum size; the binary search then only re-breaks lines with
    /// scaled widths (cheap), and real CoreText layout happens again only for the chosen size.
    private func fittedLayout(_ runs: [Run], reference: String, maximum: Double) throws -> (lines: [[Part]], pointSize: Double) {
        let availableHeight = size.height - margin * 2
        func fits(_ lines: [[Part]], _ pointSize: Double) -> Bool { blockHeight(lines, pointSize: pointSize) <= availableHeight }
        let measured = measure(runs, pointSize: maximum)
        if let lines = try? breakLines(measured, reference: reference), fits(lines, maximum) {
            return (lines, maximum)
        }
        func estimatedFit(_ pointSize: Double) -> Bool {
            (try? breakLines(measured, reference: reference, scale: CGFloat(pointSize / maximum))).map { fits($0, pointSize) } ?? false
        }
        let minimum = 4.0
        var lower = minimum, upper = maximum
        for _ in 0..<10 {
            let candidate = (lower + upper) / 2
            if estimatedFit(candidate) { lower = candidate } else { upper = candidate }
        }
        // Widths are very nearly but not exactly proportional to size (e.g. fonts with optical sizes),
        // so confirm with a real layout and step down slightly in the rare case it doesn't fit.
        var candidate = lower
        while candidate > minimum {
            if let lines = try? layout(runs, reference: reference, pointSize: candidate), fits(lines, candidate) {
                return (lines, candidate)
            }
            candidate = max(minimum, candidate * 0.97)
        }
        guard let lines = try? layout(runs, reference: reference, pointSize: minimum), fits(lines, minimum) else {
            throw AppFailure("\(reference) does not fit on one flash card even when scaled to 4 points. Increase the page size.")
        }
        return (lines, minimum)
    }
}

/// PNG images of a PDF's pages with a transparent background (the pages have no fill of their own), which
/// GIMP, Photoshop, Canva and other image tools open as transparent.
enum PNGPages {
    /// 300 pixels per inch: print quality, and sharp when scaled down in a design.
    static let pixelsPerInch: CGFloat = 300

    /// One PNG per page, in order.
    static func images(fromPDF data: Data, pixelsPerInch: CGFloat = pixelsPerInch) throws -> [Data] {
        guard let provider = CGDataProvider(data: data as CFData), let document = CGPDFDocument(provider), document.numberOfPages > 0 else {
            throw AppFailure("The pages couldn't be prepared as images.")
        }
        let scale = pixelsPerInch / 72
        return try (1...document.numberOfPages).map { number in
            try Task.checkCancellation()
            guard let page = document.page(at: number) else { throw AppFailure("Page \(number) couldn't be drawn.") }
            let box = page.getBoxRect(.mediaBox)
            let width = Int((box.width * scale).rounded()), height = Int((box.height * scale).rounded())
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                throw AppFailure("There isn't enough memory to draw page \(number) as an image.")
            }
            // A new bitmap is fully transparent; only the text, highlights and outlines are drawn on it.
            context.clear(CGRect(x: 0, y: 0, width: width, height: height))
            context.interpolationQuality = .high
            context.setShouldAntialias(true)
            context.setAllowsFontSmoothing(false)   // smoothing assumes an opaque background behind the text
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -box.minX, y: -box.minY)
            context.drawPDFPage(page)
            guard let image = context.makeImage() else { throw AppFailure("Page \(number) couldn't be drawn.") }
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
                throw AppFailure("PNG images can't be made on this Mac.")
            }
            // The resolution is recorded too, so the image opens at the page's size in print-aware apps.
            CGImageDestinationAddImage(destination, image, [kCGImagePropertyDPIWidth: pixelsPerInch, kCGImagePropertyDPIHeight: pixelsPerInch] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { throw AppFailure("Page \(number) couldn't be saved as PNG.") }
            return output as Data
        }
    }

    /// The images' file names, in page order and sorting in that order: "Name 01.png"…, or for flash
    /// cards (a front and a back page each) "Name 01 front.png", "Name 01 back.png"…
    static func fileNames(_ name: String, count: Int, flashcards: Bool) -> [String] {
        let numbered = flashcards ? (count + 1) / 2 : count
        let digits = max(2, String(numbered).count)
        func padded(_ number: Int) -> String {
            let text = String(number)
            return String(repeating: "0", count: max(0, digits - text.count)) + text
        }
        return (0..<count).map { index in
            flashcards ? "\(name) \(padded(index / 2 + 1)) \(index % 2 == 0 ? "front" : "back").png" : "\(name) \(padded(index + 1)).png"
        }
    }

    /// Writes the images into a folder at `folder` (made if needed; same-named images are replaced).
    static func write(_ images: [Data], named name: String, flashcards: Bool, to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (image, file) in zip(images, fileNames(name, count: images.count, flashcards: flashcards)) {
            try image.write(to: folder.appendingPathComponent(file), options: .atomic)
        }
    }
}
