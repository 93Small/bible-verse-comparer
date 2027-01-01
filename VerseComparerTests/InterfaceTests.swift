import Testing
import Foundation
import AppKit
import PDFKit
@testable import Bible_Verse_Comparer

@Suite("Superseded previews stop early")
struct CancelledRenderTests {
    static let comparison = Comparison((1...300).map { Verse(book: "Test", chapter: 1, number: $0, text: "Verse number \($0) with shared words.") })

    @Test func cancelledRendersStopAndNormalOnesFinish() async throws {
        let documents = Documents(comparison: Self.comparison, options: Options())
        let cancelled = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return (html: documents.html(), rtf: documents.rtf(), pdf: try? documents.pdf().data)
        }.value
        #expect(!String(decoding: cancelled.html, as: UTF8.self).contains("verse-0"), "a cancelled render skips the verses")
        #expect(!String(decoding: cancelled.rtf, as: UTF8.self).contains("Verse number 1 "))
        let finished = String(decoding: documents.html(), as: UTF8.self)
        #expect(finished.contains("verse-0") && finished.contains("verse-299"), "an uncancelled render (like an export) is complete")
    }
}

/// Guards against the app getting slow again on big lists. Limits are about three times the measured
/// debug-build times (release builds are faster), so they catch a return to quadratic work, not noise.
@Suite("Performance", .serialized)
struct PerformanceTests {
    static let matthew = bundledBible.select("Matthew 1:1-28:20").verses
    static let gospels = bundledBible.select("Matthew 1:1-28:20\nMark 1:1-16:20\nLuke 1:1-24:53\nJohn 1:1-21:25").verses

    /// Times `body`, printing the result so test logs show the actual timings.
    func seconds(_ label: String = #function, _ body: () throws -> Void) rethrows -> Double {
        let start = ContinuousClock.now
        try body()
        let elapsed = ContinuousClock.now - start
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        print(String(format: "PERF %@: %.3f s", label, seconds))
        return seconds
    }

    @Test func wordFlashcardsBuildInLinearTime() {
        var options = Options()
        options.cardFrontContent = .words
        options.cardWordCounts = CardWordCounts(1)
        let documents = Documents(comparison: Comparison(Self.matthew), options: options)
        let time = seconds { _ = documents.flashcards }
        #expect(documents.flashcards.count > 800)
        #expect(time < 0.25, "\(time) s for \(documents.flashcards.count) cards (was 4.7 s before the word index)")
    }

    /// The fastest of `tries` timings of `body`. The other suites run alongside these tests and marking
    /// uses every core, so one timing can be several times the usual; the fastest is the fair one.
    func fastest(of tries: Int = 3, _ label: String = #function, _ body: () throws -> Void) rethrows -> Double {
        var best = Double.infinity
        for _ in 0..<tries { best = min(best, try seconds(label, body)) }
        return best
    }

    /// HTML with a Words card side set takes no longer than without: it doesn't build the cards. Both are
    /// timed back to back, so the comparison holds however busy the machine is.
    @Test func otherFormatsSkipBuildingCards() {
        let comparison = Comparison(Self.matthew)
        var options = Options()
        let plain = fastest { _ = Documents(comparison: comparison, options: options).html() }
        options.cardFrontContent = .words
        options.cardWordCounts = CardWordCounts(1)
        let withCards = fastest { _ = Documents(comparison: comparison, options: options).html() }
        #expect(withCards < plain * 1.5 + 0.1, "HTML of Matthew in \(withCards) s with a Words card side, \(plain) s without")
        #expect(plain < 2.0, "HTML of Matthew in \(plain) s (about 0.5 s on its own)")
    }

    @Test func largePDFRenders() throws {
        let comparison = Comparison(Self.matthew)
        // A new Documents each time, so no try reuses another's marking.
        let time = try fastest { _ = try Documents(comparison: comparison, options: Options()).pdf() }
        #expect(time < 3.0, "Matthew PDF in \(time) s (was 1.4 s before line drawing and width caching)")
    }

    @Test func longestSharedPhrasesOnTheGospels() {
        let time = seconds { _ = Comparison(Self.gospels, unit: .longestPhrases()) }
        #expect(time < 6.0, "\(Self.gospels.count) verses in \(time) s (was 5.3 s before the phrase tree)")
    }
}

/// The speedups (marking reused between renders, look-alike runs joined, repeated runs kept for the
/// slider) give exactly what a fresh render or comparison gives.
struct OptimizationTests {
    static let verses = PerformanceTests.gospels

