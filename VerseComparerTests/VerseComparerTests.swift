import Testing
import Foundation
import AppKit
import PDFKit
@testable import Bible_Verse_Comparer

/// Removes a test's settings and the file they were saved in. Removing the settings alone leaves an
/// empty file behind in the app's Preferences folder, and thousands of test runs add up.
func forgetDefaults(_ name: String) {
    _ = sweptOldTestDefaults
    UserDefaults(suiteName: name)?.removePersistentDomain(forName: name)
    try? FileManager.default.removeItem(at: testPreferences.appendingPathComponent("\(name).plist"))
}

private let testPreferences = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Preferences")

/// Once per test run, removes test settings files more than ten minutes old: a model can save its
/// settings once more as it closes, just after its test cleaned up, so a few would otherwise stay.
/// Newer files may belong to tests still running, so they're left alone.
private let sweptOldTestDefaults: Void = {
    let manager = FileManager.default
    let cutoff = Date().addingTimeInterval(-600)
    let files = (try? manager.contentsOfDirectory(at: testPreferences, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
    for file in files where file.lastPathComponent.hasPrefix("VerseComparerTests-") && file.pathExtension == "plist" {
        let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        if modified < cutoff { try? manager.removeItem(at: file) }
    }
}()

/// The bundled KJV, loaded once and shared (Bible is immutable). Tests run hosted in the app, so Bundle.main is the app bundle.
let bundledBible: Bible = {
    guard let folder = Bundle.main.resourceURL?.appendingPathComponent("Bible Books") else { fatalError("Missing app resources") }
    do { return try Bible(folder: folder) } catch { fatalError("Bundled Bible failed to load: \(error)") }
}()

@Suite("Bible loading and reference lookup")
struct BibleTests {
    @Test func loadsWholeBible() {
        #expect(bundledBible.verses.count == 31102)
        #expect(bundledBible.books.count == 66)
    }

    @Test func selectionPreservesOrderAndRemovesDuplicates() {
        let selection = bundledBible.select("John 3:16-17\nActs 1:1\nJohn 3:16")
        #expect(selection.errors.isEmpty)
        #expect(selection.verses.map(\.reference) == ["John 3:16", "John 3:17", "Acts 1:1"])
        #expect(selection.duplicates == 1)
    }

    @Test func rejectsInvalidEndpoint() {
        #expect(!bundledBible.select("John 3:16-999").errors.isEmpty)
    }

    @Test func crossChapterRange() {
        #expect(bundledBible.select("John 3:36-4:2").verses.map(\.reference) == ["John 3:36", "John 4:1", "John 4:2"])
    }

    @Test func wholeChapter() {
        #expect(bundledBible.select("Psalms 119").verses.count == 176)
    }

    /// Regression: a chapter of Int.max used to overflow and crash the app.
    @Test(arguments: ["John 9223372036854775807", "John 9223372036854775807:1", "John 99999999999999999999999"])
    func hugeChapterNumbersReportAnError(input: String) {
        let selection = bundledBible.select(input)
        #expect(selection.verses.isEmpty)
        #expect(!selection.errors.isEmpty)
    }

    @Test(arguments: [
        ("John", "john"), ("Jn", "john"), ("Psalm", "psalms"), ("Ps", "psalms"), ("Ps.", "psalms"),
        ("Rom", "romans"), ("1 Cor", "1corinthians"), ("I Corinthians", "1corinthians"), ("II Kings", "2kings"),
        ("First John", "1john"), ("1st Jn", "1john"), ("3rd John", "3john"), ("Song of Songs", "songofsolomon"),
        ("Phil", "philippians"), ("Philem", "philemon"), ("Revelations", "revelation"), ("Is", "isaiah"),
        ("Judg", "judges"), ("Jude", "jude"), ("Mt", "matthew"), ("Jas", "james"),
    ])
    func resolvesBookAbbreviations(typed: String, key: String) {
        #expect(bundledBible.resolveBook(typed) == .found(key))
    }

    @Test func ambiguousAbbreviationListsTheCandidates() {
        #expect(bundledBible.resolveBook("Jo") == .ambiguous(["Job", "Joel", "John", "Jonah", "Joshua"]))
        let errors = bundledBible.select("Jud 1:1").errors
        #expect(errors.count == 1)
        #expect(errors.first?.contains("Jude, Judges") == true)
    }

    @Test func unknownBookIsNotFound() {
        #expect(bundledBible.resolveBook("Hezekiah") == .missing)
        #expect(bundledBible.select("Hezekiah 1:1").errors.first?.contains("book not found") == true)
    }

    @Test(arguments: [
        ("In the beginning", "In the beginning"),
        ("  In  the\tbeginning\n", "In the beginning"),
        ("God’s word", "God’s word"),
        ("non\u{00A0}breaking", "non breaking"),
        ("ideographic\u{3000}space", "ideographic space"),
        ("", ""),
    ])
    func whitespaceIsNormalized(raw: String, expected: String) {
        #expect(Bible.normalized(raw) == expected)
    }

    /// A chosen folder is untrusted: an oversized "book" is refused before it is read into memory.
    @Test func oversizedBookFileIsRefused() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Huge \(UUID().uuidString.prefix(6))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Jude.json")
        #expect(FileManager.default.createFile(atPath: file.path, contents: Data("{}".utf8)))
        // A sparse file: reports 33 MB without writing 33 MB to disk.
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: UInt64(Bible.maxBookFileSize) + 1_048_576)
        try handle.close()
        #expect { try Bible(folder: folder) } throws: { error in
            error.localizedDescription.contains("Jude.json") && error.localizedDescription.contains("too large")
        }
    }

    @Test func tooManyBookFilesAreRefused() throws {
        let maximumBookCount = 256
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Many Books \(UUID().uuidString.prefix(6))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for index in 0...maximumBookCount {
            let file = folder.appendingPathComponent("Book\(index).json")
            #expect(FileManager.default.createFile(atPath: file.path, contents: Data("{}".utf8)))
        }
        #expect { try Bible(folder: folder) } throws: { error in
            error.localizedDescription.contains("more than \(maximumBookCount)")
        }
    }

    @Test func excessiveAggregateBookSizeIsRefused() throws {
        let maximumFolderSize = 256 * 1_048_576
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Large Bible \(UUID().uuidString.prefix(6))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let fileCount = maximumFolderSize / Bible.maxBookFileSize + 1
        for index in 0..<fileCount {
            let file = folder.appendingPathComponent("Book\(index).json")
            #expect(FileManager.default.createFile(atPath: file.path, contents: Data()))
            let handle = try FileHandle(forWritingTo: file)
            try handle.truncate(atOffset: UInt64(Bible.maxBookFileSize))
            try handle.close()
        }
        #expect { try Bible(folder: folder) } throws: { error in
            error.localizedDescription.contains("total limit")
        }
    }

    @Test func abbreviationsWorkInReferences() {
        let selection = bundledBible.select("Ps 23:1\nJn 3:16\nII Kings 2:11")
        #expect(selection.errors.isEmpty)
        #expect(selection.verses.map(\.reference) == ["Psalms 23:1", "John 3:16", "2 Kings 2:11"])
    }
}

@Suite("Word comparison")
struct ComparisonTests {
    /// Results from the original JavaScript version of the app, which the comparison must match.
    static let fixtures: [(verses: [String], prefixes: [Int], suffixes: [Int], counts: [String: Int])] = [
        (["For God loved the world.", "For God sent his Son.", "Herein is love."], [3, 3, 1], [1, 1, 1],
         ["for": 2, "god": 2, "loved": 1, "the": 1, "world": 1, "sent": 1, "his": 1, "son": 1, "herein": 1, "is": 1, "love": 1]),
        (["The same words.", "The same words."], [3, 3], [3, 3], ["the": 2, "same": 2, "words": 2]),
        (["One", "One two"], [1, 2], [1, 1], ["one": 2, "two": 1]),
        (["John’s words, are true.", "John's words remain.", "True words!"], [3, 3, 1], [1, 1, 1],
         ["john's": 2, "words": 3, "are": 1, "true": 2, "remain": 1]),
        (["Blue green red black black.", "Green red black.", "Red black."], [1, 1, 1], [2, 3, 2],
         ["blue": 1, "green": 2, "red": 3, "black": 4]),
        (["", "A word."], [0, 1], [0, 1], ["a": 1, "word": 1]),
    ]

    @Test func matchesBrowserVersionFixtures() {
        for fixture in Self.fixtures {
            let verses = fixture.verses.enumerated().map { i, text in Verse(book: "Test", chapter: 1, number: i + 1, text: text) }
            let comparison = Comparison(verses)
            #expect(comparison.verses.map(\.prefix) == fixture.prefixes, "\(fixture.verses)")
            #expect(comparison.verses.map(\.suffix) == fixture.suffixes, "\(fixture.verses)")
            #expect(comparison.counts == fixture.counts, "\(fixture.verses)")
        }
    }
}

@Suite("Document exports")
struct DocumentTests {
    static let pair = Comparison([
        Verse(book: "John", chapter: 1, number: 1, text: "Shared words, here."),
        Verse(book: "John", chapter: 1, number: 2, text: "Shared words, there."),
    ])
    static let longVerse = Comparison([Verse(book: "Acts", chapter: 9, number: 1, text: String(repeating: "A long verse, with punctuation! ", count: 100))])
    static var linkedOptions: Options {
        var options = Options()
        options.htmlLinks = true; options.pdfLinks = true; options.rtfLinks = true
        options.numberVerses = true; options.boldNumbers = false; options.directions = true
        return options
    }

    @Test func htmlHasLinkDestinations() {
        let html = String(decoding: Documents(comparison: Self.pair, options: Self.linkedOptions).html(), as: UTF8.self)
        #expect(html.contains("href=\"#verse-1\""))
        #expect(html.contains("id=\"verse-1\""))
    }

    @Test func htmlEscapesVerseText() {
        let comparison = Comparison([Verse(book: "Test", chapter: 1, number: 1, text: "<script>alert(1)</script> & \"quotes\"")])
        let html = String(decoding: Documents(comparison: comparison, options: Options()).html(), as: UTF8.self)
        #expect(!html.contains("<script>"))
        #expect(html.contains("&lt;"))
    }

    @Test func rtfHasLinks() {
        let rtf = String(decoding: Documents(comparison: Self.pair, options: Self.linkedOptions).rtf(), as: UTF8.self)
        #expect(rtf.contains("HYPERLINK"))
        #expect(rtf.contains("bkmkstart verse1"))
    }

    @Test func pdfFitsOnOnePage() throws {
        let pdf = try Documents(comparison: Self.pair, options: Self.linkedOptions).pdf()
        #expect(PDFDocument(data: pdf.data)?.pageCount == 1)
    }

    @Test func flashcardsHaveTwoPagesPerVerse() throws {
        var options = Self.linkedOptions
        options.flashcards = true; options.customPage = true; options.width = 5; options.height = 3
        let pdf = try Documents(comparison: Self.pair, options: options).pdf()
        #expect(PDFDocument(data: pdf.data)?.pageCount == 4)
    }

    @Test func cardFrontAndBackContentCanBeChosenIndependently() throws {
        let comparison = Comparison([
            Verse(book: "Test", chapter: 1, number: 1, text: "Alpha shared omega."),
            Verse(book: "Test", chapter: 1, number: 2, text: "Beta shared delta."),
        ])
        var options = Options()
        #expect(options.cardFrontContent == .verseReference)
        #expect(options.cardBackContent == .verseText)
        options.cardFrontContent = .uniqueBeginning
        options.cardBackContent = .uniqueEnding
        let documents = Documents(comparison: comparison, options: options)

        #expect(documents.card(options.cardFrontContent, index: 0).map(\.text).joined() == "Alpha")
        #expect(documents.card(options.cardBackContent, index: 0).map(\.text).joined() == "omega.")
        #expect(documents.card(.verseReference, index: 0).map(\.text).joined() == "Test 1:1")
        var once = options
        once.cardWordCounts = CardWordCounts(1)
        #expect(Documents(comparison: comparison, options: once).card(.words, index: 0).map(\.text).joined() == "Alpha omega")
        #expect(documents.card(.verseText, index: 0).map(\.text) == documents.verse(0).map(\.text))
    }

    @Test func uniqueWordFlashcardsCreateOneCardPerWordAndSkipEmptyVerses() throws {
        let comparison = Comparison([
            Verse(book: "Test", chapter: 1, number: 1, text: "Shared alpha omega."),
            Verse(book: "Test", chapter: 1, number: 2, text: "Shared beta."),
            Verse(book: "Test", chapter: 1, number: 3, text: "Shared shared."),
        ])
        var options = Options()
        options.flashcards = true
        options.cardFrontContent = .words
        options.cardWordCounts = CardWordCounts(1)
        options.cardBackContent = .verseReference
        options.customPage = true
        options.width = 5
        options.height = 3
        let documents = Documents(comparison: comparison, options: options)

        #expect(documents.flashcards.map(\.verseIndex) == [0, 0, 1])
        #expect(documents.flashcards.compactMap(\.focusWord?.text) == ["alpha", "omega", "beta"])
        #expect(documents.flashcards.map { documents.card(.verseReference, flashcard: $0).map(\.text).joined() } == ["Test 1:1", "Test 1:1", "Test 1:2"])
        #expect(PDFDocument(data: try documents.pdf().data)?.pageCount == 6)
    }

    @Test func repeatedWordFlashcardsCombineEveryMatchingVerse() throws {
        let comparison = Comparison([
            Verse(book: "Test", chapter: 1, number: 1, text: "Twice triple solo."),
            Verse(book: "Test", chapter: 1, number: 2, text: "Twice triple."),
            Verse(book: "Test", chapter: 1, number: 3, text: "Triple other."),
            Verse(book: "Test", chapter: 1, number: 4, text: "Common common common common."),
        ])
        var options = Options()
        options.cardFrontContent = .words
        options.cardWordCounts = CardWordCounts(2)
        options.cardBackContent = .verseReference
        var documents = Documents(comparison: comparison, options: options)

        #expect(documents.flashcards.compactMap(\.focusWord?.text) == ["Twice"])
        #expect(documents.flashcards[0].verseIndices == [0, 1])
        #expect(documents.card(.verseReference, flashcard: documents.flashcards[0]).map(\.text).joined() == "Test 1:1\nTest 1:2")

        options.cardFrontContent = .verseText
        options.cardBackContent = .words
        options.cardWordCounts = CardWordCounts(3)
        documents = Documents(comparison: comparison, options: options)
        #expect(documents.flashcards.compactMap(\.focusWord?.text) == ["triple"])
        #expect(documents.flashcards[0].verseIndices == [0, 1, 2])
        let sections = documents.card(.verseText, flashcard: documents.flashcards[0]).map(\.text).joined().components(separatedBy: "\n\n")
        #expect(sections.count == 3)
        #expect(sections[0].contains("solo."))
        #expect(sections[1].contains("Twice"))
        #expect(sections[2].contains("other."))
    }

    @Test func flashcardFrontsAndBacksAreCenteredByDefault() throws {
        var options = Options()
        #expect(options.centerFlashcards)
        options.flashcards = true
        options.customPage = true
        options.width = 5
        options.height = 3
        let comparison = Comparison([Verse(book: "John", chapter: 3, number: 16, text: "For God so loved the world.")])
        let document = try #require(PDFDocument(data: try Documents(comparison: comparison, options: options).pdf().data))
        #expect(document.pageCount == 2)
        for index in 0..<document.pageCount {
            let page = try #require(document.page(at: index))
            let pageBounds = page.bounds(for: .mediaBox)
            let textBounds = try #require(page.selection(for: pageBounds)).bounds(for: page)
            #expect(abs(textBounds.midX - pageBounds.midX) < 1)
            #expect(abs(textBounds.midY - pageBounds.midY) < 1)
        }
    }

    /// Scaling from the 576 pt ceiling uses estimated (proportional) widths in its search, then confirms
    /// with a real layout. Every card must still fit on its own page, and text must grow to fill it.
    @Test func ignoringSizesScalesEveryCardToFit() throws {
        let comparison = Comparison(bundledBible.select("Psalms 119").verses)
        var options = Options()
        options.flashcards = true; options.customPage = true; options.width = 5; options.height = 3
        options.flashcardScaling = .both; options.ignoreSizesWhenScaling = true
        let document = try #require(PDFDocument(data: try Documents(comparison: comparison, options: options).pdf().data))
        #expect(document.pageCount == comparison.verses.count * 2, "one front and one back page per verse")
        // A one-line reference front grows far beyond the default size rather than being shrunk needlessly.
        let font = document.page(at: 0)?.attributedString?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        #expect((font?.pointSize ?? 0) > 30)
    }

    @Test func flashcardScalingDefaultsOffAndCanTargetEitherSide() throws {
        #expect(Options().flashcardScaling == .off)
        func options(_ scaling: FlashcardScaling) -> Options {
            var options = Options()
            options.flashcards = true
            options.customPage = true
            options.width = 5
            options.height = 3
            options.flashcardScaling = scaling
            return options
        }

        let longBack = Comparison([
            Verse(book: "Test", chapter: 1, number: 1, text: String(repeating: "A long verse with punctuation. ", count: 25)),
        ])
        #expect(throws: AppFailure.self) {
            try Documents(comparison: longBack, options: options(.front)).pdf()
        }
        #expect(try Documents(comparison: longBack, options: options(.back)).pdf().data.isEmpty == false)

