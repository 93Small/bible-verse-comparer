import SwiftUI
import AppKit
import PDFKit

/// A request for the preview to move, from the menus, the find bar or Go to Verse: to a verse, back to
/// where it was before the last jump, or to the next or previous match. Each has its own id, so asking
/// twice moves twice; a preview created later ignores the request that was current when it appeared.
struct PreviewRequest: Equatable {
    /// `section` is a word index's letter section, by number.
    enum Action: Equatable { case verse(Int), section(Int), back, find(String, backwards: Bool) }
    let action: Action
    let id = UUID()
}

/// Where a verse (or its flash card) starts in a PDF: its page and the top of its first line.
struct PDFAnchor: Sendable, Equatable { let page: Int; let point: CGPoint }

extension NSAttributedString.Key {
    /// Marks a verse's heading in the styled-text previews with the verse's index.
    static let verseAnchor = NSAttributedString.Key("VerseComparerVerseAnchor")
    /// Marks a word index's letter heading in the styled-text previews with the section's number.
    static let sectionAnchor = NSAttributedString.Key("VerseComparerSectionAnchor")
}

/// The "n of m" (or "Not found") the find bar shows after a search.
func findStatus(_ index: Int, of count: Int) -> String { count == 0 ? "Not found" : "\(index + 1) of \(count)" }

struct PDFPreview: NSViewRepresentable {
    let data: Data?
    /// What the pages show (the verses, the word index, flash cards…): when new pages show the same,
    /// they open where the old ones were scrolled.
    var content = ""
    var zoom = 1.0
    /// Flash cards: each card's front and back side by side, a card to a row, so a deck can be looked
    /// through quickly rather than a page-sized card at a time.
    var cardGrid = false
    var anchors = [Int: PDFAnchor]()
    var request: PreviewRequest? = nil
    var report: (String) -> Void = { _ in }
    /// Called with a word clicked in the pages and the verse it's in (when known).
    var study: ((String, Int?) -> Void)? = nil

    @MainActor class Coordinator: NSObject {
        var data: Data?
        var content = ""
        var handled: UUID?
        var matches = [PDFSelection](), matchIndex = -1, matchQuery = ""
        var anchors = [Int: PDFAnchor]()
        var study: ((String, Int?) -> Void)?

        /// Shows new pages. When they show the same content as the old ones (a setting changed), they
        /// open at the page and point the old ones were scrolled to, rather than at the top.
        func show(_ data: Data?, content: String, in view: PDFView) {
            self.data = data
            matches = []
            matchQuery = ""
            let sameContent = self.content == content
            self.content = content
            let place = view.currentDestination.flatMap { destination in
                destination.page.flatMap { view.document?.index(for: $0) }.map { ($0, destination.point) }
            }
            view.document = data.flatMap(PDFDocument.init(data:))
            // PDFView itself keeps the page number but goes to its top; other content starts at the first page.
            guard let document = view.document, document.pageCount > 0 else { return }
            if sameContent, let (number, point) = place, let page = document.page(at: min(number, document.pageCount - 1)) {
                view.go(to: PDFDestination(page: page, at: point))
            } else {
                view.goToFirstPage(nil)
            }
        }