    /// Up to four recent comparisons are kept, but long ones give way to stay within the verse budget.
    @Test func recentComparisonsStayWithinTheirBudget() throws {
        let recent = RecentComparisons()
        let bible = ObjectIdentifier(bundledBible)
        func key(_ source: String) -> RecentComparisons.Key { .init(bible: bible, source: source, limit: nil, unit: .words) }
        func keep(_ source: String, verses: Int) {
            let chosen = Array(Self.verses.prefix(verses))
            recent.save(Bible.Selection(verses: chosen, errors: [], duplicates: 0), Comparison(chosen), for: key(source))
        }
        for name in ["a", "b", "c", "d", "e"] { keep(name, verses: 10) }
        #expect(recent.comparison(for: key("a")) == nil && recent.comparison(for: key("b")) != nil, "four short ones are kept")
        keep("long", verses: 1_500)
        keep("longer", verses: 1_000)
        #expect(recent.comparison(for: key("longer")) != nil && recent.comparison(for: key("long")) == nil, "the older long one gives way")
        #expect(recent.comparison(for: key("e")) == nil, "and the short ones behind it")
        keep("huge", verses: 3_000)
        #expect(recent.comparison(for: key("huge")) != nil, "the newest is kept even past the budget")
    }

    @Test func reusedMarkingMatchesAFreshRender() {
        let comparison = Comparison(Self.verses.prefix(200).map { $0 }, unit: .longestPhrases())
        var options = Options()
        options.markPhrases = true
        let cache = MarkingCache()
        var first = Documents(comparison: comparison, options: options)
        first.useMarkingCache(cache)
        _ = first.html()
        // An output-only change reuses the marking; the result is what a fresh render writes.
        var bigger = options
        bigger.htmlSize = 18
        var reused = Documents(comparison: comparison, options: bigger)
        reused.useMarkingCache(cache)
        #expect(reused.html() == Documents(comparison: comparison, options: bigger).html())
        // A marking change doesn't reuse it.
        var bold = options
        bold.styleTwice.bold = true
        var remarked = Documents(comparison: comparison, options: bold)
        remarked.useMarkingCache(cache)
        #expect(remarked.html() == Documents(comparison: comparison, options: bold).html())
        #expect(remarked.html() != reused.html())
        #expect(options.markingKey == bigger.markingKey && options.markingKey != bold.markingKey)
    }

    @Test func joiningRunsKeepsTheText() {
        let comparison = Comparison(Self.verses.prefix(50).map { $0 }, unit: .longestPhrases())
        var options = Options()
        options.markPhrases = true
        let documents = Documents(comparison: comparison, options: options)
        for index in comparison.shown {
            let raw = documents.heading(index) + [Run(text: " ")] + documents.verse(index)
            let joined = documents.full(index)
            #expect(joined.map(\.text).joined() == raw.map(\.text).joined())
            #expect(joined.count < raw.count)
            #expect(zip(joined, joined.dropFirst()).allSatisfy { !$0.looksLike($1) }, "no two neighbors look alike")
        }
    }

    @Test func keptRunsGiveTheSameComparison() {
        let verses = Array(Self.verses.prefix(300)), other = Array(Self.verses.suffix(100))
        for minimum in [3, 5] {
            // Kept runs: the list was just compared at the shortest length.
            _ = Comparison(verses, unit: .longestPhrases(minimum: 2))
            let kept = Comparison(verses, unit: .longestPhrases(minimum: minimum))
            // Fresh: another list compared in between replaces the kept runs.
            _ = Comparison(other, unit: .longestPhrases(minimum: 2))
            let fresh = Comparison(verses, unit: .longestPhrases(minimum: minimum))
            #expect(kept.phraseMarks.map { $0.map(\.count) } == fresh.phraseMarks.map { $0.map(\.count) })
            #expect(kept.wholePhrases.map { $0.map(\.words) } == fresh.wholePhrases.map { $0.map(\.words) })
            #expect(kept.wholePhrases.flatMap { $0 }.allSatisfy { $0.words.count >= minimum })
        }
    }
}

/// Text files dropped on the verse list, and the preview's zoom steps.
struct GUIHelperTests {
    @Test func droppedTextFilesBecomeListLines() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Dropped-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = folder.appendingPathComponent("a.txt"), second = folder.appendingPathComponent("b.txt")
        try Data("Jn 3:16\nPs 23\n\n".utf8).write(to: first)
        try Data("  Rom 5:8  ".utf8).write(to: second)
        #expect(AppModel.verseListText(fromFiles: [first, second]) == "Jn 3:16\nPs 23\nRom 5:8")

