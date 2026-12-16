import AppKit
import PDFKit
import Testing
import WebKit
@testable import Bible_Verse_Comparer

/// When a setting changes, the preview's new page opens where the reader was, not at the top.
@MainActor @Suite("Preview keeps its place")
struct PreviewPlaceTests {
    private func comparison() -> Comparison { Comparison(bundledBible.select("Psalm 119").verses) }

    /// Waits (up to 10 s) for `done`, checking every 50 ms.
    private func wait(_ done: () -> Bool) async {
        for _ in 0..<200 where !done() { try? await Task.sleep(for: .milliseconds(50)) }
    }

    /// Only runs in builds that can show web pages (this app's sandbox has no network permission).
    @Test(.enabled(if: HTMLPreviewMode.webPagesAvailable)) func htmlPageReturnsToTheSameVerse() async throws {
        var options = Options()
        let first = String(decoding: Documents(comparison: comparison(), options: options).html(), as: UTF8.self)
        options.htmlSize += 6
        let larger = String(decoding: Documents(comparison: comparison(), options: options).html(), as: UTF8.self)

        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 700, height: 500), configuration: configuration)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        let coordinator = HTMLPreview.Coordinator()
        coordinator.view = view
        view.navigationDelegate = coordinator
        func run(_ script: String) async throws -> Double {
            try await (view.evaluateJavaScript(script, in: nil, contentWorld: .defaultClient) as? NSNumber)?.doubleValue ?? .nan
        }
        func loaded() async { await wait { !coordinator.loading && coordinator.pendingRestore == nil } }

        coordinator.load(first)
        await loaded()
        _ = try await run("document.getElementById('verse-100').scrollIntoView(); 0")
        let before = try await run("window.scrollY")
        #expect(before > 1_000)

        // Larger text: the verse is further down the new page, and the page opens at it.
        coordinator.load(larger)
        await loaded()
        let after = try await run("window.scrollY")
        let top = try await run("document.getElementById('verse-100').getBoundingClientRect().top")
        #expect(after > before)
        #expect(abs(top) < 2, "verse 100 is \(top) points from the top")

        // A page without that verse (a word index) starts at the top.
        let index = String(decoding: Documents(comparison: comparison(), options: options).concordanceHTML(), as: UTF8.self)
        coordinator.load(index)
        await loaded()
        #expect(try await run("window.scrollY") == 0)
    }

    /// The styled-text preview (the RTF preview, and HTML in builds without web pages).
    @Test func styledTextReturnsToTheSameVerse() throws {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 500))
        scroll.hasVerticalScroller = true
        let textView = NSTextView(frame: scroll.bounds)
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        scroll.documentView = textView
        let window = NSWindow(contentRect: scroll.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = scroll
        let coordinator = RichPreview.Coordinator()
        let documents = Documents(comparison: comparison(), options: Options())
        coordinator.replace(with: documents.preview(size: 14), in: textView)
        #expect(scroll.contentView.bounds.minY == 0)

        func headingTop(_ index: Int) throws -> Double {
            let storage = try #require(textView.textStorage), layout = try #require(textView.layoutManager)
            var found: NSRange?
            storage.enumerateAttribute(.verseAnchor, in: NSRange(location: 0, length: storage.length)) { value, range, stop in
                if value as? Int == index { found = range; stop.pointee = true }
            }
            let range = try #require(found)
            let rect = layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil), in: try #require(textView.textContainer))
            return rect.minY + textView.textContainerOrigin.y - scroll.contentView.bounds.minY
        }
        coordinator.jump(to: 100, in: textView)
        let before = scroll.contentView.bounds.minY
        let place = try headingTop(100)
        #expect(before > 1_000)

        // Larger text: verse 100 is further down, and still just below the top of the view (the top is
        // as far through verse 99 as before, which is taller now).
        coordinator.replace(with: documents.preview(size: 20), in: textView)
        #expect(scroll.contentView.bounds.minY > before)
        let now = try headingTop(100)
        #expect(now > 0 && now < place * 2, "verse 100 was \(place) points below the top, now \(now)")

        // Text without the verses (a word index) starts at the top.
        coordinator.replace(with: documents.concordanceAttributed(links: true), in: textView)
        #expect(scroll.contentView.bounds.minY == 0)
    }

    @Test func pdfReturnsToTheSamePage() throws {
        let data = try Documents(comparison: comparison(), options: Options()).pdf().data
        let view = PDFView(frame: NSRect(x: 0, y: 0, width: 600, height: 800))
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        view.autoScales = true
        func page() -> Int? {
            view.layoutDocumentView()
            return view.currentPage.flatMap { view.document?.index(for: $0) }
        }
        let coordinator = PDFPreview.Coordinator()
        coordinator.show(data, content: ExportContent.verses.rawValue, in: view)
        let document = try #require(view.document)
        #expect(document.pageCount > 6)
        view.go(to: try #require(document.page(at: 5)))
        #expect(page() == 5)
        // Midway down page 5: new pages of the same content open there (PDFView alone would keep the
        // page but go to its top).
        let page5 = try #require(view.document?.page(at: 5))
        view.go(to: PDFDestination(page: page5, at: NSPoint(x: 0, y: page5.bounds(for: .mediaBox).height / 2)))
        _ = page()
        let point = try #require(view.currentDestination?.point)
        coordinator.show(data, content: ExportContent.verses.rawValue, in: view)
        #expect(page() == 5)
        #expect(abs((view.currentDestination?.point.y ?? 0) - point.y) < 2)
        // Other content (a word index) opens at its first page.
        coordinator.show(data, content: ExportContent.concordance.rawValue, in: view)
        #expect(page() == 0)
    }
}
