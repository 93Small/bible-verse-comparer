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
    /// One word or space: its text, its resolved style index, optional link target, and measured width.
    /// Lines are drawn whole from their parts, so a part needs no CoreText line of its own.
    struct Part { let text: String; let styleIndex: Int; let target: Int?; let width: CGFloat }
    /// Consecutive word parts (or consecutive spaces), which are kept together when breaking lines.
    struct Group { var parts: [Part]; var space: Bool; var width: CGFloat }
    /// Pre-bridged CoreFoundation attributes and resolved highlight/color for one distinct run style.
    private struct ResolvedStyle {
        let attributes: CFDictionary
        let highlight: NSColor?
        let highlightCG: CGColor?
        let colorIndex: Int
    }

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
    /// Pre-converted text and highlight CGColors, avoiding repeated NSColor -> CGColor bridging in CoreText.
    private let textCGColors: [CGColor]
    private let highlightCGColors: [CGColor?]
    /// The same pages as SVG, when the documents ask for them (SVG export).
    private let svg: SVGPages?
    /// Each side's background as SVG pages embed it (only when recording SVG).
    private let frontSVGBackground: (url: String, size: CGSize)?, backSVGBackground: (url: String, size: CGSize)?
    /// The SVG pages drawn, once the renderer is closed (empty unless the documents record SVG).
    var svgPages: [String] { svg?.pages ?? [] }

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
        textCGColors = documents.textColors.map(\.cgColor)
        highlightCGColors = documents.highlightColors.map { $0?.cgColor }
        svg = documents.recordsSVG ? SVGPages(size: size) : nil
        // SVG pages embed their background in every page file; it's prepared once.
        let front = documents.recordsSVG ? try frontBackground?.svgEmbedding() : nil
        frontSVGBackground = front
        backSVGBackground = documents.recordsSVG && options.flashcards && !options.sameBackgroundBothSides ? try backBackground?.svgEmbedding() : front
    }

    /// Finishes the PDF; safe to call more than once (pdf() also calls it on errors).
    func close() {
        guard !closed else { return }
        if pageOpen { context.endPDFPage(); pageOpen = false }
        context.closePDF()
        svg?.finishPage()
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
        let ptSize = CGFloat(pointSize)
        let highlightOffset = ptSize * 0.28, highlightHeight = ptSize * 1.18
        let linkOffset = ptSize / 4 + 2
        let pdfLinks = options.pdfLinks
        var combined = ""
        combined.reserveCapacity(128)
        var spans = [(location: Int, length: Int, styleIndex: Int)]()
        spans.reserveCapacity(16)

        func buildAttributed(_ slice: ArraySlice<Part>) -> (text: CFMutableAttributedString, width: CGFloat) {
            combined.removeAll(keepingCapacity: true)
            spans.removeAll(keepingCapacity: true)
            var width = CGFloat.zero
            var utf16Offset = 0
            for part in slice {
                let len = part.text.utf16.count
                combined += part.text
                if len > 0 {
                    if let last = spans.last, last.styleIndex == part.styleIndex {
                        spans[spans.count - 1].length += len
                    } else {
                        spans.append((utf16Offset, len, part.styleIndex))
                    }
                    utf16Offset += len
                }
                width += part.width
            }
            let cfText = CFAttributedStringCreateMutable(kCFAllocatorDefault, 0)!
            CFAttributedStringBeginEditing(cfText)
            CFAttributedStringReplaceString(cfText, CFRange(location: 0, length: 0), combined as CFString)
            for span in spans {
                CFAttributedStringSetAttributes(
                    cfText,
                    CFRange(location: span.location, length: span.length),
                    resolvedStyles[span.styleIndex].attributes,
                    false
                )
            }
            CFAttributedStringEndEditing(cfText)
            return (cfText, width)
        }

        for line in lines {
            if baseline - ptSize / 4 - 2 < margin { newPage(side); baseline = top - ptSize }
            let start = centered ? (size.width - line.reduce(CGFloat.zero) { $0 + $1.width }) / 2 : margin
            // Highlights and link areas use each part's measured position. CoreText doesn't draw text
            // backgrounds, so highlights are filled in first, as line-high bands under the text.
            var x = start
            for part in line {
                let style = resolvedStyles[part.styleIndex]
                if let cg = style.highlightCG {
                    context.setFillColor(cg)
                    let band = CGRect(x: x, y: baseline - highlightOffset, width: part.width, height: highlightHeight)
                    context.fill(band)
                    if let svg, let ns = style.highlight { svg.fill(band, color: ns) }
                }
                if pdfLinks, let target = part.target {
                    context.setDestination(Self.destinationName(target), for: CGRect(x: x, y: baseline - linkOffset, width: part.width, height: ptSize))
                }
                x += part.width
            }
            // The text goes down a whole line at a time (split only where a contrasting outline changes
            // color), which is far fewer drawing calls than one per word.
            context.textMatrix = .identity
            if let outline {
                x = start
                var index = line.startIndex
                var pieces = [(text: CFMutableAttributedString, color: Int, origin: CGPoint)]()
                while index < line.endIndex {
                    let firstColor = resolvedStyles[line[index].styleIndex].colorIndex
                    let outlineColor = outline.colors[firstColor]
                    var end = index + 1
                    while end < line.endIndex, outline.colors[resolvedStyles[line[end].styleIndex].colorIndex] == outlineColor { end += 1 }
                    let built = buildAttributed(line[index..<end])
                    pieces.append((built.text, firstColor, CGPoint(x: x, y: baseline)))
                    x += built.width
                    index = end
                }
                // The whole line's outline first, then its text, so no piece's outline covers a neighbor's letters.
                for piece in pieces { drawOutline(piece.text as NSAttributedString, outline: outline, color: piece.color, pointSize: ptSize, at: piece.origin) }
                for piece in pieces {
                    context.textPosition = piece.origin
                    CTLineDraw(CTLineCreateWithAttributedString(piece.text), context)
                    if let svg { svg.text(piece.text as NSAttributedString, at: piece.origin) }
                }
            } else if !line.isEmpty {
                let built = buildAttributed(line[...])
                let origin = CGPoint(x: start, y: baseline)
                context.textPosition = origin
                CTLineDraw(CTLineCreateWithAttributedString(built.text), context)
                if let svg { svg.text(built.text as NSAttributedString, at: origin) }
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
        if let svg {
            let rings = outline.blur > 0 ? stride(from: outline.rings, through: 1, by: -1).map { ring in
                (width: width + 2 * outline.blur * SoftnessRings.reach * CGFloat(ring) / CGFloat(outline.rings),
                 alpha: 1 - pow(1 - SoftnessRings.buildUp, 1 / CGFloat(outline.rings)))
            } : []
            svg.outline(text, at: origin, width: width, pointSize: pointSize, color: outlineColor, opacity: outline.opacity, rings: rings)
        }
    }

    private func newPage(_ side: Side) {
        if pageOpen { context.endPDFPage() }
        context.beginPDFPage(nil)
        svg?.newPage()
        pageCount += 1
        // The background goes down first, so the text is drawn on top of it.
        (side == .back ? backBackground : frontBackground)?.draw(in: context, page: size, fit: options.backgroundFit)
        if let background = side == .back ? backSVGBackground : frontSVGBackground {
            svg?.image(background.url, in: options.backgroundFit.rect(for: background.size, on: size))
        }
        pageOpen = true
        top = size.height - margin
    }

    /// Internal links are written as named PDF destinations while drawing, so the finished PDF never
    /// has to be re-parsed and re-serialized by PDFKit to add annotations.
    private static func destinationName(_ index: Int) -> CFString { "verse-\(index)" as CFString }

    /// Widths already measured for one point size, indexed by fontIndex (0..<8) -> text.
    /// Kept in a reference-type box so lookups/inserts never trigger Copy-on-Write on the outer dictionary.
    private final class SizeWidths {
        var byFont = [[String: CGFloat]](repeating: [:], count: 8)
    }
    private var widthsBySize = [Double: SizeWidths]()
    /// Font-only CoreFoundation attribute dictionaries for measuring uncached widths without bridging.
    private var fontAttrsBySize = [Double: [CFDictionary]]()

    /// Text attributes already built, by everything they depend on: a few dozen styles cover a whole
    /// document, so they're built and bridged to CFDictionary once each rather than once per run.
    private struct StyleKey: Hashable { let font: Int, color: Int, background: Int?, below: [RunColor], underline: Bool, doubleUnderline: Bool, thickUnderline: Bool, dottedUnderline: Bool, subscripted: Bool, superscripted: Bool, list: Int?, size: Double }
    private var styleIndices = [StyleKey: Int]()
    private var resolvedStyles = [ResolvedStyle]()
    private var fontsBySize = [Double: [NSFont]]()

    /// Streams alternating runs of whitespace and non-whitespace without allocating an intermediate array.
    private static func forEachFragment(_ text: String, _ body: (Substring, Bool) -> Void) {
        guard let first = text.first else { return }
        var start = text.startIndex
        var space = first.isWhitespace
        var index = text.index(after: start)
        while index < text.endIndex {
            let isSpace = text[index].isWhitespace
            if isSpace != space {
                body(text[start..<index], space)
                start = index
                space = isSpace
            }
            index = text.index(after: index)
        }
        body(text[start..<text.endIndex], space)
    }

    /// Builds CoreFoundation text attributes for a run at `pointSize`. When SVG isn't being recorded,
    /// passes CGColor directly via `kCTForegroundColorAttributeName` and omits backgroundColor (which
    /// CoreText ignores) so CoreText skips AppKit NSColor bridging on every line.
    private static func cfAttributes(
        for run: Run, documents: Documents, pointSize: Double, fonts: [NSFont],
        textCGColors: [CGColor], forSVG: Bool
    ) -> CFDictionary {
        if forSVG {
            return (documents.attributes(run, size: pointSize, fonts: fonts) as NSDictionary) as CFDictionary
        }
        let colorIdx = documents.colorIndex(of: run)
        let dict = NSMutableDictionary(capacity: 5)
        dict[kCTFontAttributeName as String] = fonts[run.fontIndex]
        dict[kCTForegroundColorAttributeName as String] = textCGColors[colorIdx]
        if run.doubleUnderline { dict[NSAttributedString.Key.underlineStyle.rawValue] = NSUnderlineStyle.double.rawValue }
        else if run.thickUnderline { dict[NSAttributedString.Key.underlineStyle.rawValue] = NSUnderlineStyle.thick.rawValue }
        else if run.underline { dict[NSAttributedString.Key.underlineStyle.rawValue] = NSUnderlineStyle.single.rawValue }
        else if run.dottedUnderline { dict[NSAttributedString.Key.underlineStyle.rawValue] = NSUnderlineStyle.single.union(.patternDot).rawValue }
        if run.subscripted { dict[NSAttributedString.Key.baselineOffset.rawValue] = -pointSize / 4 }
        else if run.superscripted { dict[NSAttributedString.Key.baselineOffset.rawValue] = pointSize / 3 }
        return dict as CFDictionary
    }

    /// Pre-shaped line ready to draw into the PDF context without further CoreText shaping.
    private struct PreparedPiece: @unchecked Sendable {
        let ctLine: CTLine
        let cfText: CFMutableAttributedString?
        let color: Int
        let xOffset: CGFloat
    }
    private struct PreparedHighlight: @unchecked Sendable {
        let xOffset: CGFloat
        let width: CGFloat
        let cgColor: CGColor
        let nsColor: NSColor?
    }
    private struct PreparedLine: @unchecked Sendable {
        let totalWidth: CGFloat
        let highlights: [PreparedHighlight]
        let links: [(xOffset: CGFloat, width: CGFloat, target: Int)]
        let pieces: [PreparedPiece]
    }
    private struct PreparedBlock: @unchecked Sendable {
        let reference: String
        let destination: Int
        let lines: [PreparedLine]
    }

    /// Immutable font/color snapshot shared across concurrent verse-shaping workers.
    private struct RenderSnapshot: @unchecked Sendable {
        let fonts: [NSFont]
        let fontAttrs: [CFDictionary]
        let textCGColors: [CGColor]
        let highlightCGColors: [CGColor?]
    }

    /// Per-worker scratch caches kept across batches so concurrent shaping stays lock-free and warm.
    private final class WorkerState: @unchecked Sendable {
        var widths = [[String: CGFloat]](repeating: [:], count: 8)
        var styleIndices = [StyleKey: Int]()
        var resolvedStyles = [ResolvedStyle]()
        var combined = ""
        var spans = [(location: Int, length: Int, styleIndex: Int)]()
    }

    /// Marks, measures, line-breaks, and shapes a range of verses in parallel batches across CPU cores,
    /// then draws the resulting `CTLine`s sequentially into the PDF context in verse order.
    func drawVerses(_ indices: Range<Int>, forceFirstPage: Bool, pointSize: Double) throws {
        guard !indices.isEmpty else { return }
        let outline = frontOutline
        let needsCFText = outline != nil || svg != nil
        let pdfLinks = options.pdfLinks
        let forSVG = svg != nil
        let fonts: [NSFont]
        let fontAttrs: [CFDictionary]
        if let cached = fontsBySize[pointSize], let cachedAttrs = fontAttrsBySize[pointSize] {
            fonts = cached
            fontAttrs = cachedAttrs
        } else {
            fonts = documents.fonts(size: pointSize, family: options.pdfFont)
            fontsBySize[pointSize] = fonts
            fontAttrs = fonts.map { [kCTFontAttributeName as String: $0] as CFDictionary }
            fontAttrsBySize[pointSize] = fontAttrs
        }

        // Snapshot immutable state for Sendable worker closures.
        let docs = documents
        let avail = available
        let snapshot = RenderSnapshot(fonts: fonts, fontAttrs: fontAttrs, textCGColors: textCGColors, highlightCGColors: highlightCGColors)
        let outlineColors = outline?.colors
        let workerCount = min(max(ProcessInfo.processInfo.activeProcessorCount, 1), 8)
        let workers = (0..<workerCount).map { _ in WorkerState() }
        let batchSize = 256

        let ptSize = CGFloat(pointSize)
        let lineHeight = CGFloat(pointSize * 23 / 12)
        let highlightOffset = ptSize * 0.28, highlightHeight = ptSize * 1.18
        let linkOffset = ptSize / 4 + 2
        let maxHeight = size.height - margin * 2
        let allowBreaks = options.allowBreaks && !options.flashcards
        var forcePage = forceFirstPage

        var batchStart = indices.lowerBound
        while batchStart < indices.upperBound && !Task.isCancelled {
            let batchOffset = batchStart
            let batchEnd = min(batchOffset + batchSize, indices.upperBound)
            let count = batchEnd - batchOffset
            let slots = Locked([Result<PreparedBlock, Error>?](repeating: nil, count: count))
            let activeWorkers = min(workerCount, count)
            let chunk = (count + activeWorkers - 1) / activeWorkers

            DispatchQueue.concurrentPerform(iterations: activeWorkers) { workerID in
                let localStart = workerID * chunk
                let localEnd = min(localStart + chunk, count)
                guard localStart < localEnd else { return }
                let state = workers[workerID]
                var localResults = [(offset: Int, result: Result<PreparedBlock, Error>)]()
                localResults.reserveCapacity(localEnd - localStart)

                for localOffset in localStart..<localEnd {
                    if Task.isCancelled { break }
                    let verseIndex = batchOffset + localOffset
                    let reference = docs.reference(verseIndex)
                    let runs = docs.full(verseIndex)

                    // Measure runs into word/space groups using this worker's width and style caches.
                    var groups = [Group]()
                    groups.reserveCapacity(runs.count * 2)
                    for run in runs {
                        let font = run.fontIndex
                        let style = StyleKey(font: font, color: run.color.rawValue, background: run.background?.rawValue, below: run.backgroundsBelow, underline: run.underline, doubleUnderline: run.doubleUnderline, thickUnderline: run.thickUnderline, dottedUnderline: run.dottedUnderline, subscripted: run.subscripted, superscripted: run.superscripted, list: run.list, size: pointSize)
                        let styleIndex: Int
                        if let existing = state.styleIndices[style] {
                            styleIndex = existing
                        } else {
                            let attrs = Self.cfAttributes(for: run, documents: docs, pointSize: pointSize, fonts: snapshot.fonts, textCGColors: snapshot.textCGColors, forSVG: forSVG)
                            let highlight: NSColor?
                            let highlightCG: CGColor?
                            if run.backgroundsBelow.isEmpty && run.list == nil {
                                if let slot = run.background {
                                    highlight = docs.highlightColors[slot.rawValue]
                                    highlightCG = snapshot.highlightCGColors[slot.rawValue]
                                } else {
                                    highlight = nil
                                    highlightCG = nil
                                }
                            } else {
                                highlight = docs.background(for: run)
                                highlightCG = highlight?.cgColor
                            }
                            styleIndex = state.resolvedStyles.count
                            state.resolvedStyles.append(ResolvedStyle(
                                attributes: attrs,
                                highlight: highlight,
                                highlightCG: highlightCG,
                                colorIndex: docs.colorIndex(of: run)
                            ))
                            state.styleIndices[style] = styleIndex
                        }
                        let target = run.target
                        let measureAttr = snapshot.fontAttrs[font]
                        Self.forEachFragment(run.text) { piece, space in
                            let fragmentText = piece == " " ? " " : String(piece)
                            let width: CGFloat
                            if let known = state.widths[font][fragmentText] {
                                width = known
                            } else {
                                let cfStr = CFAttributedStringCreate(kCFAllocatorDefault, fragmentText as CFString, measureAttr)!
                                let line = CTLineCreateWithAttributedString(cfStr)
                                width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
                                state.widths[font][fragmentText] = width
                            }
                            if groups.last?.space != space { groups.append(Group(parts: [], space: space, width: 0)) }
                            groups[groups.count - 1].parts.append(Part(text: fragmentText, styleIndex: styleIndex, target: target, width: width))
                            groups[groups.count - 1].width += width
                        }
                    }

                    // Break lines and shape each line's CTLine(s) on this worker thread.
                    do {
                        let rawLines = try Self.breakLines(groups, available: avail, reference: reference)
                        var preparedLines = [PreparedLine]()
                        preparedLines.reserveCapacity(rawLines.count)

                        func shapeSlice(_ slice: ArraySlice<Part>) -> (ctLine: CTLine, cfText: CFMutableAttributedString?, width: CGFloat) {
                            state.combined.removeAll(keepingCapacity: true)
                            state.spans.removeAll(keepingCapacity: true)
                            var width = CGFloat.zero
                            var utf16Offset = 0
                            for part in slice {
                                let len = part.text.utf16.count
                                state.combined += part.text
                                if len > 0 {
                                    if let last = state.spans.last, last.styleIndex == part.styleIndex {
                                        state.spans[state.spans.count - 1].length += len
                                    } else {
                                        state.spans.append((utf16Offset, len, part.styleIndex))
                                    }
                                    utf16Offset += len
                                }
                                width += part.width
                            }
                            let cfText = CFAttributedStringCreateMutable(kCFAllocatorDefault, 0)!
                            CFAttributedStringBeginEditing(cfText)
                            CFAttributedStringReplaceString(cfText, CFRange(location: 0, length: 0), state.combined as CFString)
                            for span in state.spans {
                                CFAttributedStringSetAttributes(
                                    cfText,
                                    CFRange(location: span.location, length: span.length),
                                    state.resolvedStyles[span.styleIndex].attributes,
                                    false
                                )
                            }
                            CFAttributedStringEndEditing(cfText)
                            let ctLine = CTLineCreateWithAttributedString(cfText)
                            return (ctLine, needsCFText ? cfText : nil, width)
                        }

                        for line in rawLines {
                            var highlights = [PreparedHighlight]()
                            var links = [(xOffset: CGFloat, width: CGFloat, target: Int)]()
                            var x = CGFloat.zero
                            for part in line {
                                let style = state.resolvedStyles[part.styleIndex]
                                if let cg = style.highlightCG {
                                    highlights.append(PreparedHighlight(xOffset: x, width: part.width, cgColor: cg, nsColor: forSVG ? style.highlight : nil))
                                }
                                if pdfLinks, let target = part.target {
                                    links.append((x, part.width, target))
                                }
                                x += part.width
                            }
                            var pieces = [PreparedPiece]()
                            if let outlineColors {
                                var pieceX = CGFloat.zero
                                var idx = line.startIndex
                                while idx < line.endIndex {
                                    let firstColor = state.resolvedStyles[line[idx].styleIndex].colorIndex
                                    let outlineColor = outlineColors[firstColor]
                                    var end = idx + 1
                                    while end < line.endIndex, outlineColors[state.resolvedStyles[line[end].styleIndex].colorIndex] == outlineColor { end += 1 }
                                    let shaped = shapeSlice(line[idx..<end])
                                    pieces.append(PreparedPiece(ctLine: shaped.ctLine, cfText: shaped.cfText, color: firstColor, xOffset: pieceX))
                                    pieceX += shaped.width
                                    idx = end
                                }
                            } else if !line.isEmpty {
                                let shaped = shapeSlice(line[...])
                                pieces.append(PreparedPiece(ctLine: shaped.ctLine, cfText: shaped.cfText, color: 0, xOffset: 0))
                            }
                            preparedLines.append(PreparedLine(totalWidth: x, highlights: highlights, links: links, pieces: pieces))
                        }
                        localResults.append((localOffset, .success(PreparedBlock(reference: reference, destination: verseIndex, lines: preparedLines))))
                    } catch {
                        localResults.append((localOffset, .failure(error)))
                    }
                }
                slots.withLock { array in
                    for item in localResults { array[item.offset] = item.result }
                }
            }

            if Task.isCancelled { break }
            let completed = slots.withLock { $0 }
            for slot in completed {
                guard let slot else { break }
                if Task.isCancelled { break }
                let block = try slot.get()
                let height = CGFloat(pointSize * 1.25 + 2) + CGFloat(max(0, block.lines.count - 1)) * lineHeight
                if height > maxHeight {
                    guard allowBreaks else { throw AppFailure("\(block.reference) does not fit on one page. Increase page size or reduce PDF text size.") }
                    overflow.append(block.reference)
                }
                if forcePage || !pageOpen || top - height < margin { newPage(.front) }
                forcePage = false
                let blockTop = top
                context.addDestination(Self.destinationName(block.destination), at: CGPoint(x: margin, y: blockTop))
                if anchors[block.destination] == nil { anchors[block.destination] = PDFAnchor(page: pageCount - 1, point: CGPoint(x: margin, y: blockTop)) }
                var baseline = blockTop - ptSize
                for line in block.lines {
                    if baseline - ptSize / 4 - 2 < margin { newPage(.front); baseline = top - ptSize }
                    for highlight in line.highlights {
                        context.setFillColor(highlight.cgColor)
                        let band = CGRect(x: margin + highlight.xOffset, y: baseline - highlightOffset, width: highlight.width, height: highlightHeight)
                        context.fill(band)
                        if let svg, let ns = highlight.nsColor { svg.fill(band, color: ns) }
                    }
                    for link in line.links {
                        context.setDestination(Self.destinationName(link.target), for: CGRect(x: margin + link.xOffset, y: baseline - linkOffset, width: link.width, height: ptSize))
                    }
                    context.textMatrix = .identity
                    if let outline {
                        for piece in line.pieces {
                            if let cfText = piece.cfText {
                                drawOutline(cfText as NSAttributedString, outline: outline, color: piece.color, pointSize: ptSize, at: CGPoint(x: margin + piece.xOffset, y: baseline))
                            }
                        }
                    }
                    for piece in line.pieces {
                        let origin = CGPoint(x: margin + piece.xOffset, y: baseline)
                        context.textPosition = origin
                        CTLineDraw(piece.ctLine, context)
                        if let svg, let cfText = piece.cfText { svg.text(cfText as NSAttributedString, at: origin) }
                    }
                    baseline -= lineHeight
                }
                top = baseline + lineHeight - ptSize / 4 - 12
            }
            batchStart = batchEnd
        }
    }

    /// Splits runs into word/space fragments and measures each one at `pointSize`.
    private func measure(_ runs: [Run], pointSize: Double) -> [Group] {
        let fonts: [NSFont]
        let fontAttrs: [CFDictionary]
        if let cached = fontsBySize[pointSize], let cachedAttrs = fontAttrsBySize[pointSize] {
            fonts = cached
            fontAttrs = cachedAttrs
        } else {
            fonts = documents.fonts(size: pointSize, family: options.pdfFont)
            fontsBySize[pointSize] = fonts
            fontAttrs = fonts.map { [kCTFontAttributeName as String: $0] as CFDictionary }
            fontAttrsBySize[pointSize] = fontAttrs
        }
        let sizeWidths: SizeWidths
        if let existing = widthsBySize[pointSize] {
            sizeWidths = existing
        } else {
            sizeWidths = SizeWidths()
            widthsBySize[pointSize] = sizeWidths
        }

        let forSVG = svg != nil
        var groups = [Group]()
        groups.reserveCapacity(runs.count * 2)
        for run in runs {
            let font = run.fontIndex
            let style = StyleKey(font: font, color: run.color.rawValue, background: run.background?.rawValue, below: run.backgroundsBelow, underline: run.underline, doubleUnderline: run.doubleUnderline, thickUnderline: run.thickUnderline, dottedUnderline: run.dottedUnderline, subscripted: run.subscripted, superscripted: run.superscripted, list: run.list, size: pointSize)
            let styleIndex: Int
            if let existing = styleIndices[style] {
                styleIndex = existing
            } else {
                let attrs = Self.cfAttributes(for: run, documents: documents, pointSize: pointSize, fonts: fonts, textCGColors: textCGColors, forSVG: forSVG)
                let highlight = documents.background(for: run)
                styleIndex = resolvedStyles.count
                resolvedStyles.append(ResolvedStyle(
                    attributes: attrs,
                    highlight: highlight,
                    highlightCG: highlight?.cgColor,
                    colorIndex: documents.colorIndex(of: run)
                ))
                styleIndices[style] = styleIndex
            }
            let target = run.target
            let measureAttr = fontAttrs[font]
            Self.forEachFragment(run.text) { piece, space in
                let fragmentText = piece == " " ? " " : String(piece)
                let width: CGFloat
                if let known = sizeWidths.byFont[font][fragmentText] {
                    width = known
                } else {
                    let cfStr = CFAttributedStringCreate(kCFAllocatorDefault, fragmentText as CFString, measureAttr)!
                    let line = CTLineCreateWithAttributedString(cfStr)
                    width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
                    sizeWidths.byFont[font][fragmentText] = width
                }
                if groups.last?.space != space { groups.append(Group(parts: [], space: space, width: 0)) }
                groups[groups.count - 1].parts.append(Part(text: fragmentText, styleIndex: styleIndex, target: target, width: width))
                groups[groups.count - 1].width += width
            }
        }
        return groups
    }

    /// Breaks measured groups into lines. `scale` multiplies every measured width, so a layout measured
    /// once can be line-broken at other sizes (width is proportional to point size) without re-measuring.
    private func breakLines(_ groups: [Group], reference: String, scale: CGFloat = 1) throws -> [[Part]] {
        try Self.breakLines(groups, available: available, reference: reference, scale: scale)
    }

    private static func breakLines(_ groups: [Group], available: CGFloat, reference: String, scale: CGFloat = 1) throws -> [[Part]] {
        var lines = [[Part]](), current = [Part](), width: CGFloat = 0, pending: Group?
        for group in groups {
            if group.space {
                // A line break ends the line; each further one leaves a blank line (verses on a card's back, the key's lines).
                var breaks = 0
                for part in group.parts {
                    if part.text == " " { continue }
                    for ch in part.text where ch.isNewline { breaks += 1 }
                }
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
    static func fileNames(_ name: String, count: Int, flashcards: Bool, ext: String = "png") -> [String] {
        let numbered = flashcards ? (count + 1) / 2 : count
        let digits = max(2, String(numbered).count)
        func padded(_ number: Int) -> String {
            let text = String(number)
            return String(repeating: "0", count: max(0, digits - text.count)) + text
        }
        return (0..<count).map { index in
            flashcards ? "\(name) \(padded(index / 2 + 1)) \(index % 2 == 0 ? "front" : "back").\(ext)" : "\(name) \(padded(index + 1)).\(ext)"
        }
    }

    /// Writes the images (PNG, or SVG with `ext` "svg") into a folder at `folder` (made if needed; same-named images are replaced).
    static func write(_ images: [Data], named name: String, flashcards: Bool, ext: String = "png", to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (image, file) in zip(images, fileNames(name, count: images.count, flashcards: flashcards, ext: ext)) {
            try image.write(to: folder.appendingPathComponent(file), options: .atomic)
        }
    }
}

/// SVG pages recorded alongside a PDF's, drawn the same way: one SVG per page (or card side), with
/// nothing behind the text, so it's transparent. The letters are traced as shapes, so the pages look
/// the same in GIMP, Photoshop, Canva and browsers without needing the fonts.
final class SVGPages {
    private let size: CGSize
    private(set) var pages = [String]()
    private var body = ""
    private var open = false
    /// Each letter's shape, traced once per font and size: words repeat throughout a document.
    private struct GlyphKey: Hashable { let font: String, size: CGFloat, glyph: CGGlyph }
    private var glyphPaths = [GlyphKey: CGPath]()

    init(size: CGSize) { self.size = size }

    func newPage() {
        finishPage()
        body = ""
        open = true
    }

    /// Ends the page being drawn, if there is one.
    func finishPage() {
        guard open else { return }
        open = false
        let width = Self.number(size.width), height = Self.number(size.height)
        pages.append("""
        <?xml version="1.0" encoding="UTF-8"?>
        <svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" version="1.1" width="\(width)pt" height="\(height)pt" viewBox="0 0 \(width) \(height)">
        \(body)</svg>

        """)
    }

    /// An embedded image (a page background, as a data URL) filling `rect`, in PDF coordinates (from the
    /// bottom left). The page crops whatever reaches past its edges.
    func image(_ url: String, in rect: CGRect) {
        body += "<image x=\"\(Self.number(rect.minX))\" y=\"\(Self.number(size.height - rect.maxY))\" width=\"\(Self.number(rect.width))\" height=\"\(Self.number(rect.height))\" preserveAspectRatio=\"none\" xlink:href=\"\(url)\"/>\n"
    }

    /// A filled rectangle (a highlight), in PDF coordinates (from the bottom left).
    func fill(_ rect: CGRect, color: NSColor) {
        guard let paint = Self.paint(color) else { return }
        body += "<rect x=\"\(Self.number(rect.minX))\" y=\"\(Self.number(size.height - rect.maxY))\" width=\"\(Self.number(rect.width))\" height=\"\(Self.number(rect.height))\" fill=\"\(paint.color)\"\(Self.opacity("fill-opacity", paint.alpha))/>\n"
    }

    /// Text as CTLineDraw draws it with its baseline starting at `origin`: each run's letters filled in
    /// its color, and its underline.
    func text(_ text: NSAttributedString, at origin: CGPoint) {
        for run in Self.runs(text) {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let color = (attributes[NSAttributedString.Key.foregroundColor] as? NSColor) ?? .black
            guard let paint = Self.paint(color) else { continue }
            let shapes = path(run, at: origin)
            if !shapes.isEmpty {
                body += "<path d=\"\(shapes)\" fill=\"\(paint.color)\"\(Self.opacity("fill-opacity", paint.alpha))/>\n"
            }
            if let style = attributes[NSAttributedString.Key.underlineStyle] as? Int, style != 0 {
                underline(run, style: style, at: origin, paint: paint)
            }
        }
    }

    /// A text outline: the letters filled and traced with a border `width` wide (at `pointSize`; letters
    /// of other sizes get a border in proportion, as Core Text draws it) in `color`. `rings` are its soft
    /// edge, widest first, each fainter; all of it is grouped at `opacity`, so overlaps stay even.
    func outline(_ text: NSAttributedString, at origin: CGPoint, width: CGFloat, pointSize: CGFloat, color: CGColor, opacity: CGFloat, rings: [(width: CGFloat, alpha: CGFloat)]) {
        guard let paint = Self.paint(NSColor(cgColor: color) ?? .white) else { return }
        let runs = Self.runs(text).map { run in
            let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
            return (shapes: path(run, at: origin), scale: CTFontGetSize(font) / pointSize)
        }.filter { !$0.shapes.isEmpty }
        guard !runs.isEmpty else { return }
        body += "<g\(Self.opacity("opacity", opacity)) fill=\"\(paint.color)\" stroke=\"\(paint.color)\" stroke-linejoin=\"round\" stroke-linecap=\"round\">\n"
        for ring in rings + [(width, 1)] {
            let alpha = Self.opacity("fill-opacity", ring.alpha) + Self.opacity("stroke-opacity", ring.alpha)
            for run in runs {
                body += "<path d=\"\(run.shapes)\" stroke-width=\"\(Self.number(ring.width * run.scale))\"\(alpha)/>\n"
            }
        }
        body += "</g>\n"
    }

    private static func runs(_ text: NSAttributedString) -> [CTRun] {
        CTLineGetGlyphRuns(CTLineCreateWithAttributedString(text as CFAttributedString)) as? [CTRun] ?? []
    }

    /// The run's letters as SVG path data, in SVG coordinates (from the top left).
    private func path(_ run: CTRun, at origin: CGPoint) -> String {
        let count = CTRunGetGlyphCount(run)
        guard count > 0 else { return "" }
        let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
        let name = CTFontCopyPostScriptName(font) as String, fontSize = CTFontGetSize(font)
        var glyphs = [CGGlyph](repeating: 0, count: count), positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
        CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
        var data = ""
        for (glyph, position) in zip(glyphs, positions) {
            let key = GlyphKey(font: name, size: fontSize, glyph: glyph)
            let shape: CGPath
            if let known = glyphPaths[key] {
                shape = known
            } else {
                shape = CTFontCreatePathForGlyph(font, glyph, nil) ?? CGMutablePath()
                glyphPaths[key] = shape
            }
            guard !shape.isEmpty else { continue }
            // Placed at its position on the baseline, and turned upright for SVG's downward y.
            let x = origin.x + position.x, y = size.height - (origin.y + position.y)
            shape.applyWithBlock { pointer in
                let element = pointer.pointee
                func point(_ index: Int) -> String {
                    let p = element.points[index]
                    return Self.number(x + p.x) + " " + Self.number(y - p.y)
                }
                switch element.type {
                case .moveToPoint: data += "M" + point(0)
                case .addLineToPoint: data += "L" + point(0)
                case .addQuadCurveToPoint: data += "Q" + point(0) + " " + point(1)
                case .addCurveToPoint: data += "C" + point(0) + " " + point(1) + " " + point(2)
                case .closeSubpath: data += "Z"
                @unknown default: break
                }
            }
        }
        return data
    }

    /// A run's underline, as Core Text draws it: on the baseline's underline position, in the text's color.
    private func underline(_ run: CTRun, style: Int, at origin: CGPoint, paint: (color: String, alpha: CGFloat)) {
        let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
        var start = CGPoint.zero
        CTRunGetPositions(run, CFRange(location: 0, length: 1), &start)
        let width = CGFloat(CTRunGetTypographicBounds(run, CFRange(location: 0, length: 0), nil, nil, nil))
        let thickness = max(0.5, CTFontGetUnderlineThickness(font))
        let position = origin.y + CTFontGetUnderlinePosition(font)
        let style = NSUnderlineStyle(rawValue: style)
        let lines: [CGRect]
        if style.contains(.double) {
            lines = [CGRect(x: 0, y: position - thickness / 2, width: width, height: thickness),
                     CGRect(x: 0, y: position - thickness * 2.5, width: width, height: thickness)]
        } else if style.contains(.patternDot) {
            // A word list's dotted underline: square dots a dot and a half apart.
            let dot = thickness * 1.2, step = dot * 2.5
            lines = stride(from: CGFloat(0), to: width - dot / 2, by: step).map {
                CGRect(x: $0, y: position - dot / 2, width: min(dot, width - $0), height: dot)
            }
        } else {
            let height = style.contains(.thick) ? thickness * 2 : thickness
            lines = [CGRect(x: 0, y: position - height / 2, width: width, height: height)]
        }
        for line in lines {
            body += "<rect x=\"\(Self.number(origin.x + start.x + line.minX))\" y=\"\(Self.number(size.height - line.maxY))\" width=\"\(Self.number(line.width))\" height=\"\(Self.number(line.height))\" fill=\"\(paint.color)\"\(Self.opacity("fill-opacity", paint.alpha))/>\n"
        }
    }

    /// A color as SVG takes it (sRGB "#rrggbb") and its opacity; nil when it's fully transparent.
    private static func paint(_ color: NSColor) -> (color: String, alpha: CGFloat)? {
        guard let srgb = color.usingColorSpace(.sRGB), srgb.alphaComponent > 0 else { return nil }
        func byte(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return (String(format: "#%02x%02x%02x", byte(srgb.redComponent), byte(srgb.greenComponent), byte(srgb.blueComponent)), srgb.alphaComponent)
    }

    /// An opacity attribute, left out when solid.
    private static func opacity(_ name: String, _ value: CGFloat) -> String {
        value >= 1 ? "" : " \(name)=\"\(number(max(0, value), places: 3))\""
    }

    /// A coordinate rounded to hundredths of a point, without trailing zeros.
    static func number(_ value: CGFloat, places: Int = 2) -> String {
        let scale = places == 3 ? 1000.0 : 100.0
        let rounded = (Double(value) * scale).rounded() / scale
        if rounded == rounded.rounded() { return String(Int(rounded)) }
        var text = String(format: places == 3 ? "%.3f" : "%.2f", rounded)
        while text.hasSuffix("0") { text.removeLast() }
        return text
    }
}