        let picture = folder.appendingPathComponent("c.png")
        try Data([0x89, 0x50, 0x4E, 0x47, 0x00, 0x00, 0x1A, 0x0A]).write(to: picture)
        #expect(AppModel.verseListText(fromFiles: [picture]) == nil, "binary files are refused")
        let empty = folder.appendingPathComponent("d.txt")
        try Data(" \n".utf8).write(to: empty)
        #expect(AppModel.verseListText(fromFiles: [empty]) == nil)
    }

    @Test func zoomStepsStayInRange() {
        #expect(AppModel.previewZoom(from: 1, larger: true) == 1.1)
        #expect(AppModel.previewZoom(from: 1, larger: false) == 0.9)
        #expect(AppModel.previewZoom(from: 3, larger: true) == 3)
        #expect(AppModel.previewZoom(from: 0.5, larger: false) == 0.5)
        #expect(AppModel.previewZoom(from: 1.3, larger: false) == 1.25, "an in-between zoom goes to the next step")
    }
}

/// Go to Verse, Back, clickable references and Find in the previews.
@MainActor
struct NavigationTests {
    static let comparison = Comparison([
        Verse(book: "John", chapter: 3, number: 16, text: "For God so loved the world."),
        Verse(book: "Romans", chapter: 5, number: 8, text: "But God commendeth his love."),
        Verse(book: "1 John", chapter: 4, number: 10, text: "Herein is love, not that we loved God."),
    ])

    @Test func textPreviewsMarkEachVerseAndLinkReferences() {
        let text = Documents(comparison: Self.comparison, options: Options()).preview()
        var anchors = [Int](), links = [URL]()
        text.enumerateAttribute(.verseAnchor, in: NSRange(location: 0, length: text.length)) { value, _, _ in if let index = value as? Int { anchors.append(index) } }
        text.enumerateAttribute(.link, in: NSRange(location: 0, length: text.length)) { value, _, _ in if let url = value as? URL { links.append(url) } }
        #expect(anchors == [0, 1, 2], "each verse's heading is marked")
        #expect(!links.isEmpty && links.allSatisfy { $0.scheme == "verse" }, "references link to their verses")
        #expect(links.contains(URL(string: "verse:1")!))
    }

    @Test func pdfsRecordWhereEachVerseStarts() throws {
        let pdf = try Documents(comparison: Self.comparison, options: Options()).pdf()
        #expect(pdf.anchors.keys.sorted() == [0, 1, 2])
        #expect(pdf.anchors.values.allSatisfy { $0.page == 0 }, "three short verses fit on the first page")
        #expect(pdf.anchors[0]!.point.y > pdf.anchors[2]!.point.y, "later verses are lower on the page")
    }

    @Test func findIgnoresCaseAndAccents() {
        #expect(AppModel.findRanges("god", in: "God and GOD and Gód").count == 3)
        #expect(AppModel.findRanges("love", in: "loved love").map(\.location) == [0, 6])
        #expect(AppModel.findRanges("x", in: "none").isEmpty)
        #expect(findStatus(1, of: 4) == "2 of 4" && findStatus(0, of: 0) == "Not found")
    }

    @Test func requestsGoToThePreviewOrToTheCard() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.input = "Jn 3:16\nRom 5:8\n1 Jn 4:10"
        model.compare()
        await model.finishPendingWork()
        #expect(model.shownVerses.map(\.reference) == ["John 3:16", "Romans 5:8", "1 John 4:10"])
        model.goToVerse(1)
        #expect(model.previewRequest?.action == .verse(1))
        let first = model.previewRequest?.id
        model.goToVerse(1)
        #expect(model.previewRequest?.id != first, "asking again is a new request")
        model.goBack()
        #expect(model.previewRequest?.action == .back)

        model.findText = "  love "
        model.findNext(backwards: true)
        #expect(model.findShown && model.previewRequest?.action == .find("love", backwards: true))

        model.content = .flashcards
        model.format = .anki
        model.goToVerse(2)
        #expect(model.cardIndex == 2, "Anki cards go to the verse's card")
        #expect(!model.canFind)
        model.content = .concordance
        #expect(!model.canGoToVerse, "a word index has no verses to go to")
    }
}

