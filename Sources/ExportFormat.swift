import Foundation

enum ExportKind: String, CaseIterable, Identifiable {
    case html = "HTML", pdf = "PDF", rtf = "RTF", anki = "Anki deck", csv = "CSV"
    /// PNG images of the PDF's pages (one per page or card side) with a transparent background, for
    /// image editors and design tools such as GIMP, Photoshop and Canva.
    case png = "PNG"
    /// SVG drawings of the PDF's pages, the same way: transparent, and the letters drawn as shapes, so
    /// they scale to any size and need no fonts.
    case svg = "SVG"
    var id: String { rawValue }
    var ext: String { self == .anki ? "apkg" : rawValue.lowercased() }
    /// Laid out in pages, with the PDF settings (font, page size, text sizes, card layout).
    var isPaged: Bool { self == .pdf || isPageImages }
    /// Saved as a folder of transparent pages, one file per page or card side (PNG and SVG).
    var isPageImages: Bool { self == .png || self == .svg }
    /// The symbol beside the format's name in the toolbar's menu.
    var systemImage: String {
        switch self {
        case .html: "globe"
        case .pdf: "doc.richtext"
        case .rtf: "doc.text"
        case .anki: "rectangle.stack"
        case .csv: "tablecells"
        case .png: "photo"
        case .svg: "scribble.variable"
        }
    }
    /// What the format is for, in a few words (the toolbar's tooltip).
    var summary: String {
        switch self {
        case .html: "a web page"
        case .pdf: "pages to print or share"
        case .rtf: "styled text for Pages or Word"
        case .anki: "a deck for the Anki flash-card app"
        case .csv: "a spreadsheet"
        case .png: "transparent images of the pages"
        case .svg: "transparent vector drawings of the pages"
        }
    }
}

/// What to export: the compared verses themselves, flash cards made from them, or a concordance of
/// their words.
enum ExportContent: String, CaseIterable, Identifiable {
    /// "Concordance" explained for those who don't know the word.
    case verses = "Verses", flashcards = "Flash cards", concordance = "Word index (concordance)"
    var id: String { rawValue }
    /// The name in the toolbar, where room is short ("Word index"); menus and help use the full name.
    var shortName: String { self == .concordance ? "Word index" : rawValue }
    /// The symbol for this kind of output, wherever it's chosen (toolbar, Output menu, Help).
    var systemImage: String {
        switch self {
        case .verses: "book.pages"
        case .flashcards: "rectangle.on.rectangle.angled"
        case .concordance: "character.book.closed"
        }
    }
    /// The formats each kind of content can be saved as.
    var formats: [ExportKind] {
        switch self {
        case .verses: [.html, .pdf, .rtf, .png, .svg]
        case .flashcards: [.pdf, .anki, .png, .svg]
        case .concordance: [.html, .pdf, .rtf, .csv, .png, .svg]
        }
    }
    /// Whether the content is built from the verses themselves (with their marking, word lists and
    /// cross-references), as opposed to a concordance.
    var showsVerses: Bool { self != .concordance }
}