        /// A click (not a drag) on a word, outside links, studies it.
        @objc func clicked(_ gesture: NSClickGestureRecognizer) {
            guard let study, let view = gesture.view as? PDFView, let document = view.document else { return }
            let point = gesture.location(in: view)
            guard let page = view.page(for: point, nearest: false) else { return }
            let onPage = view.convert(point, to: page)
            guard page.annotation(at: onPage) == nil,
                  let word = page.selectionForWord(at: onPage)?.string?.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)),
                  !word.isEmpty else { return }
            // The verse is the last one starting before the click: on an earlier page, or higher on this one.
            let number = document.index(for: page)
            let verse = anchors.filter { $0.value.page < number || ($0.value.page == number && $0.value.point.y >= onPage.y) }
                .max { ($0.value.page, -$0.value.point.y) < ($1.value.page, -$1.value.point.y) }?.key
            study(word, verse)
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        context.coordinator.handled = request?.id
        let click = NSClickGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.clicked(_:)))
        click.delaysPrimaryMouseButtonEvents = false
        view.addGestureRecognizer(click)
        return view
    }
    func updateNSView(_ view: PDFView, context: Context) {
        let coordinator = context.coordinator
        coordinator.anchors = anchors
        coordinator.study = study
        let mode: PDFDisplayMode = cardGrid ? .twoUpContinuous : .singlePageContinuous
        if view.displayMode != mode {
            view.displayMode = mode
            view.displaysAsBook = false   // pages 1 and 2 (a card's front and back) share a row
        }
        if coordinator.data != data { coordinator.show(data, content: content, in: view) }
        // Actual size fits the page to the view; zooming scales from there.
        view.autoScales = zoom == 1
        if zoom != 1, view.document != nil { view.scaleFactor = view.scaleFactorForSizeToFit * zoom }
        guard let request, request.id != coordinator.handled, let document = view.document else { return }
        coordinator.handled = request.id
        switch request.action {
        case .verse(let index):
            // PDFView keeps its own history of jumps (and of clicked links), which Back returns through.
            guard let anchor = anchors[index], let page = document.page(at: anchor.page) else { return NSSound.beep() }
            view.go(to: PDFDestination(page: page, at: anchor.point))
        case .section:
            // The PDF index has no letter anchors; the bar's letters are for the HTML and RTF previews.
            NSSound.beep()
        case .back:
            if view.canGoBack { view.goBack(nil) } else { NSSound.beep() }
        case .find(let text, let backwards):
            if coordinator.matchQuery != text {
                coordinator.matchQuery = text
                coordinator.matches = document.findString(text, withOptions: [.caseInsensitive, .diacriticInsensitive])
                coordinator.matchIndex = backwards ? 0 : -1
            }
            let count = coordinator.matches.count
            guard count > 0 else { return report(findStatus(0, of: 0)) }
            coordinator.matchIndex = (coordinator.matchIndex + (backwards ? count - 1 : 1)) % count
            let match = coordinator.matches[coordinator.matchIndex]
            view.setCurrentSelection(match, animate: true)
            view.go(to: match)
            report(findStatus(coordinator.matchIndex, of: count))
        }
    }
}

struct RichPreview: NSViewRepresentable {
    let text: NSAttributedString
    var zoom = 1.0
    var request: PreviewRequest? = nil
    var report: (String) -> Void = { _ in }
    /// Called with a word clicked in the text and the verse it's in (when it's in one).
    var study: ((String, Int?) -> Void)? = nil
    /// Called with the verse of a clicked reference in a word index (which has no verses of its own to go to).
    var openVerse: ((Int) -> Void)? = nil

    /// The preview's text view: a plain click on a word (not a link, count number or reference) studies it.
    final class StudyTextView: NSTextView {
        var study: ((String, Int?) -> Void)?