        let longFront = Comparison([
            Verse(book: String(repeating: "A", count: 80), chapter: 1, number: 1, text: "Short back."),
        ])
        #expect(try Documents(comparison: longFront, options: options(.front)).pdf().data.isEmpty == false)
        #expect(throws: AppFailure.self) {
            try Documents(comparison: longFront, options: options(.back)).pdf()
        }
        #expect(try Documents(comparison: longFront, options: options(.both)).pdf().data.isEmpty == false)
    }

    @Test func oversizedVerseThrowsNamingTheVerse() {
        var options = Self.linkedOptions
        options.customPage = true; options.width = 5; options.height = 3
        #expect { try Documents(comparison: Self.longVerse, options: options).pdf() } throws: { error in
            error.localizedDescription.contains("Acts 9:1")
        }
    }

    /// Links are written as named destinations while drawing; check they resolve to the right pages.
    /// Flash cards put verse 1's back on page 1 and verse 2's back on page 3, and each cites the other.
    @Test func pdfLinksJumpToTheCitedVerse() throws {
        var options = Self.linkedOptions
        options.flashcards = true; options.customPage = true; options.width = 5; options.height = 3
        let document = try #require(PDFDocument(data: try Documents(comparison: Self.pair, options: options).pdf().data))
        func linkTargets(onPage index: Int) -> [Int] {
            (document.page(at: index)?.annotations ?? []).compactMap { annotation in
                let destination = annotation.destination ?? (annotation.action as? PDFActionGoTo)?.destination
                return destination?.page.map(document.index(for:))
            }
        }
        #expect(!linkTargets(onPage: 1).isEmpty)
        #expect(Set(linkTargets(onPage: 1)) == [3])
        #expect(Set(linkTargets(onPage: 3)) == [1])
        #expect(linkTargets(onPage: 0).isEmpty, "Reference fronts have no subscripts")
    }

    @Test func pdfWithoutLinksHasNoAnnotations() throws {
        var options = Self.linkedOptions
        options.pdfLinks = false
        let document = try #require(PDFDocument(data: try Documents(comparison: Self.pair, options: options).pdf().data))
        #expect(document.page(at: 0)?.annotations.isEmpty == true)
    }

    @Test func wordLocationReferencesCanBeHidden() {
        let comparison = Comparison([
            Verse(book: "Test", chapter: 1, number: 1, text: "Three twice alpha."),
            Verse(book: "Test", chapter: 1, number: 2, text: "Three twice beta."),
            Verse(book: "Test", chapter: 1, number: 3, text: "Three gamma."),
        ])

        var options = Options()
        var documents = Documents(comparison: comparison, options: options)
        #expect(documents.verse(0).compactMap(\.target).count == 3, "two locations for “three” and one for “twice”")
        #expect(documents.card(.verseText, index: 0).compactMap(\.target).count == 3, "card exports show the same references")

        options.showWordReferences = false
        documents = Documents(comparison: comparison, options: options)
        #expect(documents.verse(0).contains { $0.subscripted } == false)
    }

    static var markedOptions: Options {
        var options = Options()
        options.countMarkers = true
        return options
    }

    @Test func countMarkersFollowColoredWords() {
        let runs = Documents(comparison: Self.pair, options: Self.markedOptions).verse(0)
        let markers = runs.filter(\.superscripted).map(\.text)
        #expect(markers == ["2", "2", "1"], "Shared² words² here¹")
        // Each marker takes its word's color and directly follows it.
        for (i, run) in runs.enumerated() where run.superscripted {
            #expect(i > 0 && runs[i - 1].color == run.color && !runs[i - 1].small)
        }
    }

    @Test func noMarkersOrKeyByDefault() {
        let documents = Documents(comparison: Self.pair, options: Options())
        #expect(!documents.verse(0).contains { $0.superscripted })
        let html = String(decoding: documents.html(), as: UTF8.self)
        #expect(!html.contains("<sup>"))
        #expect(!html.contains("Key:"))
        #expect(!String(decoding: documents.rtf(), as: UTF8.self).contains("\\super"))
    }

    @Test func markersAndKeyInHTMLAndRTF() {
        let documents = Documents(comparison: Self.pair, options: Self.markedOptions)
        let html = String(decoding: documents.html(), as: UTF8.self)
        #expect(html.contains("<p class=\"legend\">"))
        #expect(html.contains("<sup><span style=\"color:#1559b3\">1</span></sup>"))
        let rtf = String(decoding: documents.rtf(), as: UTF8.self)
        #expect(rtf.contains("\\super"))
        #expect(rtf.contains("Key: "))
        #expect(documents.preview().string.hasPrefix("Key: once1"))
    }

    @Test func markersAndKeyInPDF() throws {
        let pdf = try Documents(comparison: Self.pair, options: Self.markedOptions).pdf()
        let text = try #require(PDFDocument(data: pdf.data)?.string)
        #expect(text.contains("Key:"))
        #expect(PDFDocument(data: pdf.data)?.pageCount == 1)
    }

    /// Flash cards must stay strict front/back pairs, so they get markers but no key page.
    @Test func flashcardsGetMarkersButNoKey() throws {
        var options = Self.markedOptions
        options.flashcards = true; options.customPage = true; options.width = 5; options.height = 3
        let document = try #require(PDFDocument(data: try Documents(comparison: Self.pair, options: options).pdf().data))
        #expect(document.pageCount == 4)
        #expect(document.string?.contains("Key:") == false)
    }

    @Test func allowBreaksReportsSpanningVerse() throws {
        var options = Self.linkedOptions
        options.customPage = true; options.width = 5; options.height = 3; options.allowBreaks = true
        let pdf = try Documents(comparison: Self.longVerse, options: options).pdf()
        #expect(pdf.overflowing == ["Acts 9:1"])
        #expect((PDFDocument(data: pdf.data)?.pageCount ?? 0) > 1)
    }
}

@Suite("Anki export")
struct AnkiTests {
    @Test func repeatedExportsProduceZipFiles() throws {
        let documents = Documents(comparison: DocumentTests.pair, options: DocumentTests.linkedOptions)
        for _ in 0..<3 {
            let data = try Anki.package(documents, deckName: "Swift test")
            #expect(data.prefix(2) == Data([0x50, 0x4b]), "ZIP signature missing")
        }
    }

    @Test func zipChecksumMatchesStandardCRC32() {
        #expect(Zip.crc32(Data("123456789".utf8)) == 0xCBF43926)
        #expect(Zip.crc32(Data()) == 0)
    }

    @Test func zipHasExpectedStructure() throws {
        let zip = try Zip.archive([("collection.anki2", Data(repeating: 7, count: 5000)), ("media", Data("{}".utf8))])
        #expect(zip.prefix(4) == Data([0x50, 0x4b, 0x03, 0x04]), "local file header")
        #expect(zip.suffix(22).prefix(4) == Data([0x50, 0x4b, 0x05, 0x06]), "end of central directory")
        #expect(zip.count < 5000, "repetitive data should be compressed")
    }

    @Test func largeDeck() throws {
        let verses = bundledBible.select("John 3:16-17\nActs 1:1").verses
        let many = Comparison(Array(repeating: verses, count: 96).flatMap { $0 }.enumerated().map { i, v in
            Verse(book: "Test", chapter: 1, number: i + 1, text: v.text)
        })
        let deck = try Anki.package(Documents(comparison: many, options: Options()), deckName: "288 verse test")
        #expect(!deck.isEmpty)
    }
}

@Suite("Saved settings")
@MainActor
struct SettingsTests {
    /// A throwaway defaults domain so tests never touch the user's real settings.
    private func freshDefaults() -> UserDefaults {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        forgetDefaults(name)
        return defaults
    }

    @Test func defaultsWhenNothingSaved() {
        let model = AppModel(defaults: freshDefaults(), bibleFolder: nil)
        #expect(model.input == AppModel.defaultInput)
        #expect(model.filename == AppModel.defaultFilename)
        #expect(model.format == .html)
        #expect(model.options == Options.appDefaults)
    }

    @Test func settingsAndVerseListSurviveRelaunch() async {
        let defaults = freshDefaults()
        let first = AppModel(defaults: defaults, bibleFolder: nil)
        first.input = "Ps 23"
        first.filename = "Quiz set"
        first.content = .flashcards
        first.format = .pdf
        first.options.pdfSize = 18
        first.options.countMarkers = true
        first.options.blue = NSColor(srgbRed: 0.2, green: 0.4, blue: 0.6, alpha: 1)

        await first.finishPendingWork()
        let second = AppModel(defaults: defaults, bibleFolder: nil)
        #expect(second.input == "Ps 23")
        #expect(second.filename == "Quiz set")
        #expect(second.content == .flashcards && second.format == .pdf)
        #expect(second.options.pdfSize == 18)
        #expect(second.options.flashcards)
        #expect(second.options.countMarkers)
        #expect(hex(second.options.blue) == hex(first.options.blue))
    }

    @Test func restoreDefaultsResetsSettingsButKeepsVerseList() async {
        let defaults = freshDefaults()
        let model = AppModel(defaults: defaults, bibleFolder: nil)
        model.input = "Ps 23"
        model.filename = "Quiz set"
        model.format = .pdf
        model.options.pdfSize = 18
        model.options.countMarkers = true
        model.options.red = NSColor(srgbRed: 0.5, green: 0, blue: 0.5, alpha: 1)
        for key in [AppModel.Key.versesShown, AppModel.Key.settingsShown] + AppModel.Key.sectionNames.map(AppModel.Key.section) {
            defaults.set(true, forKey: key)
        }

        model.restoreDefaults()

        #expect(model.options == Options.appDefaults)
        #expect(model.format == .html)
        #expect(model.filename == AppModel.defaultFilename)
        #expect(model.input == "Ps 23", "the verse list is content, not a setting")
        for key in [AppModel.Key.versesShown, AppModel.Key.settingsShown] + AppModel.Key.sectionNames.map(AppModel.Key.section) {
            #expect(defaults.object(forKey: key) == nil, "\(key) reset")
        }
        // The defaults are also what a relaunch sees.
        await model.finishPendingWork()
        let relaunched = AppModel(defaults: defaults, bibleFolder: nil)
        #expect(relaunched.options == Options.appDefaults)
        #expect(relaunched.format == .html)
        #expect(relaunched.input == "Ps 23")
    }

    @Test func corruptSettingsFallBackToDefaults() {
        let defaults = freshDefaults()
        defaults.set(Data("not json".utf8), forKey: AppModel.Key.options)
        defaults.set("Bogus", forKey: AppModel.Key.format)
        let model = AppModel(defaults: defaults, bibleFolder: nil)
        #expect(model.options == Options.appDefaults)
        #expect(model.format == .html)
    }

    /// Settings saved by an older or newer version (missing or extra keys) still load.
    @Test func partialSettingsKeepOtherDefaults() throws {
        let options = try #require(Options.decodingWithDefaults(from: Data(#"{"pdfSize": 20, "futureSetting": true}"#.utf8)))
        var expected = Options()
        expected.pdfSize = 20
        #expect(options == expected)
    }

    /// A damaged entry resets only itself; the other saved settings survive.
    @Test func damagedSettingFallsBackAlone() throws {
        let json = #"{"pdfSize": "huge", "flashcards": true, "red": [0.5, 0, 0.5], "green": [1, 2]}"#
        let options = try #require(Options.decodingWithDefaults(from: Data(json.utf8)))
        #expect(options.pdfSize == Options().pdfSize, "wrong type: back to default")
        #expect(options.green == Options().green, "malformed color: back to default")
        #expect(options.flashcards)
        #expect(hex(options.red) == "#800080")
    }

