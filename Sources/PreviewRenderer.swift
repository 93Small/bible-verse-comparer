import AppKit

enum PreviewRenderer {
    /// One preview per content and format: the verses and the concordance each have their own HTML, PDF, ….
    struct Slot: Hashable { let content: ExportContent; let format: ExportKind }

    /// A rendered preview, plus the exact bytes to save when rendering already produced them.
    /// NSAttributedString is immutable here and only handed from the render task to the main actor.
    struct RenderOutput: @unchecked Sendable {
        /// An HTML page comes with its styled text, which the preview shows.
        enum Display { case html(String, styled: NSAttributedString), rich(NSAttributedString), pdf(Data, anchors: [Int: PDFAnchor] = [:]) }
        let display: Display
        let exportData: Data?
        var overflowing = [String]()
        /// A word index's letter sections, for the index bar's A–Z.
        var sections = [String]()
    }
    /// How many verses a long list's quick first draw shows.
    static let firstDrawVerses = 40

    static func render(_ comparison: Comparison, _ options: Options, _ slot: Slot, _ store: BackgroundStore, _ cache: MarkingCache, verseLimit: Int? = nil) -> Result<RenderOutput, Error> {
        PerformanceTrace.measure("Preview Render") { Result {
            // PNG and SVG pages are the PDF's, transparent: no background image behind the text.
            var documents = Documents(comparison: comparison, options: slot.format.isPageImages ? options.transparent : options)
            documents.backgroundStore = store
            documents.useMarkingCache(cache)
            documents.verseLimit = verseLimit
            if slot.content == .verses { documents.prepareMarking() }
            switch (slot.content, slot.format) {
            // Anki cards are previewed by the card preview, not rendered here.
            case (.verses, .pdf), (.verses, .png), (.verses, .svg), (.flashcards, _):
                let pdf = try documents.pdf()
                return RenderOutput(display: .pdf(pdf.data, anchors: pdf.anchors), exportData: pdf.data, overflowing: pdf.overflowing)
            case (.verses, .rtf):
                return RenderOutput(display: .rich(documents.preview()), exportData: nil)
            case (.concordance, .pdf), (.concordance, .png), (.concordance, .svg):
                let data = try documents.concordancePDF()
                return RenderOutput(display: .pdf(data), exportData: data, sections: documents.concordance().sections.map(\.title))
            case (.concordance, .rtf):
                return RenderOutput(display: .rich(documents.concordanceAttributed(links: true)), exportData: nil, sections: documents.concordance().sections.map(\.title))
            case (.concordance, .csv):
                let data = documents.concordanceCSV()
                return RenderOutput(display: .rich(Documents.plainTextPreview(data)), exportData: data)
            case (.concordance, _):
                let data = documents.concordanceHTML()
                let styled = documents.concordanceAttributed(size: options.htmlSize, links: true)
                return RenderOutput(display: .html(String(decoding: data, as: UTF8.self), styled: styled), exportData: data, sections: documents.concordance().sections.map(\.title))
            case (.verses, _):
                let data = documents.html()
                let styled = documents.preview(size: options.htmlSize)
                return RenderOutput(display: .html(String(decoding: data, as: UTF8.self), styled: styled), exportData: data)
            }
        } }
    }
}