        override func mouseDown(with event: NSEvent) {
            super.mouseDown(with: event)
            // A drag selects text and a double-click selects a word, as usual; only a plain click studies.
            guard let study, event.clickCount == 1, selectedRange().length == 0,
                  let storage = textStorage, let layout = layoutManager, let container = textContainer else { return }
            var point = convert(event.locationInWindow, from: nil)
            point.x -= textContainerOrigin.x
            point.y -= textContainerOrigin.y
            let glyph = layout.glyphIndex(for: point, in: container)
            guard layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container).contains(point) else { return }
            let index = layout.characterIndexForGlyph(at: glyph)
            guard index < storage.length, storage.attribute(.link, at: index, effectiveRange: nil) == nil,
                  (storage.attribute(.baselineOffset, at: index, effectiveRange: nil) as? NSNumber)?.doubleValue ?? 0 == 0 else { return }
            let string = storage.string as NSString
            let part = CharacterSet.letters.union(.nonBaseCharacters).union(.decimalDigits).union(CharacterSet(charactersIn: "'’"))
            func isPart(_ i: Int) -> Bool { UnicodeScalar(string.character(at: i)).map(part.contains) ?? false }
            guard isPart(index) else { return }
            var start = index, end = index + 1
            while start > 0 && isPart(start - 1) { start -= 1 }
            while end < string.length && isPart(end) { end += 1 }
            // The verse is the last heading before the word.
            var verse: Int?
            storage.enumerateAttribute(.verseAnchor, in: NSRange(location: 0, length: start), options: .reverse) { value, _, stop in
                if let value = value as? Int { verse = value; stop.pointee = true }
            }
            study(string.substring(with: NSRange(location: start, length: end - start)), verse)
        }
    }

    /// The last text shown, so unrelated re-renders that pass the very same object skip the
    /// attribute-by-attribute comparison of the whole document; and the jumps and matches in it.
    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        weak var shown: NSAttributedString?
        var handled: UUID?
        /// Where the text was scrolled before each jump, for Back.
        var history = [NSPoint]()
        var matches = [NSRange](), matchIndex = -1, matchQuery = ""
        var openVerse: ((Int) -> Void)?

        /// A clicked "verse:N" link jumps to that verse (in a word index, opens it among the verses).
        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            guard let url = link as? URL, url.scheme == "verse", let index = Int(url.absoluteString.dropFirst("verse:".count)) else { return false }
            if let openVerse { openVerse(index) } else { jump(to: index, in: textView) }
            return true
        }

        func jump(to index: Int, in textView: NSTextView, anchor: NSAttributedString.Key = .verseAnchor) {
            guard let storage = textView.textStorage, let layout = textView.layoutManager, let container = textView.textContainer,
                  let clip = textView.enclosingScrollView?.contentView else { return }
            var target: NSRange?
            storage.enumerateAttribute(anchor, in: NSRange(location: 0, length: storage.length)) { value, range, stop in
                if value as? Int == index { target = range; stop.pointee = true }
            }
            guard let target else { return NSSound.beep() }
            history.append(clip.bounds.origin)
            let glyphs = layout.glyphRange(forCharacterRange: target, actualCharacterRange: nil)
            let rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
            clip.scroll(to: NSPoint(x: 0, y: max(0, rect.minY + textView.textContainerOrigin.y - 8)))
            textView.enclosingScrollView?.reflectScrolledClipView(clip)
            textView.showFindIndicator(for: target)
        }

        /// Shows new text where the reader was in the old: as far through the same verse (or index letter)
        /// at the top of the view, though a changed text size changes its height. Text without it starts at the top.
        func replace(with text: NSAttributedString, in textView: NSTextView) {
            let place = self.place(in: textView)
            textView.textStorage?.setAttributedString(text)
            history = []
            matchQuery = ""
            guard let place, let storage = textView.textStorage, let clip = textView.enclosingScrollView?.contentView else { return }
            var target: NSRange?
            storage.enumerateAttribute(place.key, in: NSRange(location: 0, length: storage.length)) { value, range, stop in
                if value as? Int == place.value { target = range; stop.pointee = true }
            }
            var y = 0.0
            if let target {
                // Lay out the new text down past the verse, so the view is tall enough to scroll there.
                let span = Self.span(of: target, key: place.key, in: textView, layingOut: true)
                y = max(0, span.top + span.height * place.fraction + textView.textContainerOrigin.y)
            }
            clip.scroll(to: NSPoint(x: 0, y: y))
            textView.enclosingScrollView?.reflectScrolledClipView(clip)
        }

        /// The last verse (or index letter) starting at or above the top of the view, and how far through it
        /// the top is (0 at its heading, 1 at the next); nil at the very top.
        private func place(in textView: NSTextView) -> (key: NSAttributedString.Key, value: Int, fraction: Double)? {
            guard let storage = textView.textStorage, storage.length > 0, let layout = textView.layoutManager,
                  let container = textView.textContainer, let clip = textView.enclosingScrollView?.contentView,
                  clip.bounds.minY >= 1 else { return nil }
            let top = clip.bounds.minY - textView.textContainerOrigin.y
            let character = min(layout.characterIndexForGlyph(at: layout.glyphIndex(for: NSPoint(x: 0, y: top), in: container)), storage.length - 1)
            for key in [NSAttributedString.Key.verseAnchor, .sectionAnchor] {
                var found: (value: Int, range: NSRange)?
                storage.enumerateAttribute(key, in: NSRange(location: 0, length: character + 1), options: .reverse) { value, range, stop in
                    if let value = value as? Int { found = (value, range); stop.pointee = true }
                }
                if let found {
                    let span = Self.span(of: found.range, key: key, in: textView, layingOut: false)
                    return (key, found.value, span.height > 0 ? min(max((top - span.top) / span.height, 0), 1) : 0)
                }
            }
            return nil
        }

        /// Where the verse (or letter) whose heading is `range` starts in the text, and its height down to the next.
        private static func span(of range: NSRange, key: NSAttributedString.Key, in textView: NSTextView, layingOut: Bool) -> (top: Double, height: Double) {
            guard let storage = textView.textStorage, let layout = textView.layoutManager, let container = textView.textContainer else { return (0, 0) }
            var next = storage.length
            storage.enumerateAttribute(key, in: NSRange(location: NSMaxRange(range), length: storage.length - NSMaxRange(range))) { value, found, stop in
                if value != nil { next = found.location; stop.pointee = true }
            }
            if layingOut {
                layout.ensureLayout(forCharacterRange: NSRange(location: 0, length: min(next + 1, storage.length)))
                textView.sizeToFit()
            }
            func top(_ location: Int) -> Double {
                guard location < storage.length else { return layout.usedRect(for: container).maxY }
                let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: location, length: 1), actualCharacterRange: nil)
                return layout.boundingRect(forGlyphRange: glyphs, in: container).minY
            }
            let start = top(range.location)
            return (start, top(next) - start)
        }

        func back(in textView: NSTextView) {
            guard let point = history.popLast(), let scroll = textView.enclosingScrollView else { return NSSound.beep() }
            scroll.contentView.scroll(to: point)
            scroll.reflectScrolledClipView(scroll.contentView)
        }

        func find(_ query: String, backwards: Bool, in textView: NSTextView) -> String {
            if matchQuery != query {
                matchQuery = query
                matches = AppModel.findRanges(query, in: textView.string)
                matchIndex = backwards ? 0 : -1
            }
            guard !matches.isEmpty else { return findStatus(0, of: 0) }
            matchIndex = (matchIndex + (backwards ? matches.count - 1 : 1)) % matches.count
            let range = matches[matchIndex]
            textView.setSelectedRange(range)
            textView.scrollRangeToVisible(range)
            textView.showFindIndicator(for: range)
            return findStatus(matchIndex, of: matches.count)
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.allowsMagnification = true
        // The previewed text uses fixed print colors (black, blue, green, red) meant for white paper,
        // so keep this view light in Dark Mode, like the HTML and PDF previews.
        scroll.appearance = NSAppearance(named: .aqua)
        scroll.drawsBackground = true
        scroll.backgroundColor = .white
        let view = StudyTextView()
        view.drawsBackground = true
        view.backgroundColor = .white
        view.isEditable = false
        view.isRichText = true
        view.textContainerInset = NSSize(width: 16, height: 18)
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.delegate = context.coordinator
        // Linked references keep their own colors; only the pointer shows they can be clicked.
        view.linkTextAttributes = [.cursor: NSCursor.pointingHand]
        scroll.documentView = view
        context.coordinator.handled = request?.id
        return scroll
    }
    func updateNSView(_ view: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        (view.documentView as? StudyTextView)?.study = study
        coordinator.openVerse = openVerse
        if view.magnification != zoom { view.magnification = zoom }
        // Skip the costly re-layout when unrelated model changes re-render this view: first by identity
        // (cheap), then by content (the Anki card preview builds equal but new strings each time).
        if coordinator.shown !== text, let storage = (view.documentView as? NSTextView)?.textStorage {
            coordinator.shown = text
            if !storage.isEqual(to: text), let textView = view.documentView as? NSTextView {
                coordinator.replace(with: text, in: textView)
            }
        }
        guard let request, request.id != coordinator.handled, let textView = view.documentView as? NSTextView else { return }
        coordinator.handled = request.id
        switch request.action {
        case .verse(let index): coordinator.jump(to: index, in: textView)
        case .section(let number): coordinator.jump(to: number, in: textView, anchor: .sectionAnchor)
        case .back: coordinator.back(in: textView)
        case .find(let text, let backwards): report(coordinator.find(text, backwards: backwards, in: textView))
        }
    }
}