    /// Settings exactly as saved by the previous, hand-written encoder must load unchanged.
    @Test func settingsSavedByPreviousVersionLoad() throws {
        let saved = #"""
        {"numberVerses":true,"boldNumbers":false,"singularPsalm":false,"directions":true,"countMarkers":true,
         "blue":[0.2,0.4,0.6],"green":[0.0941,0.5059,0.2902],"red":[0.7725,0.1647,0.1922],
         "htmlSize":14,"pdfSize":16,"rtfSize":11,"pdfFrontSize":30,"pdfBackSize":18,"ankiFrontSize":24,"ankiBackSize":20,
         "htmlLinks":true,"pdfLinks":true,"rtfLinks":false,"customPage":true,"width":6,"height":4,
         "flashcards":true,"centerFlashcards":false,"flashcardScaling":"Back only","ignoreSizesWhenScaling":true,"allowBreaks":true}
        """#
        let options = try #require(Options.decodingWithDefaults(from: Data(saved.utf8)))
        #expect(options.numberVerses && !options.boldNumbers && !options.singularPsalm && options.directions && options.countMarkers)
        #expect(hex(options.blue) == "#336699")
        #expect((options.htmlSize, options.pdfSize, options.rtfSize) == (14, 16, 11))
        #expect((options.pdfFrontSize, options.pdfBackSize, options.ankiFrontSize, options.ankiBackSize) == (30, 18, 24, 20))
        #expect(options.htmlLinks && options.pdfLinks && !options.rtfLinks)
        #expect(options.customPage && options.width == 6 && options.height == 4)
        #expect(options.flashcards && !options.centerFlashcards && options.flashcardScaling == .back)
        #expect(options.ignoreSizesWhenScaling && options.allowBreaks)
        // And the new encoder writes the same shape back (colors as [r, g, b]).
        let reencoded = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(options)) as? [String: Any])
        #expect((reencoded["blue"] as? [Double])?.count == 3)
        #expect(reencoded["flashcardScaling"] as? String == "Back only")
    }
}

@Suite("App model")
@MainActor
struct AppModelTests {
    @Test func compareThenPreviewHTML() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        #expect(model.error.isEmpty)

        model.input = "Ps 23"
        model.compare()
        await model.finishPendingWork()
        #expect(model.error.isEmpty)
        #expect(model.comparison?.verses.count == 6)
        #expect(model.ready)
        #expect(model.html.contains("Psalm 23:1"))

        // Editing the list hides the preview until it is compared again.
        model.input += "\nJn 3:16"
        #expect(!model.ready)
    }

    private func comparedModel(_ input: String) async throws -> AppModel {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        forgetDefaults(name)
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.input = input
        model.compare()
        await model.finishPendingWork()
        return model
    }

    /// Switching back to a format whose preview is still valid reuses it at once, without re-rendering.
    @Test func switchingFormatsBackReusesThePreview() async throws {
        let model = try await comparedModel("Ps 23")
        let page = model.html
        #expect(page.contains("Psalm 23:1"))
        model.format = .rtf
        await model.finishPendingWork()
        #expect(model.richText.length > 0)
        model.format = .html
        #expect(model.html == page, "available immediately, not blanked and re-rendered")
        model.format = .rtf
        #expect(model.richText.length > 0)
    }

    /// A settings change keeps the old preview on screen until the new one is ready (no blank flash).
    @Test func settingChangeKeepsOldPreviewUntilReady() async throws {
        let model = try await comparedModel("Ps 23")
        let before = model.html
        model.options.htmlSize = 14
        #expect(model.html == before)
        await model.finishPendingWork()
        #expect(model.html != before)
        #expect(model.html.contains("font-size:14.0pt"))
    }

    /// Typing and then undoing back to the compared text restores the preview without re-rendering.
    @Test func undoingAnEditReusesThePreview() async throws {
        let model = try await comparedModel("Ps 23")
        let page = model.html
        model.input += "\nJn 3:16"
        #expect(!model.ready)
        model.input = "Ps 23"
        #expect(model.ready)
        #expect(model.html == page)
    }

    /// A new comparison must never show another format's preview of the previous verses.
    @Test func newComparisonDropsStalePreviews() async throws {
        let model = try await comparedModel("Ps 23")
        model.format = .rtf
        await model.finishPendingWork()
        #expect(model.richText.string.contains("Psalm 23:1"))
        model.format = .html
        model.input = "Jn 3:16"
        model.compare()
        await model.finishPendingWork()
        #expect(model.html.contains("John 3:16"))
        #expect(model.richText.length == 0, "old RTF preview of Psalm 23 was dropped")
        model.format = .rtf
        await model.finishPendingWork()
        #expect(model.richText.string.contains("John 3:16"))
    }

    @Test func bundledBibleIsLabelled() async throws {
        let model = try await comparedModel("Ps 23")
        #expect(model.bibleFolder != nil)
        #expect(model.bibleFolderLabel == "KJV (built in)")
    }

    @Test func homeFolderIsShownAsTilde() throws {
        let home = String(cString: try #require(getpwuid(getuid())?.pointee.pw_dir))
        #expect(AppModel.abbreviatingHome(home + "/Documents/KJV Books") == "~/Documents/KJV Books")
        #expect(AppModel.abbreviatingHome(home) == "~")
        #expect(AppModel.abbreviatingHome("/Volumes/USB/KJV") == "/Volumes/USB/KJV")
        #expect(AppModel.abbreviatingHome(home + "extra/x") == home + "extra/x", "only whole path components")
    }

    /// Loading a chosen folder updates the label to its path; the views truncate it from the front.
    @Test func chosenFolderIsLabelledWithItsPath() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("My Study Bible \(UUID().uuidString.prefix(6))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let jude = try #require(Bundle.main.resourceURL?.appendingPathComponent("Bible Books/Jude.json"))
        try FileManager.default.copyItem(at: jude, to: folder.appendingPathComponent("Jude.json"))

        let model = try await comparedModel("Ps 23")
        model.load(folder)
        #expect(model.bibleFolder == nil, "no folder shown while loading")
        await model.finishPendingWork()
        #expect(model.error.isEmpty)
        #expect(model.bibleFolder == folder)
        #expect(model.bibleFolderLabel.hasSuffix(folder.lastPathComponent))
        #expect(model.bibleFolderLabel.hasPrefix("~/"))
        #expect(model.status.hasPrefix("25 verses · 1 books"))
    }

    /// A throwaway Bible folder holding just Jude (25 verses), inside the sandboxed test host's container.
    private func makeJudeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Remembered Bible \(UUID().uuidString.prefix(6))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let jude = try #require(Bundle.main.resourceURL?.appendingPathComponent("Bible Books/Jude.json"))
        try FileManager.default.copyItem(at: jude, to: folder.appendingPathComponent("Jude.json"))
        return folder
    }

    private func freshDefaults() throws -> (UserDefaults, String) {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        forgetDefaults(name)
        return (defaults, name)
    }

    @Test func chosenFolderIsRememberedAcrossRelaunch() async throws {
        let folder = try makeJudeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (defaults, name) = try freshDefaults()
        defer { forgetDefaults(name) }

        let first = AppModel(defaults: defaults)
        await first.finishPendingWork()
        first.load(folder, source: .chosen)
        await first.finishPendingWork()
        #expect(defaults.data(forKey: AppModel.Key.bibleBookmark) != nil)

        let relaunched = AppModel(defaults: defaults)
        await relaunched.finishPendingWork()
        #expect(relaunched.error.isEmpty)
        #expect(relaunched.bibleFolder?.standardizedFileURL.path == folder.standardizedFileURL.path)
        #expect(relaunched.status.hasPrefix("25 verses · 1 books"))
    }

    @Test func missingRememberedFolderFallsBackToBundled() async throws {
        let folder = try makeJudeFolder()
        let (defaults, name) = try freshDefaults()
        defer { forgetDefaults(name) }
        let first = AppModel(defaults: defaults)
        await first.finishPendingWork()
        first.load(folder, source: .chosen)
        await first.finishPendingWork()
        try FileManager.default.removeItem(at: folder)

        let relaunched = AppModel(defaults: defaults)
        await relaunched.finishPendingWork()
        #expect(relaunched.error.isEmpty)
        #expect(relaunched.bibleFolderLabel == "KJV (built in)")
        #expect(relaunched.status.hasPrefix(AppModel.unavailableNote))
        #expect(defaults.data(forKey: AppModel.Key.bibleBookmark) == nil, "the dead bookmark is forgotten")
    }

    @Test func folderThatFailsToLoadIsNotRemembered() async throws {
        let empty = FileManager.default.temporaryDirectory.appendingPathComponent("Empty \(UUID().uuidString.prefix(6))")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: empty) }
        let (defaults, name) = try freshDefaults()
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.load(empty, source: .chosen)
        await model.finishPendingWork()
        #expect(!model.error.isEmpty)
        #expect(defaults.data(forKey: AppModel.Key.bibleBookmark) == nil)
    }

    @Test func restoreDefaultsReturnsToBundledBible() async throws {
        let folder = try makeJudeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (defaults, name) = try freshDefaults()
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.load(folder, source: .chosen)
        await model.finishPendingWork()
        #expect(model.bibleFolderLabel != "KJV (built in)")

        model.restoreDefaults()
        await model.finishPendingWork()
        #expect(model.bibleFolderLabel == "KJV (built in)")
        #expect(model.status.hasPrefix("Settings restored to defaults · 31102 verses"))
        #expect(defaults.data(forKey: AppModel.Key.bibleBookmark) == nil)
    }

    @Test func compareReportsAmbiguousBooks() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.input = "Jo 1:1"
        model.compare()
        await model.finishPendingWork()
        #expect(model.comparison == nil)
        #expect(model.error.contains("Job, Joel, John, Jonah, Joshua"))
    }
}

@Suite("Concordance")
struct ConcordanceTests {
    /// The app's default list: John 3:16–17, Romans 5:8, 1 John 4:10.
    static let sample = Comparison(bundledBible.select("John 3:16-17\nRomans 5:8\n1 John 4:10").verses)

    private func entry(_ word: String, in concordance: Concordance = Concordance(sample)) throws -> Concordance.Entry {
        try #require(concordance.entries.first { $0.word == word })
    }

    @Test func countsEveryWordWithItsVerses() throws {
        let concordance = Concordance(Self.sample)
        let docs = Documents(comparison: Self.sample, options: Options())
        #expect(concordance.totalWords == Self.sample.verses.reduce(0) { $0 + $1.words.count })
        #expect(concordance.entries.count == Self.sample.counts.count, "one entry per distinct word")
        let loved = try entry("loved")
        #expect(loved.count == 3)
        #expect(docs.concordanceReferences(loved) == "John 3:16; 1 John 4:10 (×2)")
        #expect(docs.concordanceReferences(try entry("the")) == "John 3:16; John 3:17 (×3); 1 John 4:10")
    }

    @Test func entriesAreAlphabeticalIgnoringCase() {
        let words = Concordance(Self.sample).entries.map(\.word)
        #expect(words == words.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending })
    }

    /// Proper nouns keep their capitals; words capitalized only at the start of a sentence don't.
    @Test func showsWordsAsTheyNormallyAppear() throws {
        let words = Set(Concordance(Self.sample).entries.map(\.word))
        #expect(words.contains("God") && !words.contains("god"))
        #expect(words.contains("for") && !words.contains("For"), "“For” starts three of the verses but is lowercase elsewhere")
        #expect(words.contains("herein"), "only ever at the start of a verse, so not a proper noun")
        let custom = Comparison([Verse(book: "Test", chapter: 1, number: 1, text: "And the LORD said. Behold the LORD.")])
        #expect(Set(Concordance(custom).entries.map(\.word)) == ["and", "the", "LORD", "said", "behold"])
    }

    @Test func sectionsGroupByFirstLetter() {
        let sections = Concordance(Self.sample).sections
        #expect(sections.map(\.title) == sections.map(\.title).sorted())
        #expect(sections.allSatisfy { section in section.entries.allSatisfy { Concordance.sectionTitle($0.word) == section.title } })
        #expect(Concordance.sectionTitle("3") == "#")
    }

    @Test func csvHasHeaderRowsAndExcelFriendlyEncoding() {
        let data = Documents(comparison: Self.sample, options: Options()).concordanceCSV()
        #expect(data.prefix(3) == Data([0xEF, 0xBB, 0xBF]), "UTF-8 byte-order mark")
        let lines = String(decoding: data, as: UTF8.self).dropFirst().components(separatedBy: "\r\n").filter { !$0.isEmpty }
        #expect(lines.first == "Word,Occurrences,Verses,References")
        #expect(lines.count == Concordance(Self.sample).entries.count + 1)
        #expect(lines.contains("loved,3,2,John 3:16; 1 John 4:10 (×2)"))
    }

    @Test func csvFieldsAreQuotedAndFormulasNeutralized() {
        #expect(Documents.csvField("plain") == "plain")
        #expect(Documents.csvField("a,b") == "\"a,b\"")
        #expect(Documents.csvField("say \"hi\"") == "\"say \"\"hi\"\"\"")
        #expect(Documents.csvField("=HYPERLINK(1)") == "'=HYPERLINK(1)")
        #expect(Documents.csvField("+1; -2") == "'+1; -2")
        #expect(Documents.csvField("@cmd") == "'@cmd")
    }

    @Test func htmlRtfAndPdfContainTheEntries() throws {
        let docs = Documents(comparison: Self.sample, options: Options())
        let html = String(decoding: docs.concordanceHTML(), as: UTF8.self)
        #expect(html.contains("<h1>Word Index</h1>"))
        #expect(html.contains("loved</strong>"))
        #expect(html.contains("(3): John 3:16; 1 John 4:10 (×2)"))
        let rtf = try docs.concordanceRTF()
        #expect(rtf.prefix(5) == Data("{\\rtf".utf8))
        #expect(docs.concordanceAttributed().string.contains("loved (3): John 3:16; 1 John 4:10 (×2)"))
        let pdf = try #require(PDFDocument(data: try docs.concordancePDF()))
        #expect(pdf.pageCount >= 1)
        #expect(pdf.string?.contains("Word Index") == true)
        #expect(pdf.string?.contains("loved") == true)
    }

    /// A long chapter's concordance spans many pages even with flash-card settings left on.
    @Test func longConcordancePdfIgnoresFlashcardSettings() throws {
        var options = Options()
        options.flashcards = true; options.customPage = true; options.width = 5; options.height = 3
        let comparison = Comparison(bundledBible.select("Psalms 119").verses)
        let pdf = try #require(PDFDocument(data: try Documents(comparison: comparison, options: options).concordancePDF()))
        #expect(pdf.pageCount > 2)
    }
}

@Suite("Concordance in the app")
@MainActor
struct ConcordanceAppTests {
    private func comparedModel(_ input: String, defaults: UserDefaults) async -> AppModel {
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.input = input
        model.compare()
        await model.finishPendingWork()
        return model
    }

    private func freshDefaults() throws -> (UserDefaults, String) {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        forgetDefaults(name)
        return (defaults, name)
    }

    @Test func formatsDependOnContent() {
        #expect(ExportContent.verses.formats == [.html, .pdf, .rtf])
        #expect(ExportContent.flashcards.formats == [.pdf, .anki])
        #expect(ExportContent.concordance.formats == [.html, .pdf, .rtf, .csv])
    }

    @Test func switchingContentKeepsOrReplacesTheFormat() async throws {
        let (defaults, name) = try freshDefaults()
        defer { forgetDefaults(name) }
        let model = await comparedModel("Jn 3:16", defaults: defaults)
        model.format = .pdf
        model.content = .concordance
        #expect(model.format == .pdf, "PDF exists for both")
        model.format = .csv
        model.content = .verses
        #expect(model.format == .html, "CSV is concordance-only")
        model.content = .flashcards
        #expect(model.format == .pdf, "flash cards start as PDF")
        #expect(model.options.flashcards, "the PDF renders as flash cards")
        model.format = .anki
        model.content = .concordance
        #expect(model.format == .html, "Anki is flash-cards-only")
        #expect(!model.options.flashcards)
    }

    @Test func previewsShowTheConcordanceAndSwitchBack() async throws {
        let (defaults, name) = try freshDefaults()
        defer { forgetDefaults(name) }
        let model = await comparedModel("Jn 3:16\nRom 5:8", defaults: defaults)
        let versesPage = model.html
        #expect(versesPage.contains("John 3:16"))

        model.content = .concordance
        await model.finishPendingWork()
        #expect(model.html.contains("<h1>Word Index</h1>"))

        model.format = .csv
        await model.finishPendingWork()
        #expect(model.richText.string.hasPrefix("Word,Occurrences,Verses,References"))

        // Back to the verses: the cached verse preview is shown again at once, not the concordance.
        model.content = .verses
        #expect(model.format == .html)
        #expect(model.html == versesPage)
    }

    @Test func contentIsRememberedAndRestoredToDefault() async throws {
        let (defaults, name) = try freshDefaults()
        defer { forgetDefaults(name) }
        let first = AppModel(defaults: defaults, bibleFolder: nil)
        first.content = .concordance
        first.format = .csv
        let relaunched = AppModel(defaults: defaults, bibleFolder: nil)
        #expect(relaunched.content == .concordance)
        #expect(relaunched.format == .csv)
        relaunched.restoreDefaults()
        #expect(relaunched.content == .verses)
        #expect(relaunched.format == .html)
        #expect(defaults.object(forKey: AppModel.Key.content) == nil)
    }
}

@Suite("HTML preview modes")
@MainActor
struct HTMLPreviewModeTests {
    private func comparedModel(_ input: String, defaults: UserDefaults) async -> AppModel {
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.input = input
        model.compare()
        await model.finishPendingWork()
        return model
    }

    /// The styled-text preview carries the same content as the web page, at the HTML text size.
    @Test func htmlPreviewAlsoRendersStyledText() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = await comparedModel("Jn 3:16", defaults: defaults)
        model.options.htmlSize = 17
        await model.finishPendingWork()
        #expect(model.html.contains("John 3:16"))
        #expect(model.htmlStyled.string.contains("John 3:16"))
        // Includes the "/" that marks where the verse's unique opening ends, as in the web page.
        #expect(model.htmlStyled.string.contains("For/ God so loved the world"))
        let font = model.htmlStyled.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        #expect(font?.pointSize == 17)

        model.content = .concordance
        await model.finishPendingWork()
        #expect(model.htmlStyled.string.hasPrefix("Word Index"))
        #expect(model.htmlStyled.string.contains("loved (1): John 3:16"))
    }

    @Test func webPageFallsBackWhenUnavailable() {
        #expect(HTMLPreviewMode.effective(.styledText) == .styledText)
        #expect(HTMLPreviewMode.effective(.webPage) == (HTMLPreviewMode.webPagesAvailable ? .webPage : .styledText))
    }

    @Test func restoreDefaultsResetsThePreviewMode() throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        defaults.set(HTMLPreviewMode.styledText.rawValue, forKey: AppModel.Key.htmlPreviewMode)
        AppModel(defaults: defaults, bibleFolder: nil).restoreDefaults()
        #expect(defaults.object(forKey: AppModel.Key.htmlPreviewMode) == nil)
    }
}

@Suite("Verse limit")
@MainActor
struct VerseLimitTests {
    /// Each test's settings live in their own suite, removed when the test ends.
    let name = "VerseComparerTests-\(UUID().uuidString)"

    func model(_ input: String) async throws -> (AppModel, UserDefaults) {
        let defaults = try #require(UserDefaults(suiteName: name))
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.input = input
        return (model, defaults)
    }

    @Test func limitKeepsTheFirstVersesInListOrder() async throws {
        let (model, _) = try await model("Ps 23\nJn 3:16")
        defer { forgetDefaults(name) }
        model.limitVerses = true
        model.verseLimit = 4
        model.compare()
        await model.finishPendingWork()
        #expect(model.comparison?.verses.map(\.verse.number) == [1, 2, 3, 4])
        #expect(model.status.hasPrefix("First 4 of 7 verses compared"))
        #expect(model.selectedCount == 7)
        #expect(model.ready)
    }

    @Test func changingTheLimitRecomparesAutomatically() async throws {
        let (model, _) = try await model("Ps 23")
        defer { forgetDefaults(name) }
        model.compare()
        await model.finishPendingWork()
        #expect(model.comparison?.verses.count == 6)

        model.limitVerses = true
        model.verseLimit = 2
        #expect(!model.ready, "export waits for the limited comparison")
        await model.finishPendingWork()
        #expect(model.comparison?.verses.count == 2)
        #expect(model.ready)

        model.verseLimit = 5
        await model.finishPendingWork()
        #expect(model.comparison?.verses.count == 5)

        model.limitVerses = false
        await model.finishPendingWork()
        #expect(model.comparison?.verses.count == 6)
        #expect(model.status.hasPrefix("6 verses compared"))
    }

    @Test func aLimitLargerThanTheListComparesEverything() async throws {
        let (model, _) = try await model("Ps 23")
        defer { forgetDefaults(name) }
        model.limitVerses = true
        model.verseLimit = 50
        model.compare()
        await model.finishPendingWork()
        #expect(model.comparison?.verses.count == 6)
        #expect(model.status.hasPrefix("6 verses compared"))
    }

    @Test func limitIsClampedToAValidRange() async throws {
        let (model, _) = try await model("Ps 23")
        defer { forgetDefaults(name) }
        model.verseLimit = 0
        #expect(model.verseLimit == 1)
        model.verseLimit = -20
        #expect(model.verseLimit == 1)
        model.verseLimit = 1_000_000
        #expect(model.verseLimit == AppModel.maximumVerseLimit)
    }

    @Test func limitIsRememberedAndRestoredToDefault() async throws {
        let (model, defaults) = try await model("Ps 23")
        defer { forgetDefaults(name) }
        model.limitVerses = true
        model.verseLimit = 3
        await model.finishPendingWork()

        let relaunched = AppModel(defaults: defaults)
        await relaunched.finishPendingWork()
        #expect(relaunched.limitVerses)
        #expect(relaunched.verseLimit == 3)

        relaunched.restoreDefaults()
        await relaunched.finishPendingWork()
        #expect(!relaunched.limitVerses)
        #expect(relaunched.verseLimit == AppModel.defaultVerseLimit)
        let again = AppModel(defaults: defaults)
        #expect(!again.limitVerses && again.verseLimit == AppModel.defaultVerseLimit)
    }
}

@Suite("Comparing the whole list, outputting the first verses")
struct OutputLimitTests {
    /// "alpha" is in verses 1 and 3, so with only verse 1 output it still counts twice.
    static let verses = [
        Verse(book: "John", chapter: 1, number: 1, text: "alpha beta"),
        Verse(book: "John", chapter: 1, number: 2, text: "gamma delta"),
        Verse(book: "John", chapter: 1, number: 3, text: "alpha zeta"),
    ]

    @Test func everyVerseIsComparedButOnlyTheFirstAreShown() {
        let comparison = Comparison(Self.verses, outputLimit: 1)
        #expect(comparison.verses.count == 3)
        #expect(comparison.shown == 0..<1)
        #expect(comparison.counts["alpha"] == 2)
        #expect(Comparison(Self.verses).shown == 0..<3)
        #expect(Comparison(Self.verses, outputLimit: 50).shown == 0..<3)
    }

    @Test func outputsHoldOnlyTheShownVerses() throws {
        var options = Options()
        options.htmlLinks = true; options.rtfLinks = true
        let documents = Documents(comparison: Comparison(Self.verses, outputLimit: 1), options: options)
        let html = String(decoding: documents.html(), as: UTF8.self)
        #expect(html.contains(#"id="verse-0""#))
        #expect(!html.contains(#"id="verse-1""#) && !html.contains(#"id="verse-2""#))
        #expect(!html.contains("gamma") && !html.contains("zeta"))
        // The shared word is still colored and refers to the hidden verse, by name only.
        #expect(html.contains("John 1:3"))
        #expect(!html.contains(##"href="#verse-2""##))
        let rtf = String(decoding: documents.rtf(), as: UTF8.self)
        #expect(rtf.contains("John 1:3") && !rtf.contains("zeta") && !rtf.contains(#"HYPERLINK \\l "verse2""#))
        let pdf = try #require(PDFDocument(data: try documents.pdf().data))
        #expect(pdf.string?.contains("beta") == true && pdf.string?.contains("John 1:3") == true)
        #expect(pdf.string?.contains("zeta") == false)
    }

    @Test func flashcardsAndConcordanceSkipHiddenVerses() {
        var options = Options()
        options.cardFrontContent = .words
        options.cardWordCounts = CardWordCounts(2)
        let documents = Documents(comparison: Comparison(Self.verses, outputLimit: 1), options: options)
        #expect(documents.flashcards.map(\.focusWord?.key) == ["alpha"])
        #expect(documents.flashcards.first?.verseIndices == [0], "the hidden verse isn't on the card")

        let concordance = Concordance(Comparison(Self.verses, outputLimit: 1))
        #expect(concordance.verseCount == 1)
        #expect(concordance.entries.map(\.word) == ["alpha", "beta"])
    }
}

@Suite("Whole-list limit in the app")
@MainActor
struct WholeListLimitAppTests {
    @Test func comparesEverythingAndShowsTheFirst() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.input = "Ps 23\nJn 3:16"
        model.limitVerses = true
        model.verseLimit = 4
        model.compare()
        await model.finishPendingWork()
        #expect(model.comparison?.verses.count == 4)

        model.limitComparesWholeList = true
        #expect(!model.ready, "waits for the new comparison")
        await model.finishPendingWork()
        #expect(model.comparison?.verses.count == 7)
        #expect(model.comparison?.shown == 0..<4)
        #expect(model.status.hasPrefix("First 4 of 7 verses shown · all 7 compared"))
        #expect(model.ready)
        #expect(!model.html.contains("God so loved"), "John 3:16 is compared but not output")

        let relaunched = AppModel(defaults: defaults)
        #expect(relaunched.limitComparesWholeList)
        relaunched.restoreDefaults()
        #expect(!relaunched.limitComparesWholeList)
    }
}

@Suite("Optional word colors and unique-part underlines")
struct EmphasisOptionTests {
    /// Verse 1 starts like verse 2 ("Alpha beta") and ends like verse 3 ("eta theta"), so its unique
    /// beginning is "Alpha beta gamma" and its unique ending "delta eta theta", with "middle" between.
    static let comparison = Comparison([
        Verse(book: "Test", chapter: 1, number: 1, text: "Alpha beta gamma middle delta eta theta."),
        Verse(book: "Test", chapter: 1, number: 2, text: "Alpha beta zeta."),
        Verse(book: "Test", chapter: 1, number: 3, text: "Iota eta theta."),
    ])

    func runs(_ configure: (inout Options) -> Void) -> [Run] {
        var options = Options()
        configure(&options)
        return Documents(comparison: Self.comparison, options: options).verse(0)
    }
    func underlinedWords(_ runs: [Run]) -> [String] {
        runs.filter { $0.underline && !$0.text.hasPrefix("/") && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }.map(\.text)
    }
    func slashes(_ runs: [Run]) -> Int { runs.count { $0.text.hasPrefix("/") } }

    @Test func bothUnderlinesAreOnByDefault() {
        let runs = runs { _ in }
        #expect(underlinedWords(runs) == ["Alpha", "beta", "gamma", "delta", "eta", "theta"])
        #expect(slashes(runs) == 2)
    }

    @Test func eachUnderlineCanBeTurnedOff() {
        let noBeginning = runs { $0.uniqueBeginning.enabled = false }
        #expect(underlinedWords(noBeginning) == ["delta", "eta", "theta"])
        #expect(slashes(noBeginning) == 1)

        let noEnding = runs { $0.uniqueEnding.enabled = false }
        #expect(underlinedWords(noEnding) == ["Alpha", "beta", "gamma"])
        #expect(slashes(noEnding) == 1)

        let neither = runs { $0.uniqueBeginning.enabled = false; $0.uniqueEnding.enabled = false }
        #expect(underlinedWords(neither).isEmpty)
        #expect(slashes(neither) == 0)
        #expect(neither.filter { !$0.subscripted }.map(\.text).joined() == "Alpha beta gamma middle delta eta theta.", "the text itself is unchanged")
    }

    @Test func uniqueBeginningAndEndingCardsFollowTheOptions() {
        var options = Options()
        var documents = Documents(comparison: Self.comparison, options: options)
        #expect(documents.card(.uniqueBeginning, index: 0).contains { $0.underline })
        #expect(documents.card(.uniqueEnding, index: 0).contains { $0.underline })
        options.uniqueBeginning.enabled = false; options.uniqueEnding.enabled = false
        documents = Documents(comparison: Self.comparison, options: options)
        #expect(!documents.card(.uniqueBeginning, index: 0).contains { $0.underline })
        #expect(!documents.card(.uniqueEnding, index: 0).contains { $0.underline })
    }

    @Test func wordColorsCanBeTurnedOff() {
        let colored = runs { _ in }
        #expect(colored.contains { $0.color == .blue } && colored.contains { $0.color == .green })

        var options = Options()
        options.colorOnce = false; options.colorTwice = false; options.colorThreeTimes = false; options.countMarkers = true
        let documents = Documents(comparison: Self.comparison, options: options)
        let plain = documents.verse(0)
        #expect(plain.allSatisfy { $0.color == .black || $0.color == .darkGray }, "cross-references keep their gray")
        #expect(plain.contains { $0.superscripted && $0.text == "1" }, "count markers still show the counts")
        #expect(documents.legend().allSatisfy { $0.color == .black })
        #expect(!documents.legend().map(\.text).joined().contains("black"))
        let concordance = Concordance(Self.comparison)
        #expect(concordance.entries.flatMap(documents.concordanceRuns).allSatisfy { $0.color == .black || $0.color == .darkGray })
        let html = String(decoding: documents.html(), as: UTF8.self)
        #expect(html.contains("Alpha"))
    }

    @Test func settingsSavedBeforeTheseOptionsKeepThemOn() throws {
        let options = try #require(Options.decodingWithDefaults(from: Data(#"{"pdfSize": 14}"#.utf8)))
        #expect(options.uniqueBeginning.enabled && options.uniqueEnding.enabled)
        #expect(options.uniqueBeginning.underline && options.uniqueBeginning.shownMarker == "/")
    }
}

@Suite("Automatic comparing")
@MainActor
struct AutoCompareTests {
    let name = "VerseComparerTests-\(UUID().uuidString)"

    func model() async throws -> (AppModel, UserDefaults) {
        let defaults = try #require(UserDefaults(suiteName: name))
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        return (model, defaults)
    }

    @Test func offByDefaultSoEditsWaitForCompare() async throws {
        let (model, _) = try await model()
        defer { forgetDefaults(name) }
        #expect(!model.autoCompare)
        model.input = "Ps 23"
        await model.finishPendingWork()
        #expect(model.comparison == nil, "nothing is compared until asked")
        #expect(!model.ready)
    }

    /// Without automatic comparing, an edit leaves the last comparison's preview up (settings still
    /// update it) until the list is compared again; exporting waits for that compare.
    @Test func editsKeepTheLastPreviewUntilCompared() async throws {
        let (model, _) = try await model()
        defer { forgetDefaults(name) }
        model.input = "Ps 23"
        model.compare()
        await model.finishPendingWork()
        #expect(model.html.contains("Psalm 23:1"))

        model.input += "\nJn 3:16"
        await model.finishPendingWork()
        #expect(model.showsComparison && !model.ready)
        #expect(model.html.contains("Psalm 23:1") && !model.html.contains("John 3:16"), "the preview isn't updated by the edit")

        model.options.numberVerses = true
        await model.finishPendingWork()
        #expect(model.html.contains("1. ") && !model.html.contains("John 3:16"), "settings still apply to the last comparison")

        model.compare()
        await model.finishPendingWork()
        #expect(model.html.contains("John 3:16") && model.ready)

        // With automatic comparing on, an edit hides the preview while the new list is compared.
        model.autoCompare = true
        model.input += "\nGen 1:1"
        #expect(!model.showsComparison)
        await model.finishPendingWork()
        #expect(model.html.contains("Genesis 1:1"))
    }

    @Test func restoringTheLastComparedListUndoesEdits() async throws {
        let (model, _) = try await model()
        defer { forgetDefaults(name) }
        #expect(!model.canRestoreComparedList, "nothing compared yet")
        model.input = "Ps 23"
        model.compare()
        await model.finishPendingWork()
        #expect(!model.canRestoreComparedList, "the list matches the comparison")

        model.input = "Jn 3:16\nGen 1:1"
        #expect(model.canRestoreComparedList && !model.ready)
        model.restoreComparedList()
        #expect(model.input == "Ps 23")
        #expect(model.ready && !model.canRestoreComparedList)
        await model.finishPendingWork()
        #expect(model.html.contains("Psalm 23:1"))
    }

    /// The window compares the saved list once at launch, even with automatic comparing off.
    @Test func savedListIsComparedAtLaunch() async throws {
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        defaults.set("Ps 23", forKey: AppModel.Key.input)
        let model = AppModel(defaults: defaults, comparesAtLaunch: true)
        await model.finishPendingWork()
        #expect(!model.autoCompare)
        #expect(model.ready && model.comparison?.verses.count == 6)
        #expect(model.html.contains("Psalm 23:1"))

        // Only at launch: later edits still wait for Compare.
        model.input = "Jn 3:16"
        await model.finishPendingWork()
        #expect(!model.ready && model.comparedInput == "Ps 23")
    }

    @Test func listIsCheckedWhileTyping() async throws {
        let (model, _) = try await model()
        defer { forgetDefaults(name) }
        model.input = "Ps 23\nJn 3:16; Jn 3:16\nJhnn 3:16\nRom 99:1"
        await model.finishListCheck()
        let check = try #require(model.listCheck)
        #expect(check.references == 5)
        #expect(check.verses == 7 && check.duplicates == 1)
        #expect(check.errors.count == 2)
        #expect(check.errors[0].hasPrefix("Line 3:") && check.errors[1].hasPrefix("Line 4:"))
        #expect(model.comparison == nil, "checking isn't comparing")

        model.input = "Ps 23"
        await model.finishListCheck()
        #expect(model.listCheck == AppModel.ListCheck(references: 1, verses: 6, duplicates: 0, errors: []))
    }

    @Test func comparesByItselfOnceTurnedOn() async throws {
        let (model, _) = try await model()
        defer { forgetDefaults(name) }
        model.autoCompare = true
        model.input = "Ps 23"
        await model.finishPendingWork()
        #expect(model.comparison?.verses.count == 6)
        #expect(model.ready)

        model.input += "\nJn 3:16"
        #expect(!model.ready)
        await model.finishPendingWork()
        #expect(model.comparison?.verses.count == 7)
        #expect(model.ready)
    }

    /// Turning it on with an uncompared list compares that list straight away.
    @Test func turningItOnComparesPendingEdits() async throws {
        let (model, _) = try await model()
        defer { forgetDefaults(name) }
        model.input = "Ps 23"
        model.autoCompare = true
        await model.finishPendingWork()
        #expect(model.comparison?.verses.count == 6)
    }

    @Test func rapidEditsCompareOnlyTheFinalList() async throws {
        let (model, _) = try await model()
        defer { forgetDefaults(name) }
        model.autoCompare = true
        for partial in ["P", "Ps", "Ps 2", "Ps 23"] { model.input = partial }
        await model.finishPendingWork()
        #expect(model.error.isEmpty, "half-typed references never got compared")
        #expect(model.comparedInput == "Ps 23")
    }

    @Test func rememberedAndRestoredToOff() async throws {
        let (model, defaults) = try await model()
        defer { forgetDefaults(name) }
        model.autoCompare = true
        let relaunched = AppModel(defaults: defaults)
        #expect(relaunched.autoCompare)
        relaunched.restoreDefaults()
        #expect(!relaunched.autoCompare)
        #expect(!AppModel(defaults: defaults).autoCompare)
    }
}

@Suite("Comparing phrases")
struct PhraseComparisonTests {
    /// Verses 1 and 2 share "In the beginning"; verses 1 and 3 share "the Word".
    static let verses = [
        Verse(book: "Test", chapter: 1, number: 1, text: "In the beginning was the Word."),
        Verse(book: "Test", chapter: 1, number: 2, text: "In the beginning God created."),
        Verse(book: "Test", chapter: 1, number: 3, text: "The Word was God."),
    ]

    @Test func wordModeHasNoPhraseMarks() {
        #expect(Comparison(Self.verses).phraseMarks.isEmpty)
    }

    @Test func longestSharedPhrasesNeedNoLength() {
        let comparison = Comparison(Self.verses, unit: .longestPhrases())
        let marks = comparison.phraseMarks[0]
        #expect(marks.map(\.count) == [2, 2, 2, 1, 2, 2])
        #expect(marks[0].others == [1], "“In the beginning” is shared with verse 2")
        #expect(marks[5].others == [2], "“the Word” is shared with verse 3")
        #expect(comparison.phraseMarks[2].map(\.count) == [2, 2, 1, 1])
    }

    /// The longest run wins over a shorter one inside it: "in the beginning" (3 verses share "in the",
    /// but only 2 continue with "beginning").
    @Test func longestRunIsCountedExactly() {
        let comparison = Comparison([
            Verse(book: "Test", chapter: 1, number: 1, text: "In the beginning was light."),
            Verse(book: "Test", chapter: 1, number: 2, text: "In the beginning God."),
            Verse(book: "Test", chapter: 1, number: 3, text: "In the end."),
        ], unit: .longestPhrases())
        #expect(comparison.phraseMarks[0].prefix(3).map(\.count) == [2, 2, 2])
        #expect(comparison.phraseMarks[2].prefix(2).map(\.count) == [3, 3], "verse 3 only shares “in the”, with both others")
        #expect(comparison.phraseMarks[2][0].others == [0, 1])
    }

    @Test func sharedRunsAreColoredWithOneReferenceAndMarker() {
        var options = Options.phrasesInText
        options.phraseMarking.countMarkers = true
        let documents = Documents(comparison: Comparison(Self.verses, unit: .longestPhrases()), options: options)
        let runs = documents.verse(0)
        let words = runs.filter { !$0.subscripted && !$0.superscripted && $0.text.rangeOfCharacter(from: .letters) != nil }
        #expect(words.map(\.color) == [.phraseTwice, .phraseTwice, .phraseTwice, .black, .phraseTwice, .phraseTwice], "unshared words aren't colored")
        #expect(runs.compactMap(\.target) == [1, 2], "one reference after each run")
        #expect(runs.filter(\.superscripted).map(\.text) == ["2", "2"], "one marker after each run; unshared text is unmarked")
        #expect(documents.legend().first?.text == "Shared phrases: ")
        #expect(!documents.legend().contains { $0.text == "once" }, "no color for unshared phrases")
    }
}

extension PhraseComparisonTests {
    /// "Alpha beta" in `count` verses, each followed by a word of its own.
    static func repeated(_ count: Int) -> Comparison {
        Comparison((1...count).map { Verse(book: "Test", chapter: 1, number: $0, text: "Alpha beta own\($0).") }, unit: .longestPhrases())
    }

    @Test func phrasesUsedFourTimesAreColoredWithReferences() {
        var options = Options.phrasesInText
        options.phraseMarking.countMarkers = true
        let documents = Documents(comparison: Self.repeated(4), options: options)
        let runs = documents.verse(0)
        #expect(runs.first { $0.text == "Alpha" }?.color == .phraseFourTimes)
        #expect(runs.filter(\.superscripted).map(\.text) == ["4"])
        #expect(runs.compactMap(\.target) == [1, 2, 3])
        #expect(documents.legend().contains { $0.text == "four times" })
    }

    @Test func phraseColoringStopsAtFive() {
        var options = Options.phrasesInText
        options.phraseMarking.countMarkers = true
        let runs = Documents(comparison: Self.repeated(5), options: options).verse(0)
        #expect(runs.first { $0.text == "Alpha" }?.color == .black)
        #expect(!runs.contains { $0.superscripted })
        #expect(runs.compactMap(\.target).isEmpty)
    }

    /// Word comparisons still stop at four.
    @Test func wordsUsedFourTimesStayBlack() {
        let comparison = Comparison((1...4).map { Verse(book: "Test", chapter: 1, number: $0, text: "Alpha own\($0).") })
        #expect(Documents(comparison: comparison, options: Options()).verse(0).first { $0.text == "Alpha" }?.color == .black)
    }
}

@Suite("Switching single colors off")
struct ColorToggleTests {
    /// "alpha" once, "beta" twice, "gamma" three times.
    static let comparison = Comparison([
        Verse(book: "Test", chapter: 1, number: 1, text: "Alpha beta gamma."),
        Verse(book: "Test", chapter: 1, number: 2, text: "Beta gamma one."),
        Verse(book: "Test", chapter: 1, number: 3, text: "Gamma two three."),
    ])

    func colors(_ configure: (inout Options) -> Void) -> [RunColor?] {
        var options = Options()
        configure(&options)
        let runs = Documents(comparison: Self.comparison, options: options).verse(0)
        return ["Alpha", "beta", "gamma"].map { word in runs.first { $0.text == word }?.color }
    }

    @Test func allColorsAreOnByDefault() {
        #expect(colors { _ in } == [.blue, .green, .red])
    }

    @Test func eachColorCanBeSwitchedOffAlone() {
        #expect(colors { $0.colorOnce = false } == [.black, .green, .red])
        #expect(colors { $0.colorTwice = false } == [.blue, .black, .red])
        #expect(colors { $0.colorThreeTimes = false } == [.blue, .green, .black])
    }

    @Test func markersAndReferencesStayWhenAColorIsOff() {
        var options = Options()
        options.countMarkers = true; options.colorTwice = false; options.referencesOnlyForColoredWords = false
        let documents = Documents(comparison: Self.comparison, options: options)
        let runs = documents.verse(0)
        #expect(runs.contains { $0.superscripted && $0.text == "2" })
        #expect(runs.contains { $0.target == 1 }, "beta still lists the other verse")
        #expect(documents.legend().first { $0.text == "twice" }?.color == .black)
    }

    @Test func referencesFollowTheColorsByDefault() {
        var options = Options()
        options.colorTwice = false
        let runs = Documents(comparison: Self.comparison, options: options).verse(0)
        // "beta" (twice) loses its reference; "gamma" (three times) keeps its two.
        #expect(runs.compactMap(\.target) == [1, 2])
        options.colorOnce = false; options.colorThreeTimes = false
        #expect(Documents(comparison: Self.comparison, options: options).verse(0).allSatisfy { $0.target == nil }, "no colors, no references")
    }

    @Test func fourTimesPhraseColorCanBeSwitchedOff() {
        var options = Options()
        options.phraseMarking.colorFourTimes = false
        let runs = Documents(comparison: PhraseComparisonTests.repeated(4), options: options).verse(0)
        #expect(runs.first { $0.text == "Alpha" }?.color == .black && runs.first { $0.text == "Alpha" }?.background == nil)
    }

    @Test func settingsSavedBeforeTheTogglesKeepEveryColorOn() throws {
        let options = try #require(Options.decodingWithDefaults(from: Data(#"{"pdfSize": 14}"#.utf8)))
        #expect(options.colorOnce && options.colorTwice && options.colorThreeTimes && options.phraseMarking.colorFourTimes)
        #expect(options.referencesOnlyForColoredWords)
    }
}

@Suite("Phrase colors fall back when one is switched off")
struct PhraseColorFallbackTests {
    func colors(_ comparison: Comparison, verse: Int, _ words: [String], _ configure: (inout Options) -> Void = { _ in }) -> [RunColor?] {
        var options = Options.phrasesInText
        configure(&options)
        let runs = Documents(comparison: comparison, options: options).verse(verse)
        return words.map { word in runs.first { $0.text == word }?.color }
    }

    /// The whole phrase occurs twice; "the LORD" also occurs in a third verse.
    static let longest = Comparison([
        Verse(book: "Test", chapter: 1, number: 1, text: "And the LORD said."),
        Verse(book: "Test", chapter: 1, number: 2, text: "And the LORD said."),
        Verse(book: "Test", chapter: 1, number: 3, text: "Praise the LORD."),
    ], unit: .longestPhrases())

    @Test func longestPhrasesFallBackToAShorterColoredRun() {
        #expect(colors(Self.longest, verse: 0, ["And", "the", "LORD", "said"]) == [.phraseTwice, .phraseTwice, .phraseTwice, .phraseTwice], "the longest run wins when its color is on")
        #expect(colors(Self.longest, verse: 0, ["And", "the", "LORD", "said"]) { $0.phraseMarking.colorTwice = false } == [.black, .phraseThreeTimes, .phraseThreeTimes, .black],
                "with twice off, “the LORD” shows as its three-times run")
    }

    @Test func noColorOnMeansBlack() {
        #expect(colors(Self.longest, verse: 0, ["And", "the", "LORD", "said"]) { $0.phraseMarking.colorTwice = false; $0.phraseMarking.colorThreeTimes = false } == [.black, .black, .black, .black])
    }
}

@Suite("Marking words and shared phrases in the app")
@MainActor
struct CompareByAppTests {
    @Test func markingPhrasesRecomparesAndIsRemembered() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        #expect(model.options.markWords && !model.markPhrases, "words only by default")
        model.input = "Gen 1:1\nJn 1:1"
        model.compare()
        await model.finishPendingWork()
        #expect(model.comparison?.unit == .words)

        model.markPhrases = true
        #expect(!model.ready, "waits for the phrase comparison")
        await model.finishPendingWork()
        #expect(model.comparison?.unit == .longestPhrases())
        #expect(model.status.contains("longest shared phrases"))
        // Genesis 1:1 and John 1:1 both start "In the beginning".
        #expect(model.comparison?.phraseMarks[0].prefix(3).map(\.count) == [2, 2, 2])
        #expect(model.ready && model.options.markWords, "words stay marked too")

        let relaunched = AppModel(defaults: defaults)
        #expect(relaunched.markPhrases)
        relaunched.restoreDefaults()
        #expect(!relaunched.markPhrases)
    }
}

@Suite("Highlighting instead of coloring")
struct HighlightStyleTests {
    static var highlighted: Options {
        var options = Options()
        options.colorStyle = .highlight
        return options
    }
    static let comparison = ColorToggleTests.comparison

    @Test func textColorIsTheDefault() {
        #expect(Options().colorStyle == .text)
        let html = String(decoding: Documents(comparison: Self.comparison, options: Options()).html(), as: UTF8.self)
        #expect(!html.contains("background-color"))
    }

    @Test func htmlHighlightsBehindBlackText() {
        let html = String(decoding: Documents(comparison: Self.comparison, options: Self.highlighted).html(), as: UTF8.self)
        #expect(html.contains("color:#000000;background-color:#a6d3ff\"><u>Alpha"), "once: blue highlight, black text (underlined: it begins the verse)")
        #expect(html.contains("background-color:#b6eba5\">beta"), "twice: green highlight")
        #expect(html.contains("background-color:#ffb3cb\">gamma"), "three times: pink highlight")
    }

    @Test func rtfAndStyledTextHighlight() {
        let documents = Documents(comparison: Self.comparison, options: Self.highlighted)
        let rtf = String(decoding: documents.rtf(), as: UTF8.self)
        #expect(rtf.contains("\\red166\\green211\\blue255;"), "the highlight is in the color table")
        #expect(rtf.contains("\\chcbpat") && rtf.contains("\\cb"))
        let text = documents.attributed(documents.verse(0), size: 12)
        let range = (text.string as NSString).range(of: "Alpha")
        #expect(text.attribute(.backgroundColor, at: range.location, effectiveRange: nil) != nil)
        #expect((text.attribute(.foregroundColor, at: range.location, effectiveRange: nil) as? NSColor) == .black)
    }

    @Test func switchedOffColorsAreNotHighlighted() {
        var options = Self.highlighted
        options.colorTwice = false
        let html = String(decoding: Documents(comparison: Self.comparison, options: options).html(), as: UTF8.self)
        #expect(!html.contains("#b6eba5"))
    }

    /// The PDF fills highlights in itself; count pixels of the "once" highlight on the page.
    @Test func pdfDrawsTheHighlight() throws {
        func highlightPixels(_ options: Options) throws -> Int {
            var options = options
            options.customPage = true; options.width = 5; options.height = 3
            let document = try #require(PDFDocument(data: try Documents(comparison: Self.comparison, options: options).pdf().data))
            let page = try #require(document.page(at: 0))
            let bounds = page.bounds(for: .mediaBox)
            let (width, height) = (Int(bounds.width), Int(bounds.height))
            let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                                 space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            page.draw(with: .mediaBox, to: context)
            let bytes = UnsafeBufferPointer(start: try #require(context.data).assumingMemoryBound(to: UInt8.self), count: width * height * 4)
            return stride(from: 0, to: bytes.count, by: 4).count { abs(Int(bytes[$0]) - 166) < 25 && abs(Int(bytes[$0 + 1]) - 211) < 25 && bytes[$0 + 2] > 230 }
        }
        // Anti-aliased blue text edges can match a few pixels; highlights fill whole bands.
        let highlighted = try highlightPixels(Self.highlighted), colored = try highlightPixels(Options())
        #expect(highlighted > 200 && highlighted > colored * 10, "highlighted: \(highlighted), colored text: \(colored)")
    }

    /// In phrase mode the spaces inside a shared phrase are highlighted with it.
    @Test func phraseHighlightsCoverTheSpacesBetweenWords() {
        let comparison = Comparison(PhraseComparisonTests.verses, unit: .longestPhrases())
        var phrasesOnly = Options()
        phrasesOnly.markWords = false
        let highlighted = Documents(comparison: comparison, options: phrasesOnly).verse(0)
        let betweenInAndThe = highlighted.firstIndex { $0.text == "In" }.map { highlighted[$0 + 1] }
        #expect(betweenInAndThe?.text == " " && betweenInAndThe?.background == .phraseTwice, "phrases highlight by default")
        let colored = Documents(comparison: comparison, options: .phrasesInText).verse(0)
        #expect(colored.firstIndex { $0.text == "In" }.map { colored[$0 + 1].background } == .some(nil), "text-color mode leaves spaces alone")
    }

    @Test func oneOpacityCoversEveryHighlightByDefault() {
        var options = Self.highlighted
        #expect(!options.separateHighlightOpacities)
        options.highlightOpacity = 0.5
        options.highlightTwiceOpacity = 0.9   // ignored until separate opacities are on
        let html = String(decoding: Documents(comparison: Self.comparison, options: options).html(), as: UTF8.self)
        #expect(html.contains("rgba(166,211,255,0.50)") && html.contains("rgba(182,235,165,0.50)") && html.contains("rgba(255,179,203,0.50)"))
    }

    @Test func highlightOpacityAppliesToEachColor() {
        var options = Self.highlighted
        options.separateHighlightOpacities = true
        options.highlightTwiceOpacity = 0.5
        let documents = Documents(comparison: Self.comparison, options: options)
        let html = String(decoding: documents.html(), as: UTF8.self)
        #expect(html.contains("background-color:rgba(182,235,165,0.50)\">beta"), "twice at half strength")
        #expect(html.contains("background-color:#a6d3ff"), "once stays solid")
        // RTF can't store transparency, so it gets the color blended with white: 182 → 218.5, 235 → 245, 165 → 210.
        let rtf = String(decoding: documents.rtf(), as: UTF8.self)
        #expect(rtf.contains("\\red219\\green245\\blue210;") || rtf.contains("\\red218\\green245\\blue210;"))
        let text = documents.attributed(documents.verse(0), size: 12)
        let beta = (text.string as NSString).range(of: "beta")
        let background = text.attribute(.backgroundColor, at: beta.location, effectiveRange: nil) as? NSColor
        #expect(abs((background?.alphaComponent ?? 0) - 0.5) < 0.01)
    }

    @Test func outOfRangeOpacityIsClamped() {
        var options = Self.highlighted
        options.highlightOpacity = -3
        let html = String(decoding: Documents(comparison: Self.comparison, options: options).html(), as: UTF8.self)
        #expect(html.contains("rgba(166,211,255,0.10)"))
    }

    @Test func settingsSavedBeforeHighlightingKeepTextColor() throws {
        let options = try #require(Options.decodingWithDefaults(from: Data(#"{"pdfSize": 14}"#.utf8)))
        #expect(options.colorStyle == .text)
        #expect(options.highlightOpacity == 1 && !options.separateHighlightOpacities)
    }
}

@Suite("Word lists")
struct WordListTests {
    static let comparison = Comparison([
        Verse(book: "John", chapter: 3, number: 16, text: "For God so loved the world, that he gave."),
        Verse(book: "John", chapter: 3, number: 17, text: "For God sent not his Son."),
    ])
    static let yellow = NSColor(srgbRed: 1, green: 236/255, blue: 105/255, alpha: 1)
    static let aqua = NSColor(srgbRed: 140/255, green: 226/255, blue: 222/255, alpha: 1)

    func options(_ lists: [WordList]) -> Options {
        var options = Options()
        options.wordLists = lists
        return options
    }

    @Test func entriesComeFromLinesCommasAndTabs() {
        #expect(WordList.entries(from: "God\nloved, world;\tSon\n\n  \ngod\nThe World") == ["God", "loved", "world", "Son", "The World"],
                "blank and repeated entries (ignoring case) are dropped")
        let keys = WordList(name: "x", entries: ["God’s", "the world", "LORD,"], color: .yellow).keys
        #expect(keys.words == ["god's", "lord"])
        #expect(keys.phrases == [["the", "world"]])
    }

    @Test func firstListWinsAndPhrasesCoverTheirSpaces() {
        let first = WordList(name: "First", entries: ["God", "the world"], color: Self.yellow)
        let second = WordList(name: "Second", entries: ["loved", "God"], color: Self.aqua)
        let documents = Documents(comparison: Self.comparison, options: options([first, second]))
        let marks = documents.listMarks(Self.comparison.verses[0])
        // For God so loved the world that he gave
        #expect(marks.lists == [nil, 0, nil, 1, 0, 0, nil, nil, nil])
        #expect(marks.continues == [false, false, false, false, false, true, false, false, false])
        let runs = documents.verse(0)
        #expect(runs.first { $0.text == "God" }?.list == 0)
        #expect(runs.first { $0.text == "loved" }?.list == 1)
        #expect(runs.contains { $0.text == " " && $0.list == 0 }, "the space inside “the world” is highlighted")
    }

    @Test func disabledAndEmptyListsHighlightNothing() {
        var list = WordList(name: "Off", entries: ["God"], color: Self.yellow)
        list.enabled = false
        #expect(Documents(comparison: Self.comparison, options: options([list])).verse(0).allSatisfy { $0.list == nil })
        let empty = WordList(name: "Empty", entries: [], color: Self.yellow)
        #expect(Documents(comparison: Self.comparison, options: options([empty])).verse(0).allSatisfy { $0.list == nil })
    }

    @Test func everyFormatHighlightsListedWords() {
        var list = WordList(name: "Names", entries: ["God"], color: Self.yellow)
        list.opacity = 0.5
        let documents = Documents(comparison: Self.comparison, options: options([list]))
        let html = String(decoding: documents.html(), as: UTF8.self)
        #expect(html.contains("background-color:rgba(255,236,105,0.50)\"><u>God"), "half-strength yellow (underlined: part of the unique beginning)")
        let rtf = String(decoding: documents.rtf(), as: UTF8.self)
        #expect(rtf.contains("\\red255\\green246\\blue180;"), "RTF gets the color blended with white")
        let text = documents.attributed(documents.verse(0), size: 12)
        let god = (text.string as NSString).range(of: "God")
        #expect(text.attribute(.backgroundColor, at: god.location, effectiveRange: nil) != nil)
    }

    /// In highlight mode a word can only have one background; the list's wins over the count's.
    @Test func listHighlightWinsOverCountHighlight() {
        var options = options([WordList(name: "Names", entries: ["God"], color: Self.yellow)])
        options.colorStyle = .highlight
        let html = String(decoding: Documents(comparison: Self.comparison, options: options).html(), as: UTF8.self)
        #expect(html.contains("background-color:#ffec69\"><u>God"))
        #expect(!html.contains("#b6eba5\"><u>God"), "not the twice highlight")
    }

    @Test func flashcardWordsAreHighlightedToo() throws {
        var options = options([WordList(name: "Names", entries: ["God"], color: Self.yellow)])
        options.cardFrontContent = .words
        options.cardWordCounts = CardWordCounts(2)
        let documents = Documents(comparison: Self.comparison, options: options)
        let god = try #require(documents.flashcards.first { $0.focusWord?.key == "god" })
        let card = documents.card(.words, flashcard: god)
        #expect(card.first { $0.text == "God" }?.list == 0)
    }

    @Test func settingsSavedBeforeWordListsHaveNone() throws {
        let options = try #require(Options.decodingWithDefaults(from: Data(#"{"pdfSize": 14}"#.utf8)))
        #expect(options.wordLists.isEmpty)
    }
}

@Suite("Word lists in the app")
@MainActor
struct WordListAppTests {
    /// Word lists are saved on their own, so the other settings stay small.
    @Test func listsAreSavedApartFromSettings() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults, bibleFolder: nil, preloadsWordLists: true)
        model.options.pdfSize = 15
        #expect(model.options.wordLists.count == WordList.builtInNames.count)
        // Settings are saved shortly after the last change; wait for it (longer when the machine is busy).
        for _ in 0..<100 where (defaults.data(forKey: AppModel.Key.options).flatMap(Options.decodingWithDefaults)?.pdfSize ?? 0) != 15 {
            try await Task.sleep(for: .milliseconds(100))
        }
        let settings = try #require(defaults.data(forKey: AppModel.Key.options))
        #expect(settings.count < 20_000, "settings without the lists: \(settings.count) bytes")
        #expect(try #require(defaults.data(forKey: AppModel.Key.wordLists)).count > 100_000)
        let reloaded = AppModel(defaults: defaults, bibleFolder: nil)
        #expect(reloaded.options.wordLists.count == WordList.builtInNames.count && reloaded.options.pdfSize == 15)
    }

    @Test func loadingFilesAddsListsInTurningColors() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults, bibleFolder: nil)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("WordLists-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let names = folder.appendingPathComponent("Names of God.txt"), places = folder.appendingPathComponent("Places.txt")
        try Data("God\nLORD\nHoly Spirit\n".utf8).write(to: names)
        try Data("Jerusalem, Bethlehem".utf8).write(to: places)

        model.addWordList(from: names)
        model.addWordList(from: places)
        #expect(model.options.wordLists.map(\.name) == ["Names of God", "Places"])
        #expect(model.options.wordLists[0].entries == ["God", "LORD", "Holy Spirit"])
        #expect(model.options.wordLists[0].color != model.options.wordLists[1].color, "each list gets its own color")

        let blank = folder.appendingPathComponent("Blank.txt")
        try Data(" \n,,\n".utf8).write(to: blank)
        model.addWordList(from: blank)
        #expect(model.options.wordLists.count == 2)
        #expect(model.error.contains("no words"))

        // Restore Default Settings keeps the lists: they're content, like the verse list.
        model.options.countMarkers = true
        model.restoreDefaults()
        #expect(!model.options.countMarkers)
        #expect(model.options.wordLists.count == 2)

        model.removeWordList(model.options.wordLists[0].id)
        #expect(model.options.wordLists.map(\.name) == ["Places"])
    }

    @Test func manyListsAreAllowed() {
        let model = AppModel(defaults: UserDefaults(suiteName: "VerseComparerTests-\(UUID().uuidString)")!, bibleFolder: nil)
        for i in 1...20 { model.addWordList(named: "List \(i)", entries: ["word\(i)"]) }
        #expect(model.options.wordLists.count == 20)
        #expect(model.options.wordLists[0].color == model.options.wordLists[WordList.defaultColors.count].color, "colors cycle")
    }
}

@Suite("Built-in word lists and shared colors")
@MainActor
struct BuiltInWordListTests {
    func freshModel(preloading: Bool = false) throws -> (AppModel, UserDefaults, String) {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        return (AppModel(defaults: defaults, bibleFolder: nil, preloadsWordLists: preloading), defaults, name)
    }

    @Test func builtInListsShipWithTheApp() throws {
        for name in WordList.builtInNames {
            let list = try #require(WordList.builtInList(name, color: .yellow), "\(name) is bundled")
            #expect(list.entries.count > 50, "\(name): \(list.entries.count) entries")
            #expect(!list.enabled, "built-in lists start switched off")
        }
        func contains(_ list: String, _ word: String) throws -> Bool {
            try #require(WordList.builtInList(list, color: .yellow)).keys.words.contains(word)
        }
        #expect(try contains("Place Names", "jerusalem") && contains("Place Names", "egypt"))
        #expect(try contains("Names of People", "moses") && contains("Names of People", "abraham"))
        #expect(try contains("Names of Things", "baal") && contains("Names of Things", "amen"))
        #expect(try contains("Proper Nouns", "moses") && contains("Proper Nouns", "jerusalem"))
        #expect(try contains("Nouns", "abomination") && !contains("Nouns", "abideth"))
        #expect(try contains("Verbs", "abideth"))
    }

    @Test func builtInListsArePreloadedOnceAndCanBeRestored() async throws {
        let (model, defaults, name) = try freshModel(preloading: true)
        defer { forgetDefaults(name) }
        #expect(model.options.wordLists.compactMap(\.builtIn) == WordList.builtInNames)
        #expect(!model.missingBuiltInWordLists)
        model.removeWordList(model.options.wordLists[1].id)
        #expect(model.missingBuiltInWordLists)
        // Saved and relaunched: the removed list stays removed, rather than being preloaded again.
        await model.finishPendingWork()
        let relaunched = AppModel(defaults: defaults, bibleFolder: nil, preloadsWordLists: true)
        #expect(relaunched.options.wordLists.count == WordList.builtInNames.count - 1)
        // The add button brings back only the missing one.
        model.addBuiltInWordLists()
        #expect(model.options.wordLists.count == WordList.builtInNames.count)
    }

    @Test func listsCanShareOneColor() throws {
        let (model, _, name) = try freshModel()
        defer { forgetDefaults(name) }
        model.addWordList(named: "A", entries: ["God"])
        model.addWordList(named: "B", entries: ["world"])
        model.addWordList(named: "C", entries: ["loved"])
        let (a, b, c) = (model.options.wordLists[0].id, model.options.wordLists[1].id, model.options.wordLists[2].id)

        model.shareColor(of: b, with: a)
        #expect(model.options.highlightColor(ofList: 1).color == model.options.wordLists[0].color)
        model.options.wordLists[0].color = .systemPink
        #expect(model.options.highlightColor(ofList: 1).color == .systemPink, "changing the shared color recolors both")

        // Linking a list that others follow moves its followers along, so links never chain.
        model.shareColor(of: a, with: c)
        #expect(model.options.wordLists[0].sharesColorWith == c && model.options.wordLists[1].sharesColorWith == c)

        model.useOwnColor(b)
        #expect(model.options.wordLists[1].sharesColorWith == nil)
        #expect(model.options.wordLists[1].color == model.options.wordLists[2].color, "it starts from the shared color")

        // Removing the list others follow leaves them its color.
        let cColor = model.options.wordLists[2].color
        model.removeWordList(c)
        #expect(model.options.wordLists[0].sharesColorWith == nil && model.options.wordLists[0].color == cColor)
    }

    @Test func sharedColorsRenderInEveryList() {
        var options = Options()
        var a = WordList(name: "A", entries: ["God"], color: NSColor(srgbRed: 1, green: 236/255, blue: 105/255, alpha: 1))
        var b = WordList(name: "B", entries: ["world"], color: .systemBlue)
        a.id = UUID(); b.sharesColorWith = a.id
        options.wordLists = [a, b]
        let html = String(decoding: Documents(comparison: WordListTests.comparison, options: options).html(), as: UTF8.self)
        #expect(html.components(separatedBy: "background-color:#ffec69").count - 1 >= 3, "God twice and world, all in A's yellow")
    }

    @Test func severalFilesCanLoadIntoOneColor() throws {
        let (model, _, name) = try freshModel()
        defer { forgetDefaults(name) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("OneColor-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let urls = try ["Kings", "Prophets", "Priests"].map { title -> URL in
            let url = folder.appendingPathComponent(title + ".txt")
            try Data("\(title)\n".utf8).write(to: url)
            return url
        }
        model.addWordLists(from: urls, sharingOneColor: true)
        let lists = model.options.wordLists
        #expect(lists.map(\.name) == ["Kings", "Prophets", "Priests"])
        #expect(lists[0].sharesColorWith == nil && lists[1].sharesColorWith == lists[0].id && lists[2].sharesColorWith == lists[0].id)
    }
}

@Suite("Phrase concordance")
struct PhraseConcordanceTests {
    static let verses = [
        Verse(book: "Test", chapter: 1, number: 1, text: "In the beginning God created."),
        Verse(book: "Test", chapter: 1, number: 2, text: "In the beginning was the Word."),
        Verse(book: "Test", chapter: 1, number: 3, text: "So God created man."),
    ]

    @Test func wordComparisonsKeepAWordConcordance() {
        let concordance = Concordance(Comparison(Self.verses))
        #expect(!concordance.phrases)
        #expect(concordance.entries.contains { $0.word == "beginning" })
    }

    @Test func longestSharedPhrasesListEachLongestRun() {
        let concordance = Concordance(Comparison(Self.verses, unit: .longestPhrases()))
        #expect(concordance.entries.map(\.word) == ["God created", "in the beginning"])
        #expect(concordance.entries.first { $0.word == "in the beginning" }?.verses.map(\.verse) == [0, 1])
    }

    @Test func phraseConcordanceExportsSayPhrases() {
        var options = Options()
        options.concordanceOfPhrases = true
        let documents = Documents(comparison: Comparison(Self.verses, unit: .longestPhrases()), options: options)
        let html = String(decoding: documents.concordanceHTML(), as: UTF8.self)
        #expect(html.contains("<h1>Phrase Index</h1>"))
        #expect(html.contains("in the beginning</strong>"))
        #expect(html.contains("background-color:#b6eba5"), "shared twice: the twice highlight")
        let csv = String(decoding: documents.concordanceCSV(), as: UTF8.self)
        #expect(csv.hasPrefix("\u{FEFF}Phrase,Occurrences,Verses,References"))
        #expect(csv.contains("in the beginning,2,2,Test 1:1; Test 1:2"))
        #expect(documents.concordanceAttributed().string.hasPrefix("Phrase Index"))
        #expect(Concordance(documents.comparison).summary.hasPrefix("2 phrases · 4 occurrences"))
    }
}

@Suite("Minimum length for longest shared phrases")
struct LongestPhraseMinimumTests {
    @Test func shorterSharedRunsAreIgnored() {
        let verses = PhraseColorFallbackTests.longest.verses.map(\.verse)
        // "And the LORD said" (4 words, twice) and "the LORD" (2 words, three times).
        let atLeastTwo = Comparison(verses, unit: .longestPhrases(minimum: 2))
        #expect(atLeastTwo.phraseMarks[2].map(\.count) == [1, 3, 3], "“the LORD” counts with the default minimum")
        let atLeastThree = Comparison(verses, unit: .longestPhrases(minimum: 3))
        #expect(atLeastThree.phraseMarks[0].map(\.count) == [2, 2, 2, 2], "the four-word phrase still counts")
        #expect(atLeastThree.phraseMarks[2].allSatisfy { $0 == .unshared }, "“the LORD” is too short to count")
        // With "the LORD" ignored there's no shorter phrase to fall back on.
        var options = Options.phrasesInText
        options.phraseMarking.colorTwice = false
        #expect(Documents(comparison: atLeastThree, options: options).verse(0).filter { $0.text == "LORD" }.allSatisfy { $0.color == .black })
        let atLeastFive = Comparison(verses, unit: .longestPhrases(minimum: 5))
        #expect(atLeastFive.phraseMarks.allSatisfy { $0.allSatisfy { $0 == .unshared } })
    }

    @Test func theConcordanceUsesTheMinimumToo() {
        let concordance = Concordance(Comparison(PhraseConcordanceTests.verses, unit: .longestPhrases(minimum: 3)))
        #expect(concordance.entries.map(\.word) == ["in the beginning"], "“God created” is only two words")
    }
}

@Suite("Minimum length in the app")
@MainActor
struct LongestPhraseMinimumAppTests {
    @Test func changingTheMinimumRecomparesAndIsRemembered() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        #expect(model.longestPhraseMinimum == 2)
        model.input = "Gen 1:1\nJn 1:1"
        model.markPhrases = true
        model.compare()
        await model.finishPendingWork()
        #expect(model.comparison?.unit == .longestPhrases(minimum: 2))

        model.longestPhraseMinimum = 4
        #expect(!model.ready)
        await model.finishPendingWork()
        #expect(model.comparison?.unit == .longestPhrases(minimum: 4))
        #expect(model.status.contains("4+ words"))
        model.longestPhraseMinimum = 100
        #expect(model.longestPhraseMinimum == ComparisonUnit.phraseLengths.upperBound)

        model.longestPhraseMinimum = 5
        let relaunched = AppModel(defaults: defaults)
        #expect(relaunched.longestPhraseMinimum == 5)
        relaunched.restoreDefaults()
        #expect(relaunched.longestPhraseMinimum == 2)
    }
}

@Suite("About window and bundled notes")
struct AboutTests {
    @Test func creditsAndCopyrightShipWithTheApp() throws {
        let url = try #require(Bundle.main.url(forResource: "Credits", withExtension: "rtf"), "Credits.rtf is in the app bundle")
        let credits = try NSAttributedString(url: url, options: [:], documentAttributes: nil).string
        #expect(credits.contains("King James Version") && credits.contains("MIT License"))
        let copyright = try #require(Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String)
        #expect(copyright.contains("Copyright"))
    }

    @Test func privacyManifestDeclaresNoTrackingOrCollection() throws {
        let url = try #require(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"), "the privacy manifest is in the app bundle")
        let manifest = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        #expect(manifest["NSPrivacyTracking"] as? Bool == false)
        #expect((manifest["NSPrivacyCollectedDataTypes"] as? [Any])?.isEmpty == true)
        let apis = try #require(manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        #expect(apis.contains { $0["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategoryUserDefaults" && ($0["NSPrivacyAccessedAPITypeReasons"] as? [String]) == ["CA92.1"] })
    }

    @Test func bibleFolderNoteIsCurrent() throws {
        let url = try #require(Bundle.main.resourceURL?.appendingPathComponent("Bible Books/ABOUT THESE BOOKS.txt"))
        let note = try String(contentsOf: url, encoding: .utf8)
        #expect(!note.contains(".command"), "no longer mentions the old launcher script")
        #expect(note.contains("Choose Bible Folder"))
    }
}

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

    @Test func otherFormatsSkipBuildingCards() {
        var options = Options()
        options.cardFrontContent = .words
        options.cardWordCounts = CardWordCounts(1)
        let comparison = Comparison(Self.matthew)
        let time = seconds { _ = Documents(comparison: comparison, options: options).html() }
        #expect(time < 1.0, "HTML of Matthew in \(time) s")
    }

    @Test func largePDFRenders() throws {
        let documents = Documents(comparison: Comparison(Self.matthew), options: Options())
        let time = try seconds { _ = try documents.pdf() }
        #expect(time < 3.0, "Matthew PDF in \(time) s (was 1.4 s before line drawing and width caching)")
    }

    @Test func longestSharedPhrasesOnTheGospels() {
        let time = seconds { _ = Comparison(Self.gospels, unit: .longestPhrases()) }
        #expect(time < 6.0, "\(Self.gospels.count) verses in \(time) s (was 5.3 s before the phrase tree)")
    }
}

struct PhraseFlashcardTests {
    /// "In the beginning" is shared by verses 1 and 2, "the Word" by verses 1 and 3.
    static let verses = [
        Verse(book: "Test", chapter: 1, number: 1, text: "In the beginning was the Word."),
        Verse(book: "Test", chapter: 1, number: 2, text: "In the beginning God created."),
        Verse(book: "Test", chapter: 1, number: 3, text: "The Word was God."),
        Verse(book: "Test", chapter: 1, number: 4, text: "Grace and peace be yours."),
        Verse(book: "Test", chapter: 1, number: 5, text: "Grace and peace from above."),
        Verse(book: "Test", chapter: 1, number: 6, text: "Grace and peace abound."),
    ]

    /// Options with a Shared phrases side using only the given counts.
    static func phraseOptions(front: CardContent = .sharedPhrases, back: CardContent = .verseReference, _ counts: Int...) -> Options {
        var options = Options()
        options.cardFrontContent = front
        options.cardBackContent = back
        var chosen = CardPhraseCounts(2, 3, 4, 5, 6, 7, 8)
        for choice in CardPhraseCounts.choices { chosen[keyPath: choice.path] = counts.contains(choice.count) }
        options.cardPhraseCounts = chosen
        return options
    }

    @Test func phraseOnTheFrontMakesOneCardPerPhrase() {
        let options = Self.phraseOptions(2)
        let documents = Documents(comparison: Comparison(Self.verses, unit: .longestPhrases()), options: options)

        #expect(documents.flashcards.compactMap { $0.focusPhrase?.text } == ["In the beginning", "the Word"])
        #expect(documents.flashcards.map(\.verseIndices) == [[0, 1], [0, 2]])
        #expect(documents.flashcards.map { documents.card(.sharedPhrases, flashcard: $0).map(\.text).joined() } == ["In the beginning", "the Word"])
        #expect(documents.card(.verseReference, flashcard: documents.flashcards[1]).map(\.text).joined() == "Test 1:1\nTest 1:3")
        #expect(documents.card(.sharedPhrases, flashcard: documents.flashcards[0]).first?.background == .phraseTwice)
    }

    @Test func phraseOnTheBackAndOtherCounts() {
        var options = Self.phraseOptions(front: .verseReference, back: .sharedPhrases, 3)
        let comparison = Comparison(Self.verses, unit: .longestPhrases())
        let documents = Documents(comparison: comparison, options: options)

        // "Grace and peace" opens verses 4 to 6.
        #expect(documents.flashcards.compactMap { $0.focusPhrase?.key } == ["grace and peace"])
        #expect(documents.flashcards[0].verseIndices == [3, 4, 5])
        #expect(documents.card(.sharedPhrases, flashcard: documents.flashcards[0]).map(\.text).joined() == "Grace and peace")
        #expect(documents.card(.verseReference, flashcard: documents.flashcards[0]).map(\.text).joined() == "Test 1:4\nTest 1:5\nTest 1:6")

        options.cardPhraseCounts = CardPhraseCounts(4)
        #expect(Documents(comparison: comparison, options: options).flashcards.isEmpty)
        options.cardPhraseCounts = Self.phraseOptions().cardPhraseCounts
        #expect(Documents(comparison: comparison, options: options).flashcards.isEmpty, "no counts chosen, no cards")
    }

    /// The counts combine freely: twice and three times together, or all three (the default).
    @Test func phraseCountsCombine() {
        let comparison = Comparison(Self.verses, unit: .longestPhrases())
        let both = Documents(comparison: comparison, options: Self.phraseOptions(2, 3))
        #expect(both.flashcards.compactMap { $0.focusPhrase?.text } == ["In the beginning", "the Word", "Grace and peace"])
        #expect(both.flashcards.compactMap { $0.focusPhrase?.count } == [2, 2, 3])
        #expect(both.card(.sharedPhrases, flashcard: both.flashcards[2]).first?.background == .phraseThreeTimes)
        #expect(both.card(.sharedPhrases, index: 0).map(\.text).joined() == "In the beginning\nthe Word")

        var options = Options()
        options.cardFrontContent = .sharedPhrases
        #expect(options.cardPhraseCounts == CardPhraseCounts(2, 3, 4), "twice to 4 times on by default, 5 to 8 off")
        #expect(Documents(comparison: comparison, options: options).flashcards.count == 3)
        let threeOnly = Documents(comparison: comparison, options: Self.phraseOptions(3, 4))
        #expect(threeOnly.flashcards.compactMap { $0.focusPhrase?.text } == ["Grace and peace"])
    }

    /// With Shared phrases marking off, phrase sides still list the phrases, but plain: no color,
    /// highlight, style or count number.
    @Test func phraseSidesArePlainWithPhraseMarkingOff() {
        var options = Self.phraseOptions(2, 3)
        options.phraseMarking.styleTwice = CountStyle(bold: true, italic: true, underline: true)
        options.phraseMarking.countMarkers = true
        options.markPhrases = false
        let documents = Documents(comparison: Comparison(Self.verses, unit: .longestPhrases()), options: options)
        #expect(documents.flashcards.compactMap { $0.focusPhrase?.text } == ["In the beginning", "the Word", "Grace and peace"])
        for card in documents.flashcards {
            let runs = documents.card(.sharedPhrases, flashcard: card)
            #expect(runs.allSatisfy { $0.color == .black && $0.background == nil && !$0.bold && !$0.italic && !$0.thickUnderline && !$0.superscripted })
        }
        #expect(documents.card(.sharedPhrases, index: 0).allSatisfy { $0.background == nil && !$0.bold }, "a verse's phrase list too")

        options.markPhrases = true
        let marked = Documents(comparison: Comparison(Self.verses, unit: .longestPhrases()), options: options)
        let first = marked.card(.sharedPhrases, flashcard: marked.flashcards[0])
        #expect(first.first?.background == .phraseTwice && first.first?.bold == true && first.contains { $0.superscripted }, "on, they're styled")
    }

    @Test func phraseCardsNeedAPhraseComparison() {
        #expect(Documents(comparison: Comparison(Self.verses), options: Self.phraseOptions(2)).flashcards.isEmpty)
    }

    @Test func phraseSideOnAVerseCardListsThatVersesPhrases() {
        let options = Self.phraseOptions(front: .verseText, back: .verseText, 2)
        let documents = Documents(comparison: Comparison(Self.verses, unit: .longestPhrases()), options: options)
        #expect(documents.card(.sharedPhrases, index: 0).map(\.text).joined() == "In the beginning\nthe Word")
    }

    @Test func phraseCardsExportToPDFAndSave() throws {
        var options = Self.phraseOptions(back: .verseText, 2)
        options.flashcards = true
        let documents = Documents(comparison: Comparison(Self.verses, unit: .longestPhrases()), options: options)
        #expect(PDFDocument(data: try documents.pdf().data)?.pageCount == 4)
        let saved = Options.decodingWithDefaults(from: try JSONEncoder().encode(options))
        #expect(saved?.cardFrontContent == .sharedPhrases)
        #expect(saved?.cardPhraseCounts == CardPhraseCounts(2))
    }

    /// Phrases used five to eight times get cards when chosen, listing every verse they're in, though
    /// they aren't colored; more than eight times is never offered.
    @Test func phrasesUsedFiveToEightTimes() {
        // "Grace and peace" in verses 1 to 6, "the Lord" in all 8 (a verse each), "be with" in 5 of them.
        let texts = ["Grace and peace be with the Lord.", "Grace and peace be with the Lord.", "Grace and peace be with the Lord.",
                     "Grace and peace be with the Lord.", "Grace and peace be with the Lord.", "Grace and peace, the Lord.",
                     "Praise the Lord.", "Bless the Lord."]
        let verses = texts.enumerated().map { Verse(book: "Test", chapter: 2, number: $0.offset + 1, text: $0.element) }
        let comparison = Comparison(verses, unit: .longestPhrases())
        let six = Documents(comparison: comparison, options: Self.phraseOptions(6))
        #expect(six.flashcards.compactMap { $0.focusPhrase?.text } == ["Grace and peace"])
        #expect(six.flashcards.first?.verseIndices == [0, 1, 2, 3, 4, 5], "every verse with the phrase, not just the first")
        #expect(six.card(.sharedPhrases, flashcard: six.flashcards[0]).allSatisfy { $0.background == nil && $0.color == .black }, "not colored")
        let eight = Documents(comparison: comparison, options: Self.phraseOptions(8))
        #expect(eight.flashcards.compactMap { $0.focusPhrase?.text } == ["the Lord"])
        #expect(eight.flashcards.first?.verseIndices == Array(0..<8))
        #expect(Documents(comparison: comparison, options: Self.phraseOptions(2, 3, 4)).flashcards.isEmpty, "the default counts skip them")
        #expect(CardPhraseCounts.choices.map(\.count) == Array(2...8))
    }

    /// The Verses output heads each verse with its reference, whatever the flash cards' front is set to:
    /// a phrase or whole-verse front once put phrase lists, or the verse twice, before every verse.
    @Test func verseHeadingsIgnoreTheCardFront() throws {
        let comparison = Comparison(Self.verses, unit: .longestPhrases())
        for front in [CardContent.sharedPhrases, .wholeVerse, .uniqueBeginning, .verseReference] {
            var options = Options()
            options.cardFrontContent = front
            let documents = Documents(comparison: comparison, options: options)
            let text = documents.full(0).map(\.text).joined()
            #expect(text.hasPrefix("Test 1:1 In"), "\(front.rawValue): \(text)")
            #expect(text.components(separatedBy: "beginning").count == 2, "the verse appears once: \(text)")
            let rtf = documents.rtf()
            let plain = try NSAttributedString(data: rtf, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil).string
            #expect(plain.hasPrefix("Test 1:1 In"), "\(front.rawValue): \(plain.prefix(60))")
            #expect(plain.components(separatedBy: "beginning").count == 3, "verses 1 and 2, each once")
        }
    }
}

struct WholeVerseCardTests {
    @Test func verseTextAndWholeVerse() throws {
        let comparison = Comparison([
            Verse(book: "Test", chapter: 1, number: 1, text: "Alpha beta."),
            Verse(book: "Test", chapter: 1, number: 2, text: "Gamma beta."),
        ])
        let documents = Documents(comparison: comparison, options: Options())
        #expect(CardContent.verseText.rawValue == "Verse text" && CardContent.wholeVerse.rawValue == "Verse with reference")
        // The verse is marked as usual (underline markers, cross-references); the whole verse adds its reference first.
        let text = documents.card(.verseText, index: 0).map(\.text).joined()
        #expect(text.contains("Alpha") && !text.contains("Test 1:1"))
        let whole = documents.card(.wholeVerse, index: 0)
        #expect(whole.first?.text == "Test 1:1" && whole.first?.bold == true)
        #expect(whole.map(\.text).joined() == "Test 1:1 " + text)
    }

    @Test func savedUnderTheirNames() throws {
        var options = Options()
        #expect(options.cardBackContent == .verseText)
        options.cardFrontContent = .wholeVerse
        let saved = try #require(Options.decodingWithDefaults(from: try JSONEncoder().encode(options)))
        #expect(saved.cardFrontContent == .wholeVerse && saved.cardBackContent == .verseText)
        #expect(Options.decodingWithDefaults(from: Data(#"{"cardBackContent": "Verse text"}"#.utf8))?.cardBackContent == .verseText)
    }
}

struct FlashcardVerseColoringTests {
    /// "In the beginning" is shared; "with" occurs once, "Word" three times.
    static let comparison = Comparison([
        Verse(book: "Genesis", chapter: 1, number: 1, text: "In the beginning God created the heaven and the earth."),
        Verse(book: "John", chapter: 1, number: 1, text: "In the beginning was the Word, and the Word was with God, and the Word was God."),
    ], unit: .longestPhrases())

    func color(_ word: String, _ runs: [Run]) -> RunColor? { runs.first { $0.text == word }?.color }

    @Test func cardVersesCanBeColoredByWords() {
        var options = Options()
        #expect(options.flashcardVerseColoring == .phrases)
        options.cardBackContent = .wholeVerse
        func background(_ word: String, _ runs: [Run]) -> RunColor? { runs.first { $0.text == word }?.background }
        let byPhrases = Documents(comparison: Self.comparison, options: options).card(.wholeVerse, index: 1)
        #expect(color("with", byPhrases) == .blue, "words are marked too")
        #expect(background("beginning", byPhrases) == .phraseTwice, "and shared phrases, highlighted")

        options.flashcardVerseColoring = .words
        let documents = Documents(comparison: Self.comparison, options: options)
        let byWords = documents.card(.wholeVerse, index: 1)
        #expect(color("with", byWords) == .blue, "used once")
        #expect(color("Word", byWords) == .red, "used three times")
        #expect(byWords.first?.text == "John 1:1", "the reference still leads")
        #expect(background("beginning", byWords) == nil, "without the phrase marking")
        #expect(background("beginning", documents.card(.verseText, index: 1)) == nil, "Verse text too")
        // The verse exports keep their phrase marking.
        #expect(background("beginning", documents.verse(1)) == .phraseTwice)
    }

    @Test func savedWithoutTheSettingMeansPhrases() throws {
        let saved = try #require(Options.decodingWithDefaults(from: Data(#"{"pdfSize": 14}"#.utf8)))
        #expect(saved.flashcardVerseColoring == .phrases)
    }
}

struct CountStyleTests {
    /// "alpha" once, "beta" twice, "gamma" three times.
    static let comparison = ColorToggleTests.comparison

    /// Count styles on their own: the unique beginnings and endings (whose underline takes priority) are off.
    static var styled: Options {
        var options = Options()
        options.uniqueBeginning.enabled = false
        options.uniqueEnding.enabled = false
        options.styleOnce = CountStyle(italic: true)
        options.styleTwice = CountStyle(bold: true)
        options.styleThreeTimes = CountStyle(underline: true)
        return options
    }

    func run(_ word: String, _ runs: [Run]) -> Run? { runs.first { $0.text == word } }

    @Test func offByDefault() {
        let runs = Documents(comparison: Self.comparison, options: Options()).verse(0)
        #expect(runs.allSatisfy { !$0.italic && !$0.doubleUnderline })
        #expect(run("beta", runs)?.bold == false)
    }

    @Test func eachCountGetsItsStyle() {
        let runs = Documents(comparison: Self.comparison, options: Self.styled).verse(0)
        #expect(run("Alpha", runs)?.italic == true)
        #expect(run("beta", runs)?.bold == true)
        #expect(run("gamma", runs)?.doubleUnderline == true)
        #expect(run("beta", runs)?.italic == false)
    }

    @Test func stylesWorkWithColorsOff() {
        var options = Self.styled
        options.colorOnce = false; options.colorThreeTimes = false
        let runs = Documents(comparison: Self.comparison, options: options).verse(0)
        #expect(run("Alpha", runs)?.color == .black && run("Alpha", runs)?.italic == true)
    }

    @Test func everyFormatShowsTheStyles() throws {
        let documents = Documents(comparison: Self.comparison, options: Self.styled)
        let html = String(decoding: documents.html(), as: UTF8.self)
        #expect(html.contains("<em>Alpha</em>") && html.contains("<strong>beta</strong>") && html.contains("underline double"))
        let rtf = String(decoding: documents.rtf(), as: UTF8.self)
        #expect(rtf.contains("\\i ") && rtf.contains("\\uldb"))
        let text = documents.preview()
        var italic = false, double = false
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, _, _ in
            if let font = attributes[.font] as? NSFont, font.fontDescriptor.symbolicTraits.contains(.italic) { italic = true }
            if attributes[.underlineStyle] as? Int == NSUnderlineStyle.double.rawValue { double = true }
        }
        #expect(italic && double)
        #expect(PDFDocument(data: try documents.pdf().data)?.string?.contains("Alpha") == true)
    }

    @Test func sharedPhrasesAreStyledAcrossTheirSpaces() {
        var options = Options.phrasesInText
        options.phraseMarking.styleTwice = CountStyle(underline: true)
        options.uniqueBeginning.enabled = false
        let runs = Documents(comparison: Comparison(PhraseComparisonTests.verses, unit: .longestPhrases()), options: options).verse(0)
        let afterIn = runs.firstIndex { $0.text == "In" }.map { runs[$0 + 1] }
        #expect(afterIn?.text == " " && afterIn?.thickUnderline == true, "the space inside “In the beginning”: phrases underline thick")
    }

    @Test func savedWithoutStylesMeansPlain() throws {
        let saved = try #require(Options.decodingWithDefaults(from: Data(#"{"pdfSize": 14}"#.utf8)))
        #expect(saved.styleOnce == .plain && saved.phraseMarking.styleFourTimes == .plain)
    }
}


/// "Alpha beta gamma" opens only verse 1 ("Alpha" used twice, "gamma" once); "delta eta theta" ends
/// only verse 1 (see EmphasisOptionTests).
struct UniqueMarkingTests {
    static let comparison = EmphasisOptionTests.comparison

    func runs(_ configure: (inout Options) -> Void) -> [Run] {
        var options = Options()
        configure(&options)
        return Documents(comparison: Self.comparison, options: options).verse(0)
    }
    func word(_ text: String, _ runs: [Run]) -> Run? { runs.first { $0.text == text } }

    @Test func beginningsAndEndingsTurnOffSeparately() {
        let runs = runs { $0.uniqueBeginning.enabled = false }
        #expect(word("Alpha", runs)?.underline == false)
        #expect(word("theta", runs)?.underline == true)
        #expect(runs.filter { $0.text == "/" }.count == 1, "only the ending's marker")
    }

    @Test func eachSideHasItsOwnStyle() {
        let runs = runs {
            $0.uniqueEndingMatchesBeginning = false
            $0.uniqueBeginning.underline = false; $0.uniqueBeginning.bold = true
            $0.uniqueEnding.underline = false; $0.uniqueEnding.italic = true
        }
        #expect(word("Alpha", runs)?.bold == true && word("Alpha", runs)?.underline == false)
        #expect(word("theta", runs)?.italic == true && word("theta", runs)?.bold == false)
        #expect(word("middle", runs)?.bold == false && word("middle", runs)?.italic == false)
    }

    @Test func markersCanChangeOrBeTurnedOff() {
        let custom = runs { $0.uniqueEndingMatchesBeginning = false; $0.uniqueBeginning.marker = "|"; $0.uniqueEnding.marker = "»" }
        let text = custom.filter { !$0.subscripted }.map(\.text).joined()
        #expect(text.contains("gamma| middle") && text.contains("middle» delta"))
        let none = runs { $0.uniqueEndingMatchesBeginning = false; $0.uniqueBeginning.showMarker = false; $0.uniqueEnding.marker = "  " }
        #expect(!none.contains { $0.text == "/" || $0.text == "|" }, "off, or blank, shows no marker")
        #expect(UniqueMarking(marker: "abcdefghijk").shownMarker == "abcdefgh", "long markers are cut")
    }

    @Test func colorAsTextOrHighlight() throws {
        var options = Options()
        options.uniqueBeginning.colored = true
        options.uniqueBeginning.colorStyle = .text
        var documents = Documents(comparison: Self.comparison, options: options)
        #expect(word("Alpha", documents.verse(0))?.color == .uniqueBeginning)
        let html = String(decoding: documents.html(), as: UTF8.self)
        #expect(html.contains(hex(options.uniqueBeginning.color)))

        options.uniqueBeginning.colorStyle = .highlight
        documents = Documents(comparison: Self.comparison, options: options)
        let text = documents.preview()
        var highlighted = false
        text.enumerateAttribute(.backgroundColor, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if let color = value as? NSColor, hex(color) == hex(options.uniqueBeginning.color) { highlighted = true }
        }
        #expect(highlighted)
    }

    /// "gamma" is used once (blue) and is in the unique beginning.
    @Test func priorityDecidesForCountedWords() {
        #expect(word("gamma", runs { _ in })?.color == .blue, "with the unique color off, counts keep their colors")
        // A unique highlight goes behind the count's text color; a unique text color competes with it.
        let highlighted = runs { $0.uniqueBeginning.colored = true }
        #expect(word("gamma", highlighted)?.background == .uniqueBeginning && word("gamma", highlighted)?.color == .blue)
        let uniqueFirst = runs { $0.uniqueBeginning.colored = true; $0.uniqueBeginning.colorStyle = .text }
        #expect(word("gamma", uniqueFirst)?.color == .uniqueBeginning, "opening words rank above counts by default")
        let countFirst = runs { $0.uniqueBeginning.colored = true; $0.uniqueBeginning.colorStyle = .text; $0.priorityOrder = [.lists, .phrases, .words, .opening, .closing] }
        #expect(word("gamma", countFirst)?.color == .blue)
        #expect(word("middle", runs { _ in })?.color == .blue || word("middle", runs { _ in })?.color == .black)

        // Bold and italics combine whatever the priority.
        let styled = runs { $0.styleOnce = CountStyle(bold: true, underline: true); $0.uniqueBeginning.italic = true }
        #expect(word("gamma", styled)?.bold == true && word("gamma", styled)?.italic == true)
        #expect(word("gamma", styled)?.underline == true && word("gamma", styled)?.doubleUnderline == false, "both underline: Unique first by default")
        let countFirst2 = runs { $0.styleOnce = CountStyle(underline: true); $0.priorityOrder = [.words, .opening] }
        #expect(word("gamma", countFirst2)?.doubleUnderline == true && word("gamma", countFirst2)?.underline == false)
        let onlyCount = runs { $0.styleOnce = CountStyle(underline: true); $0.uniqueBeginning.underline = false }
        #expect(word("gamma", onlyCount)?.doubleUnderline == true, "only the count underlines: it shows")
    }

    @Test func spacesInsideARunAreMarkedToo() {
        let runs = runs { _ in }
        let afterAlpha = runs.firstIndex { $0.text == "Alpha" }.flatMap { index in runs[(index + 1)...].first { !$0.superscripted && !$0.subscripted } }
        #expect(afterAlpha?.text == " " && afterAlpha?.underline == true)
    }

    @Test func cardSidesUseTheirSidesStyle() {
        var options = Options()
        options.uniqueEndingMatchesBeginning = false
        options.uniqueEnding.italic = true
        let card = Documents(comparison: Self.comparison, options: options).card(.uniqueEnding, index: 0)
        #expect(card.first?.italic == true && card.first?.underline == true)
    }

    @Test func endingsMatchBeginningsByDefault() {
        #expect(Options().uniqueEndingMatchesBeginning)
        let matched = runs { $0.uniqueBeginning.bold = true; $0.uniqueBeginning.marker = "|"; $0.uniqueEnding.italic = true }
        #expect(word("theta", matched)?.bold == true && word("theta", matched)?.italic == false, "the ending's own style is ignored")
        #expect(matched.filter { $0.text == "|" }.count == 2, "both markers use the beginnings' character")
        let endingOff = runs { $0.uniqueEnding.enabled = false; $0.uniqueBeginning.bold = true }
        #expect(word("theta", endingOff)?.bold == false && word("Alpha", endingOff)?.bold == true, "each side keeps its own switch")
        let separate = runs { $0.uniqueEndingMatchesBeginning = false; $0.uniqueBeginning.bold = true; $0.uniqueEnding.italic = true }
        #expect(word("theta", separate)?.italic == true && word("theta", separate)?.bold == false)
    }

    @Test func missingEntriesTakeTheirDefaults() throws {
        let partial = try #require(Options.decodingWithDefaults(from: Data(#"{"uniqueEnding": {"bold": true}}"#.utf8)))
        #expect(partial.uniqueEnding.bold && partial.uniqueEnding.underline && partial.uniqueEnding.marker == "/", "missing entries take their defaults")
    }
}


extension Options {
    /// The earlier phrase-only view: words unmarked, shared phrases in text colors.
    static var phrasesInText: Options {
        var options = Options()
        options.markWords = false
        options.phraseMarking.colorStyle = .text
        return options
    }
}

extension Data {
    /// This JSON object without `key` (for settings saved before that setting existed).
    func withoutKey(_ key: String) -> Data {
        guard var object = (try? JSONSerialization.jsonObject(with: self)) as? [String: Any] else { return self }
        object[key] = nil
        return (try? JSONSerialization.data(withJSONObject: object)) ?? self
    }
}

@Suite("Words and shared phrases marked together")
struct CombinedMarkingTests {
    /// Verses 1 and 2 share "In the beginning"; verses 1 and 3 share "the Word". "In" and "beginning" are
    /// each used twice; "was" twice; "God" twice.
    static let comparison = Comparison(PhraseComparisonTests.verses, unit: .longestPhrases())

    func runs(_ configure: (inout Options) -> Void = { _ in }) -> [Run] {
        var options = Options()
        options.uniqueBeginning.enabled = false
        options.uniqueEnding.enabled = false
        configure(&options)
        return Documents(comparison: Self.comparison, options: options).verse(0)
    }
    func word(_ text: String, _ runs: [Run]) -> Run? { runs.first { $0.text == text } }

    @Test func bothShowByDefault() {
        let runs = runs()
        // "beginning" is used twice (green text) and in "In the beginning", shared twice (green highlight).
        #expect(word("beginning", runs)?.color == .green && word("beginning", runs)?.background == .phraseTwice)
    }

    @Test func eitherCanBeOff() {
        let wordsOnly = runs { $0.markWords = true; $0.phraseMarking.colorTwice = false; $0.phraseMarking.colorThreeTimes = false; $0.phraseMarking.colorFourTimes = false; $0.phraseMarking.showReferences = false }
        #expect(word("beginning", wordsOnly)?.background == nil && word("beginning", wordsOnly)?.color == .green)
        let phrasesOnly = runs { $0.markWords = false }
        #expect(word("beginning", phrasesOnly)?.color == .black && word("beginning", phrasesOnly)?.background == .phraseTwice)
        let neither = Documents(comparison: Comparison(PhraseComparisonTests.verses), options: { var o = Options(); o.markWords = false; return o }()).verse(0)
        #expect(neither.allSatisfy { $0.color == .black && $0.background == nil })
    }

    @Test func prioritiesPickWhenBothWantTheSameStyle() {
        // Both as text colors: shared phrases rank above repeated words by default.
        let text = runs { $0.phraseMarking.colorStyle = .text }
        #expect(word("beginning", text)?.color == .phraseTwice)
        let wordsFirstText = runs { $0.phraseMarking.colorStyle = .text; $0.priorityOrder = [.words, .phrases] }
        #expect(word("beginning", wordsFirstText)?.color == .green)
        // Both as highlights: Phrases first by default.
        let highlights = runs { $0.colorStyle = .highlight }
        #expect(word("beginning", highlights)?.background == .phraseTwice)
        let wordsFirst = runs { $0.colorStyle = .highlight; $0.priorityOrder = [.words, .phrases] }
        #expect(word("beginning", wordsFirst)?.background == .green)
        // Underlines: double for words, thick for phrases; Phrases first by default.
        let both = runs { $0.styleTwice = CountStyle(bold: true, underline: true); $0.phraseMarking.styleTwice = CountStyle(italic: true, underline: true) }
        #expect(word("beginning", both)?.thickUnderline == true && word("beginning", both)?.doubleUnderline == false)
        #expect(word("beginning", both)?.bold == true && word("beginning", both)?.italic == true, "bold and italics combine")
        let wordUnderline = runs {
            $0.styleTwice = CountStyle(underline: true); $0.phraseMarking.styleTwice = CountStyle(underline: true); $0.priorityOrder = [.words, .phrases]
        }
        #expect(word("beginning", wordUnderline)?.doubleUnderline == true && word("beginning", wordUnderline)?.thickUnderline == false)
    }

    @Test func referencesAndMarkersFollowTheirPriority() {
        // "beginning" ends "In the beginning" (shared with verse 2) and is used twice (also verse 2):
        // both would list [Test 1:2] there, so one list shows.
        let both = runs { $0.countMarkers = true; $0.phraseMarking.countMarkers = true }
        let index = both.firstIndex { $0.text == "beginning" } ?? 0
        let after = both[(index + 1)...].prefix { $0.text != " " && !($0.text.first?.isLetter ?? false) }
        #expect(after.filter(\.superscripted).count == 1, "one marker at the spot")
        #expect(after.filter { $0.text == "[" }.count == 1, "one list of references at the spot")
        // Each kind's references can be switched off on its own.
        let noPhraseReferences = runs { $0.markWords = false; $0.phraseMarking.showReferences = false }
        #expect(noPhraseReferences.allSatisfy { $0.target == nil })
    }

    @Test func concordanceListsWordsOrPhrases() {
        var options = Options()
        #expect(!options.concordanceOfPhrases, "a word index lists words unless phrases are chosen")
        options.concordanceOfPhrases = true
        #expect(Documents(comparison: Self.comparison, options: options).concordance().phrases)
        options.concordanceOfPhrases = false
        let words = Documents(comparison: Self.comparison, options: options).concordance()
        #expect(!words.phrases && words.entries.contains { $0.word == "beginning" })
    }
}

@Suite("Status wording")
@MainActor
struct StatusWordingTests {
    @Test func duplicatesAreOnlyMentionedWhenThereAreSome() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.input = "Jn 3:16\nRom 5:8"
        model.compare()
        await model.finishPendingWork()
        #expect(!model.status.contains("duplicate"))
        model.input = "Jn 3:16\nJn 3:16"
        model.compare()
        await model.finishPendingWork()
        #expect(model.status.hasSuffix(" · 1 duplicate removed"))
        model.input = "Jn 3:16\nJn 3:16\nJn 3:16"
        model.compare()
        await model.finishPendingWork()
        #expect(model.status.hasSuffix(" · 2 duplicates removed"))
    }
}


@Suite("Phrase flash cards without marking phrases")
@MainActor
struct PhraseCardsWithoutMarkingTests {
    @Test func phraseSidesFindPhrasesOnTheirOwn() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        #expect(!model.markPhrases)
        model.input = "Gen 1:1\nJn 1:1"
        model.content = .flashcards
        model.compare()
        await model.finishPendingWork()
        #expect(model.comparison?.unit == .words, "verse cards don't need phrases")

        model.options.cardFrontContent = .sharedPhrases
        await model.finishPendingWork()
        #expect(model.comparison?.unit == .longestPhrases(), "a phrase side compares phrases by itself")
        let documents = try #require(model.cardDocuments())
        let phrases = documents.flashcards.compactMap { $0.focusPhrase?.text }
        #expect(phrases.contains("In the beginning"))
        // The verses on the cards still aren't marked with phrases.
        #expect(documents.verse(1).allSatisfy { $0.background == nil })
        #expect(!model.markPhrases)
    }

    /// Overlapping phrases: the marking gives shared words to the longest, but every card shows its
    /// phrase whole, never the single word left over ("all" of "be with you all").
    @Test func overlappingPhrasesMakeWholePhraseCards() {
        let verses = [
            Verse(book: "A", chapter: 1, number: 1, text: "the grace of our Lord Jesus Christ be with you all"),
            Verse(book: "A", chapter: 1, number: 2, text: "grace of our Lord Jesus Christ"),
            Verse(book: "A", chapter: 1, number: 3, text: "be with you all and peace"),
            Verse(book: "A", chapter: 1, number: 4, text: "Christ be with you"),
        ]
        var options = Options()
        options.markPhrases = true
        options.cardFrontContent = .sharedPhrases
        let documents = Documents(comparison: Comparison(verses, unit: .longestPhrases()), options: options)
        let fronts = documents.flashcards.map { documents.card(.sharedPhrases, flashcard: $0).map(\.text).joined() }
        #expect(fronts == ["grace of our Lord Jesus Christ", "Christ be with you", "be with you all"])
        #expect(documents.flashcards.map(\.verseIndices) == [[0, 1], [0, 3], [0, 2]])
        // A verse side listing its phrases lists them whole too.
        #expect(documents.card(.sharedPhrases, index: 0).map(\.text).joined() == fronts.joined(separator: "\n"))
    }
}


extension Options {
    /// The settings a fresh app starts with: the defaults, with phrase marking following the app's
    /// "Mark: Shared phrases" checkbox, which starts off.
    static var appDefaults: Options {
        var options = Options()
        options.markPhrases = false
        return options
    }
}

@Suite("PDF font")
struct PDFFontTests {
    static let comparison = Comparison([
        Verse(book: "Test", chapter: 1, number: 1, text: "Alpha beta gamma."),
        Verse(book: "Test", chapter: 1, number: 2, text: "Alpha delta."),
    ])

    /// The font names embedded in a PDF's first page.
    func fontNames(_ options: Options) throws -> String {
        let data = try Documents(comparison: Self.comparison, options: options).pdf().data
        return String(decoding: data, as: UTF8.self)
    }

    @Test func timesNewRomanByDefault() throws {
        #expect(Options().pdfFont == "Times New Roman")
        #expect(try fontNames(Options()).contains("TimesNewRoman"))
    }

    @Test func chosenFontIsUsed() throws {
        var options = Options()
        options.pdfFont = "Helvetica"
        options.styleOnce = CountStyle(bold: true, italic: true)
        let pdf = try fontNames(options)
        #expect(pdf.contains("Helvetica") && !pdf.contains("TimesNewRoman"))
        #expect(pdf.contains("Helvetica-BoldOblique"), "bold italic from the same family")
    }

    @Test func missingFontFallsBack() throws {
        var options = Options()
        options.pdfFont = "No Such Font Family"
        #expect(try fontNames(options).contains("TimesNewRoman"))
    }

    @Test func savedWithoutAFontMeansTimes() throws {
        let saved = try #require(Options.decodingWithDefaults(from: Data(#"{"pdfSize": 14}"#.utf8)))
        #expect(saved.pdfFont == Options.defaultPDFFont)
    }
}

/// The master Colors switch: off, nothing is colored (counts, opening and closing words, word lists), but
/// bold, italics, underlines, count numbers and cross-references stay.
struct MasterColorSwitchTests {
    static let verses = [
        Verse(book: "T", chapter: 1, number: 1, text: "In the beginning was the Word."),
        Verse(book: "T", chapter: 1, number: 2, text: "In the beginning God created."),
        Verse(book: "T", chapter: 1, number: 3, text: "The Word was God."),
    ]

    static func options(colors: Bool) -> Options {
        var options = Options()
        options.markPhrases = true
        options.useColors = colors
        options.styleTwice.italic = true
        options.phraseMarking.styleTwice.bold = true
        options.countMarkers = true
        options.uniqueBeginning.colored = true
        options.wordLists = [WordList(name: "Names", entries: ["God"], color: .yellow)]
        return options
    }

    @Test func colorsOffKeepsEveryStyle() {
        let comparison = Comparison(Self.verses, unit: .longestPhrases())
        let on = Documents(comparison: comparison, options: Self.options(colors: true)).verse(0)
        let off = Documents(comparison: comparison, options: Self.options(colors: false)).verse(0)
        #expect(on.contains { $0.color != .black && $0.color != .darkGray } || on.contains { $0.background != nil }, "colors show when on")

        #expect(off.allSatisfy { $0.background == nil && $0.list == nil }, "no highlights or word-list colors")
        #expect(off.allSatisfy { $0.color == .black || $0.color == .darkGray }, "text is black (references stay gray)")
        // The same words are styled, numbered and cross-referenced either way.
        #expect(off.map(\.text) == on.map(\.text))
        #expect(off.map(\.bold) == on.map(\.bold) && off.map(\.italic) == on.map(\.italic))
        #expect(off.map(\.underline) == on.map(\.underline) && off.map(\.thickUnderline) == on.map(\.thickUnderline))
        #expect(off.contains { $0.bold } && off.contains { $0.italic })

        let god = Documents(comparison: comparison, options: Self.options(colors: false)).verse(1)
        #expect(god.allSatisfy { $0.list == nil }, "word lists don't highlight")
    }

    @Test func onByDefaultAndForOlderSettings() throws {
        #expect(Options().useColors)
        var saved = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(Options())) as? [String: Any])
        saved["useColors"] = nil
        let loaded = Options.decodingWithDefaults(from: try JSONSerialization.data(withJSONObject: saved))
        #expect(loaded?.useColors == true)
    }
}

/// Overlapping highlights (a word's and its phrase's, opening/closing words', word lists) are layered:
/// the priority's on top, the others showing through it when it's partly transparent.
struct LayeredHighlightTests {
    static let verses = [
        Verse(book: "T", chapter: 1, number: 1, text: "In the beginning was the Word."),
        Verse(book: "T", chapter: 1, number: 2, text: "In the beginning God created."),
        Verse(book: "T", chapter: 1, number: 3, text: "The Word was God."),
    ]

    static func options(opacity: Double) -> Options {
        var options = Options()
        options.markPhrases = true
        options.colorStyle = .highlight
        options.phraseMarking.colorStyle = .highlight
        options.highlightOpacity = opacity
        options.phraseMarking.opacity = opacity
        options.uniqueBeginning.enabled = false
        options.uniqueEnding.enabled = false
        return options
    }

    @Test func layeringBlendsLikeHighlighter() throws {
        let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 0.5), blue = NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 0.5)
        let mixed = try #require(Documents.layered([blue, red])?.usingColorSpace(.sRGB))
        #expect(abs(mixed.alphaComponent - 0.75) < 0.001, "half over half covers three quarters")
        #expect(mixed.redComponent > mixed.blueComponent, "the top (red) layer shows most")
        #expect(abs(mixed.redComponent - 2.0 / 3) < 0.001 && abs(mixed.blueComponent - 1.0 / 3) < 0.001)
        let solid = NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)
        #expect(Documents.layered([blue, solid]) == solid || Documents.layered([blue, solid])?.usingColorSpace(.sRGB)?.greenComponent == 1, "a solid top layer covers")
    }

    @Test func wordUnderItsPhrase() throws {
        let comparison = Comparison(Self.verses, unit: .longestPhrases())
        // "the" in "In the beginning": used 4 times (unmarked), so take "beginning" (twice, and in the shared phrase).
        let runs = Documents(comparison: comparison, options: Self.options(opacity: 0.5)).verse(0)
        let beginning = try #require(runs.first { $0.text == "beginning" })
        #expect(beginning.background == .phraseTwice, "the phrase's highlight is on top by default")
        #expect(beginning.backgroundsBelow == [.green], "the word's highlight is underneath")

        var wordsFirst = Self.options(opacity: 0.5)
        wordsFirst.priorityOrder = [.lists, .opening, .closing, .words, .phrases]
        let flipped = try #require(Documents(comparison: comparison, options: wordsFirst).verse(0).first { $0.text == "beginning" })
        #expect(flipped.background == .green && flipped.backgroundsBelow == [.phraseTwice])
    }

    @Test func outputsShowTheBlend() throws {
        let comparison = Comparison(Self.verses, unit: .longestPhrases())
        let half = String(decoding: Documents(comparison: comparison, options: Self.options(opacity: 0.5)).html(), as: UTF8.self)
        let solid = String(decoding: Documents(comparison: comparison, options: Self.options(opacity: 1)).html(), as: UTF8.self)
        func backgrounds(_ html: String) -> Set<String> {
            Set(html.components(separatedBy: "background-color:").dropFirst().map { String($0.prefix { $0 != "\"" }) })
        }
        // At half opacity the overlap is a color of its own; solid, it's just the phrase's.
        #expect(backgrounds(half).count > backgrounds(solid).count)
        let rtf = Documents(comparison: comparison, options: Self.options(opacity: 0.5)).rtf()
        let text = try NSAttributedString(data: rtf, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
        var colors = Set<String>()
        text.enumerateAttribute(.backgroundColor, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if let color = (value as? NSColor)?.usingColorSpace(.sRGB) { colors.insert(String(format: "%.2f %.2f %.2f", color.redComponent, color.greenComponent, color.blueComponent)) }
        }
        #expect(colors.count >= 3, "word, phrase and their blend: \(colors)")
    }
}

/// The one priority order that replaced the separate word-vs-phrase and opening/closing choices.
struct PriorityOrderTests {
    func loaded(_ json: String) throws -> Options {
        try #require(Options.decodingWithDefaults(from: Data(json.utf8)))
    }

    @Test func nothingSavedMeansTheDefaultOrder() throws {
        // Nothing saved: the default order.
        #expect(try loaded("{}").priority == MarkingSource.defaultOrder)
    }

    @Test func savedOrderIsKeptAndCompleted() throws {
        var options = Options()
        options.priorityOrder = [.words, .opening]
        #expect(options.priority == [.words, .opening, .lists, .closing, .phrases], "missing kinds follow in their default order")
        let reloaded = try #require(Options.decodingWithDefaults(from: try JSONEncoder().encode(options)))
        #expect(reloaded.priority == options.priority)
    }

    @Test func wordListsLayerByRank() throws {
        // "God" is in a list and used twice (green highlight): with lists below words, the word's color is on top.
        let verses = [Verse(book: "T", chapter: 1, number: 1, text: "God said."), Verse(book: "T", chapter: 1, number: 2, text: "God saw.")]
        var options = Options()
        options.colorStyle = .highlight
        options.highlightOpacity = 0.5
        options.uniqueBeginning.enabled = false
        options.uniqueEnding.enabled = false
        var list = WordList(name: "Names", entries: ["God"], color: NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        list.opacity = 0.5
        options.wordLists = [list]
        let comparison = Comparison(verses)
        func shade(_ options: Options) throws -> NSColor {
            let html = String(decoding: Documents(comparison: comparison, options: options).html(), as: UTF8.self)
            let start = try #require(html.range(of: "God</span>")).lowerBound
            let style = try #require(html[..<start].range(of: "background-color:", options: .backwards))
            let css = html[style.upperBound...].prefix { $0 != "\"" }
            let parts = css.drop { $0 != "(" }.dropFirst().split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .init(charactersIn: " )"))) }
            return NSColor(srgbRed: parts[0] / 255, green: parts[1] / 255, blue: parts[2] / 255, alpha: parts[3])
        }
        let listOnTop = try shade(options)
        options.priorityOrder = [.words, .lists]
        let wordOnTop = try shade(options)
        #expect(listOnTop.blueComponent > wordOnTop.blueComponent, "the top layer shows most")
    }
}


/// "Rank each count separately": repeated words and shared phrases ranked by each count.
struct SplitPriorityTests {
    /// "beginning" is used twice and is in "In the beginning", shared twice.
    static let verses = [
        Verse(book: "T", chapter: 1, number: 1, text: "In the beginning was the Word."),
        Verse(book: "T", chapter: 1, number: 2, text: "In the beginning God created."),
        Verse(book: "T", chapter: 1, number: 3, text: "The Word was God."),
    ]

    func beginning(_ change: (inout Options) -> Void) -> Run? {
        var options = Options()
        options.markPhrases = true
        options.phraseMarking.colorStyle = .text
        options.uniqueBeginning.enabled = false
        options.uniqueEnding.enabled = false
        change(&options)
        return Documents(comparison: Comparison(Self.verses, unit: .longestPhrases()), options: options).verse(0).first { $0.text == "beginning" }
    }

    @Test func splitRowsStartFromTheKinds() {
        var options = Options()
        options.priorityOrder = [.words, .lists]
        options.splitCountPriorities = true
        #expect(options.detailedPriority == [.wordsOnce, .wordsTwice, .wordsThreeTimes, .lists, .opening, .closing, .phrasesTwice, .phrasesThreeTimes, .phrasesFourTimes])
        options.detailedPriorityOrder = [.phrasesFourTimes]
        #expect(options.detailedPriority.first == .phrasesFourTimes && options.detailedPriority.count == PriorityItem.allCases.count, "missing rows are added")
    }

    @Test func eachCountRanksOnItsOwn() {
        // Whole kinds: phrases above words, so the phrase's text color wins.
        #expect(beginning { _ in }?.color == .phraseTwice)
        // Split, with words used twice above phrases used twice: the word's color wins…
        let wordsTwiceFirst = beginning {
            $0.splitCountPriorities = true
            $0.detailedPriorityOrder = [.wordsTwice, .phrasesTwice]
        }
        #expect(wordsTwiceFirst?.color == .green)
        // …while words used once ranking above phrases doesn't matter here ("beginning" is used twice).
        let wordsOnceFirst = beginning {
            $0.splitCountPriorities = true
            $0.detailedPriorityOrder = [.wordsOnce, .phrasesTwice, .wordsTwice]
        }
        #expect(wordsOnceFirst?.color == .phraseTwice)
        // Off again: the five-row order applies, whatever the split one says.
        let off = beginning { $0.detailedPriorityOrder = [.wordsTwice, .phrasesTwice] }
        #expect(off?.color == .phraseTwice)
    }

    @Test func underlinesAndBackgroundsFollowTheSplitRanking() {
        let underlined = beginning {
            $0.styleTwice = CountStyle(underline: true)
            $0.phraseMarking.styleTwice = CountStyle(underline: true)
            $0.splitCountPriorities = true
            $0.detailedPriorityOrder = [.wordsTwice, .phrasesTwice]
        }
        #expect(underlined?.doubleUnderline == true && underlined?.thickUnderline == false && underlined?.underlineItem == .wordsTwice)
        let layered = beginning {
            $0.colorStyle = .highlight
            $0.phraseMarking.colorStyle = .highlight
            $0.splitCountPriorities = true
            $0.detailedPriorityOrder = [.wordsTwice, .phrasesTwice]
        }
        #expect(layered?.background == .green && layered?.backgroundsBelow == [.phraseTwice])
    }

    @Test func savedAndReloaded() throws {
        var options = Options()
        options.splitCountPriorities = true
        options.detailedPriorityOrder = [.phrasesThreeTimes, .wordsOnce]
        let reloaded = try #require(Options.decodingWithDefaults(from: try JSONEncoder().encode(options)))
        #expect(reloaded.splitCountPriorities && reloaded.detailedPriority == options.detailedPriority)
        #expect(Options().splitCountPriorities == false, "off by default")
    }
}

/// The Words card side: any mix of words used once, twice and three times, plain with word marking off.
struct WordCardTests {
    static let verses = [
        Verse(book: "T", chapter: 1, number: 1, text: "Alpha twice triple."),
        Verse(book: "T", chapter: 1, number: 2, text: "Twice triple beta."),
        Verse(book: "T", chapter: 1, number: 3, text: "Triple gamma."),
    ]

    func cards(_ counts: CardWordCounts, change: (inout Options) -> Void = { _ in }) -> (Documents, [String]) {
        var options = Options()
        options.cardFrontContent = .words
        options.cardWordCounts = counts
        change(&options)
        let documents = Documents(comparison: Comparison(Self.verses), options: options)
        return (documents, documents.flashcards.compactMap { $0.focusWord?.key })
    }

    @Test func countsCombine() {
        #expect(cards(CardWordCounts(1)).1 == ["alpha", "beta", "gamma"])
        #expect(cards(CardWordCounts(2, 3)).1 == ["twice", "triple"])
        #expect(cards(CardWordCounts()).1 == ["alpha", "twice", "triple", "beta", "gamma"], "all three on by default")
        #expect(cards(CardWordCounts(1)).0.flashcards.isEmpty == false)
        var none = CardWordCounts()
        none.once = false; none.twice = false; none.threeTimes = false
        #expect(cards(none).1.isEmpty, "no counts chosen, no cards")
    }

    @Test func plainWithWordMarkingOff() {
        let styled = cards(CardWordCounts(2)) { $0.styleTwice = CountStyle(bold: true); $0.countMarkers = true }.0
        let styledCard = styled.card(.words, flashcard: styled.flashcards[0])
        #expect(styledCard.first?.color == .green && styledCard.first?.bold == true && styledCard.contains { $0.superscripted })
        let plain = cards(CardWordCounts(2)) { $0.styleTwice = CountStyle(bold: true); $0.countMarkers = true; $0.markWords = false }.0
        let plainCard = plain.card(.words, flashcard: plain.flashcards[0])
        #expect(plainCard.allSatisfy { $0.color == .black && $0.background == nil && !$0.bold && !$0.superscripted })
        #expect(plain.card(.words, index: 0).allSatisfy { $0.color == .black && !$0.bold }, "a verse's word list too")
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

/// Settings renamed for clarity show their new names, and saved choices keep working.
struct RenamedLabelTests {
    @Test func renamedLabelsShowAndSave() throws {
        #expect(MarkingSource.words.title == "Rare Word Count")
        #expect(PriorityItem.wordsOnce.title == "Rare Word Count · once")
        #expect(HTMLPreviewMode.styledText.title == "Quick text")
        var options = Options()
        options.priorityOrder = [.words, .phrases]
        let reloaded = try #require(Options.decodingWithDefaults(from: try JSONEncoder().encode(options)))
        #expect(reloaded.priority.prefix(2) == [.words, .phrases])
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

/// The window's subtitle carries the usual summary, so the status bar only shows for anything else.
@MainActor
struct WindowStatusTests {
    @Test func referenceSummaryShowsTheFirstFew() {
        #expect(AppModel.referenceSummary("Ps 23\nJn 3:16") == "Ps 23, Jn 3:16")
        #expect(AppModel.referenceSummary("Ps 23; Jn 3:16\n\nRom 5:8\n1 Cor 13\nGen 1:1") == "Ps 23, Jn 3:16, Rom 5:8 +2 more")
    }

    @Test func subtitleAndStatusBar() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        #expect(model.windowSubtitle.hasPrefix("31102 verses") && !model.showsStatusBar, "the loaded Bible, with no bar")
        model.input = "Jn 3:16\nRom 5:8"
        model.compare()
        await model.finishPendingWork()
        #expect(model.windowSubtitle == "Jn 3:16, Rom 5:8 · 2 verses compared")
        #expect(!model.showsStatusBar)
        model.restoreDefaults()
        #expect(model.showsStatusBar, "notices such as “Settings restored” still show in the bar")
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

/// The word index chooses on its own whether it lists phrases; the Marking tab only sets how they look.
@MainActor
struct PhraseIndexTests {
    @Test func phraseIndexFindsPhrasesWithMarkingOff() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.input = "Gen 1:1\nJn 1:1"
        model.compare()
        await model.finishPendingWork()
        #expect(!model.markPhrases && model.comparison?.unit == .words)
        model.content = .concordance
        model.options.concordanceOfPhrases = true
        #expect(model.activeUnit != .words, "listing phrases needs them found")
        await model.finishPendingWork()
        #expect(model.comparison?.unit != .words, "re-compared to find phrases, with phrase marking still off")
        #expect(!model.markPhrases)
        let documents = Documents(comparison: try #require(model.comparison), options: model.options)
        let concordance = documents.concordance()
        #expect(concordance.phrases && concordance.entries.contains { $0.word.lowercased() == "in the beginning" })
        // Phrase marking is off, so the phrase entries are plain.
        let runs = concordance.entries.map(documents.concordanceRuns)
        #expect(runs.allSatisfy { $0[0].color == .black && $0[0].background == nil })

        model.longestPhraseMinimum = 4
        await model.finishPendingWork()
        #expect(model.comparison?.unit == .longestPhrases(minimum: 4), "the shortest-phrase slider re-compares for the index")
    }

    @Test func markingSwitchesOnlyChangeTheLook() {
        let comparison = Comparison([
            Verse(book: "Genesis", chapter: 1, number: 1, text: "In the beginning God created the heaven and the earth."),
            Verse(book: "John", chapter: 1, number: 1, text: "In the beginning was the Word."),
        ], unit: .longestPhrases())
        var options = Options()
        options.concordanceOfPhrases = true
        options.markPhrases = true
        let marked = Documents(comparison: comparison, options: options)
        let entry = try! #require(marked.concordance().entries.first { $0.word.lowercased() == "in the beginning" })
        #expect(marked.concordanceRuns(entry)[0].background != nil, "marked: the twice highlight")
        options.markPhrases = false
        let plain = Documents(comparison: comparison, options: options)
        #expect(plain.concordance().entries.map(\.word) == marked.concordance().entries.map(\.word), "the same phrases are listed")
        #expect(plain.concordanceRuns(entry)[0].background == nil && plain.concordanceRuns(entry)[0].color == .black)
        // Words likewise follow Rare Word Count.
        options.concordanceOfPhrases = false
        options.markWords = false
        let words = Documents(comparison: comparison, options: options)
        #expect(words.concordance().entries.map(words.concordanceRuns).allSatisfy { $0[0].color == .black })
    }
}