/// The key above the preview explains only what the preview marks.
@MainActor
struct MarkingKeyTests {
    @Test func samplesUseWordsAndPhrasesFromTheDisplayedVerses() {
        let verses = [
            Verse(book: "Test", chapter: 1, number: 1, text: "Love is kind"),
            Verse(book: "Test", chapter: 1, number: 2, text: "Love is patient")
        ]
        let comparison = Comparison(verses, unit: .longestPhrases(minimum: 2))
        #expect(comparison.markingExample(count: 1, phrase: false) == "kind")
        #expect(comparison.markingExample(count: 2, phrase: false) == "Love")
        #expect(comparison.markingExample(count: 2, phrase: true) == "Love is")
        #expect(comparison.markingExample(count: 3, phrase: true) == nil)
    }

    @Test func firstLaunchWaitsForInputAndTourUsesAnExampleOnlyWhenEmpty() async throws {
        let name = "EmptyStudy-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults, comparesAtLaunch: true)
        await model.finishPendingWork()
        #expect(model.input.isEmpty && model.comparison == nil)
        #expect(!AppDefaults.settingsShown)
        model.startTour()
        await model.finishPendingWork()
        #expect(model.ready && model.input == AppModel.examples.first?.list)
        model.tourStep = nil
        model.input = "Ps 23"
        model.startTour()
        await model.finishPendingWork()
        #expect(model.input == "Ps 23")
    }

    @Test func welcomeAppearsOnceAndTourCanBeReplayed() throws {
        let name = "Welcome-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults, bibleFolder: nil)
        #expect(model.showWelcome)
        model.welcomeAppeared()
        let next = AppModel(defaults: defaults, bibleFolder: nil)
        #expect(!next.showWelcome)
        next.startTour()
        #expect(next.tourStep == .references && !next.showWelcome)
        next.searchBible(for: "love")
        #expect(next.showingBibleSearch && next.bibleSearchQuery == "love")
    }

    @Test func emptyGuidanceFollowsCurrentComparisonAndCardFilters() async throws {
        let name = "Guidance-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.input = "Gen 1:1"
        model.markPhrases = true
        model.longestPhraseMinimum = 32
        await model.finishPendingWork()
        #expect(model.needsPhraseGuidance)
        model.content = .flashcards
        model.options.cardFrontContent = .words
        model.options.cardWordCounts.once = false
        model.options.cardWordCounts.twice = false
        model.options.cardWordCounts.threeTimes = false
        await model.finishPendingWork()
        #expect(!model.needsPhraseGuidance && model.needsCardGuidance)
        model.format = .anki
        #expect(model.needsCardGuidance)
        model.options.cardWordCounts.once = true
        #expect(!model.needsCardGuidance)
        model.input = ""
        await model.finishPendingWork()
        #expect(!model.needsCardGuidance && model.error.isEmpty)
    }

    @Test func wordIndexKeyFollowsWhatItLists() {
        var options = Options()
        options.markWords = false
        options.markPhrases = true
        let phrasesFound = ComparisonUnit.longestPhrases(minimum: 2)
        // A CSV is plain text: no key.
        #expect(!MarkingKey(options: options, content: .concordance, unit: phrasesFound, format: .csv).isShown)
        // An index of words with Rare Word Count off is plain, even though phrases are marked in the verses.
        options.concordanceOfPhrases = false
        #expect(!MarkingKey(options: options, content: .concordance, unit: phrasesFound, format: .html).isShown)
        // An index of marked phrases has a key.
        options.concordanceOfPhrases = true
        #expect(MarkingKey(options: options, content: .concordance, unit: phrasesFound, format: .pdf).isShown)
        // Verses always do.
        #expect(MarkingKey(options: options, content: .verses, unit: phrasesFound, format: .rtf).isShown)
    }
}

/// Go to Verse finds verses however their reference is typed, and names them as the preview does.
@MainActor
struct GoToVerseFilterTests {
    @Test func referencesInAnyFormPickTheirVerses() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.input = "Ps 8:1-3\nJn 3:16"
        model.compare()
        await model.finishPendingWork()
        #expect(model.shownVerses.first?.reference == "Psalm 8:1", "named as the preview names them")
        for query in ["Psalm 8", "Ps 8", "psalms 8", "Psalm 8:1-3"] {
            #expect(model.shownVerses(matching: query).map(\.reference) == ["Psalm 8:1", "Psalm 8:2", "Psalm 8:3"], "\(query)")
        }
        #expect(model.shownVerses(matching: "Ps 8:2").map(\.reference) == ["Psalm 8:2"])
        #expect(model.shownVerses(matching: "Jn").map(\.reference) == ["John 3:16"], "a whole book")
        #expect(model.shownVerses(matching: "3:16").map(\.reference) == ["John 3:16"], "other text matches the names")
        #expect(model.shownVerses(matching: "").count == 4)
    }
}
