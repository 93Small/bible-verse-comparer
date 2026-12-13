import AppKit
import Observation
import os
import PDFKit
import UniformTypeIdentifiers

/// Moving around the preview: going to verses, Back, the word index's sections, and Find.
extension AppModel {
    /// From the word index: shows the verses and goes to `index` once they're in the preview (Back returns
    /// within the verses; the Output menu or toolbar goes back to the index).
    func openVerseFromIndex(_ index: Int) {
        guard comparison?.shown.contains(index) == true else { return NSSound.beep() }
        pendingVerseJump = index
        if format == .csv { format = .html }
        content = .verses
        // Already rendered (and cached): the preview is there at once.
        refresh(immediately: true)
    }

    /// Scrolls the word index to a letter's section.
    func goToIndexSection(_ number: Int) {
        guard content == .concordance else { return }
        previewRequest = PreviewRequest(action: .section(number))
    }

    /// Whether the shown word index can be moved around by clicking (its HTML and RTF previews can; a PDF and CSV can't).
    var indexIsClickable: Bool { content == .concordance && (format == .html || format == .rtf) }

    /// Whether the preview shows verses that can be jumped to (not a word index).
    var canGoToVerse: Bool { comparison != nil && showsComparison && content.showsVerses }
    /// Whether the preview's text can be searched (flash cards for Anki are previewed one at a time).
    var canFind: Bool { comparison != nil && showsComparison && format != .anki }
    /// The verses in the preview, for Go to Verse, named as the preview names them ("Psalm 8:1").
    var shownVerses: [(index: Int, reference: String)] {
        guard let comparison else { return [] }
        return comparison.shown.map { index in
            let verse = comparison.verses[index].verse
            return (index, options.reference(for: verse))
        }
    }

    /// The shown verses a Go to Verse filter picks: a book or reference in any form the verse list accepts
    /// ("Jn", "Psalm 8", "Ps 8:3") picks those verses; anything else is matched against the names.
    func shownVerses(matching query: String) -> [(index: Int, reference: String)] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty, let comparison else { return shownVerses }
        if let bible {
            // A book on its own ("Jn", "Psalms") picks all of its shown verses.
            if !query.contains(where: \.isNumber), case .found(let key) = bible.resolveBook(query) {
                return shownVerses.filter { bookKey(comparison.verses[$0.index].verse.book) == key }
            }
            let selection = bible.select(query)
            if selection.errors.isEmpty, !selection.verses.isEmpty {
                let picked = Set(selection.verses.map(\.reference))
                return shownVerses.filter { picked.contains(comparison.verses[$0.index].verse.reference) }
            }
        }
        return shownVerses.filter { $0.reference.localizedCaseInsensitiveContains(query) || comparison.verses[$0.index].verse.reference.localizedCaseInsensitiveContains(query) }
    }

    /// Scrolls the preview to a verse; for Anki cards, shows the verse's first card.
    func goToVerse(_ index: Int) {
        guard canGoToVerse else { return }
        if format == .anki {
            if let card = cardDocuments()?.flashcards.firstIndex(where: { $0.verseIndex == index || $0.verseIndices.contains(index) }) { cardIndex = card }
            return
        }
        previewRequest = PreviewRequest(action: .verse(index))
    }

    /// Returns the preview to where it was before the last jump (Go to Verse or a clicked reference).
    func goBack() {
        guard canGoToVerse, format != .anki else { return }
        previewRequest = PreviewRequest(action: .back)
    }

    /// Shows the find bar and puts the keyboard focus in it.
    func showFind() {
        guard canFind else { return }
        findShown = true
        findFocusRequests += 1
    }

    /// Moves to the next (or previous) match of the find bar's text.
    func findNext(backwards: Bool = false) {
        guard canFind else { return }
        let text = findText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return showFind() }
        findShown = true
        previewRequest = PreviewRequest(action: .find(text, backwards: backwards))
    }

    /// Where `query` occurs in `text`, ignoring case and accents.
    nonisolated static func findRanges(_ query: String, in text: String) -> [NSRange] {
        let string = text as NSString
        var ranges = [NSRange](), searched = NSRange(location: 0, length: string.length)
        while searched.length > 0 {
            let found = string.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: searched)
            guard found.location != NSNotFound, found.length > 0 else { break }
            ranges.append(found)
            searched = NSRange(location: found.upperBound, length: string.length - found.upperBound)
        }
        return ranges
    }
}
