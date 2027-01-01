import Testing
import Foundation
import AppKit
import PDFKit
@testable import Bible_Verse_Comparer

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

    @Test func keyboardWordStudyMatchesPreviewAndValidatesContext() async throws {
        let model = try await comparedModel("John 3:16\nRomans 5:8")
        model.study("God", inVerse: 1)
        let clicked = try #require(model.studiedWord)
        model.studiedWord = nil
        #expect(model.studyEnteredWord(" God, ", reference: "Rom 5:8") == nil)
        let typed = try #require(model.studiedWord)
        #expect(typed.clickedIn == 1 && typed.key == clicked.key)
        #expect(typed.count == clicked.count)
        #expect(typed.verses.map(\.index) == clicked.verses.map(\.index))
        #expect(model.studyEnteredWord("begotten", reference: "Rom 5:8") != nil)
        #expect(model.studyEnteredWord("God", reference: "Ps 23:1") != nil)
        #expect(model.studyEnteredWord("two words", reference: "") != nil)
        #expect(model.studyEnteredWord("xyzzy", reference: "") != nil)
        #expect(model.studiedWord?.id == typed.id)
        #expect(model.studyEnteredWord("God", reference: "") == nil)
        #expect(model.studiedWord?.clickedIn == nil)
    }

    @Test func readingModeKeepsTheStudyAndExitsForTour() async throws {
        let model = try await comparedModel("Ps 23")
        let original = model.options
        let preview = model.html
        #expect(model.canEnterReadingMode)
        model.readingMode = true
        #expect(model.options == original)
        #expect(model.html == preview)
        #expect(model.input == "Ps 23")
        model.startTour()
        #expect(!model.readingMode)
        #expect(!model.canEnterReadingMode)
    }

    /// The whole Bible compares and previews from one reference, as Verses → Whole Books → Whole Bible
    /// writes it, and undoing puts back the list that was there.
    @Test func wholeBibleComparesAndPreviews() async throws {
        let model = try await comparedModel("Ps 23")
        let start = ContinuousClock.now
        model.useWholeText("Genesis–Revelation")
        await model.finishPendingWork()
        print("PERF whole Bible: compared and previewed in \(ContinuousClock.now - start), markPhrases \(model.markPhrases), format \(model.format)")
        #expect(model.error.isEmpty, "\(model.error)")
        #expect(model.comparison?.verses.count == 31_102)
        #expect(model.ready)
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
        defaults.set("Jude 1:1", forKey: AppModel.Key.input)
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.load(folder, source: .chosen)
        await model.finishPendingWork()
        #expect(model.bibleFolderLabel != "KJV (built in)")

        model.restoreDefaults()
        await model.finishPendingWork()
        #expect(model.bibleFolderLabel == "KJV (built in)")
        #expect(model.bible?.verses.count == 31_102)
        #expect(model.input == "Jude 1:1")
        #expect(model.ready && model.comparedInput == model.input)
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

@Suite("HTML preview")
@MainActor
struct HTMLPreviewTests {
    private func comparedModel(_ input: String, defaults: UserDefaults) async -> AppModel {
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.input = input
        model.compare()
        await model.finishPendingWork()
        return model
    }

    /// The HTML preview's styled text carries the same content as the page, at the HTML text size.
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

    @Test func editsWaitForCompareWhenDisabled() async throws {
        let (model, _) = try await model()
        defer { forgetDefaults(name) }
        model.autoCompare = false
        model.input = "Ps 23"
        await model.finishPendingWork()
        #expect(model.comparison == nil, "nothing is compared until asked")
        #expect(!model.ready)
    }

    /// Without automatic comparing, an edit leaves the last comparison's preview up (settings still
    /// update it) until the list is compared again; exporting waits for that compare.
    @Test func editsKeepTheLastPreviewUntilCompared() async throws {
        let (model, _) = try await model()
        model.autoCompare = false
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
        defaults.set(false, forKey: AppModel.Key.autoCompare)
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
        #expect(model.listCheck == AppModel.ListCheck(references: 1, verses: 6, duplicates: 0, errors: [],
                                                      source: "Ps 23", lines: [0: AppModel.LineNote(text: "6 verses", problem: false)]))
    }

    @Test func comparesByDefault() async throws {
        let (model, _) = try await model()
        defer { forgetDefaults(name) }
        #expect(model.autoCompare)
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

    @Test func manualChoicePersistsUntilReset() async throws {
        let (model, defaults) = try await model()
        defer { forgetDefaults(name) }
        model.autoCompare = false
        let relaunched = AppModel(defaults: defaults)
        #expect(!relaunched.autoCompare)
        relaunched.restoreDefaults()
        #expect(relaunched.autoCompare)
        #expect(AppModel(defaults: defaults).autoCompare)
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

/// Settings renamed for clarity show their new names, and saved choices keep working.
struct RenamedLabelTests {
    @Test func renamedLabelsShowAndSave() throws {
        #expect(MarkingSource.words.title == "Word frequency")
        #expect(PriorityItem.wordsOnce.title == "Word frequency · once")
        var options = Options()
        options.priorityOrder = [.words, .phrases]
        let reloaded = try #require(Options.decodingWithDefaults(from: try JSONEncoder().encode(options)))
        #expect(reloaded.priority.prefix(2) == [.words, .phrases])
    }
}

/// The window's subtitle carries the usual summary, so the status bar only shows for anything else.
@MainActor
struct WindowStatusTests {
    @Test func exportNoticeTracksSuccessfulFilesAndFolders() throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults, bibleFolder: nil)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = folder.appendingPathComponent("Study.pdf")
        #expect(model.lastExportURL == nil && model.exportNotice == nil)
        model.exportCompleted(at: file, format: .pdf, images: 0)
        #expect(model.lastExportURL == file)
        #expect(model.exportNotice?.contains("Study.pdf") == true)
        model.dismissExportNotice()
        #expect(model.exportNotice == nil && model.lastExportURL == file)
        model.exportCompleted(at: folder, format: .svg, images: 3)
        #expect(model.lastExportURL == folder)
        #expect(model.exportNotice?.contains("3 SVG images") == true)
        model.revealLastExport()
        #expect(model.lastExportURL == nil && model.exportNotice == nil)
        #expect(model.error.contains(folder.lastPathComponent))
    }

    @Test func referencesAreCounted() {
        #expect(AppModel.referenceCount("Ps 23\nJn 3:16") == 2)
        #expect(AppModel.referenceCount("Ps 23; Jn 3:16\n\nRom 5:8\n1 Cor 13\nGen 1:1") == 5)
    }

    @Test func subtitleNamesTheTitleWhenThereIsOne() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.input = "Ps 23:1"
        model.options.titlePage = true
        model.options.title = "Shepherd"
        model.compare()
        await model.finishPendingWork()
        #expect(model.windowSubtitle == "Shepherd · 1 verse compared")
    }

    /// Beside the verse list (which shows the counts and notes), the subtitle is only the list's name.
    @Test func subtitleBesideTheListLeavesOutTheCounts() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.input = "Jn 3:16\nRom 5:8\nJn 3:16"
        model.compare()
        await model.finishPendingWork()
        #expect(model.windowSubtitleBesideList == "")
        #expect(model.comparedNotes == "1 duplicate removed")
        model.options.titlePage = true
        model.options.title = "Love"
        #expect(model.windowSubtitleBesideList == "Love")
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
        #expect(model.windowSubtitle == "2 references · 2 verses compared")
        #expect(!model.showsStatusBar)
        model.restoreDefaults()
        #expect(model.showsStatusBar, "notices such as “Settings restored” still show in the bar")
    }
}

/// File → Open List, Save List and Open Recent List.
@MainActor
struct VerseListFileTests {
    func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Lists-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test func nativeStudyRoundTrip() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let directory = try folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("Grace.vstudy")
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.use(.asv)
        await model.finishPendingWork()
        model.input = "Rom 5:8\nJn 3:16\nRom 5:8\n"
        model.options.verseNotes = ["Romans 5:8": "Study note", "Genesis 1:1": "Private"]
        model.addWordList(named: "Keywords", entries: ["love"])
        model.content = .flashcards
        model.format = .anki
        model.options.ankiFrontSize = 32
        model.filename = "Grace cards"
        model.limitVerses = true
        model.verseLimit = 1
        model.limitComparesWholeList = true
        model.markPhrases = true
        let image = directory.appendingPathComponent("page.svg")
        try Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20"><rect width="20" height="20" fill="red"/></svg>"#.utf8).write(to: image)
        model.options.backgroundImage = try model.backgroundStore.importImage(from: image)
        await model.finishPendingWork()
        model.saveStudy(to: file)
        let original = try StudyFile.read(file)
        #expect(original.options.verseNotes == ["Romans 5:8": "Study note"])
        #expect(original.modified >= original.created)
        model.backgroundStore.removeUnused(keeping: [])
        model.use(.kjv)
        await model.finishPendingWork()
        model.input = "Gen 1:1"
        model.content = .verses
        model.format = .html
        model.filename = "Other"
        model.limitVerses = false
        model.markPhrases = false
        model.options = Options()
        model.options.verseNotes = ["Genesis 1:1": "Personal"]
        model.openList(at: file)
        await model.finishPendingWork()
        #expect(model.error.isEmpty)
        #expect(model.ready && model.translation == .asv)
        #expect(model.input == original.references)
        #expect(model.content == .flashcards && model.format == .anki)
        #expect(model.filename == "Grace cards" && model.options.ankiFrontSize == 32)
        #expect(model.limitVerses && model.verseLimit == 1 && model.limitComparesWholeList)
        #expect(model.markPhrases && model.options.wordLists == original.options.wordLists)
        #expect(model.options.verseNotes == original.options.verseNotes)
        let background = try #require(model.options.backgroundImage.flatMap(model.backgroundStore.url(for:)))
        #expect(try Data(contentsOf: background) == Data(contentsOf: image))
        model.input = "Romans 5:8"
        model.saveStudy()
        let updated = try StudyFile.read(file)
        #expect(updated.created == original.created && updated.references == "Romans 5:8")
        let text = directory.appendingPathComponent("List.txt")
        model.saveList(to: text)
        #expect(model.studyFile == file && model.listFile == nil)
        model.openList(at: text)
        await model.finishPendingWork()
        #expect(model.studyFile == nil && model.options.verseNotes == ["Genesis 1:1": "Personal"])
        #expect(model.options.wordLists.isEmpty)
    }

    @Test func invalidStudyLeavesCurrentWorkIntact() throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let directory = try folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("Invalid.vstudy")
        let model = AppModel(defaults: defaults, bibleFolder: nil)
        model.input = "Ps 23"
        for bytes in [Data("bad file".utf8), try PropertyListEncoder().encode(["version": 99])] {
            try bytes.write(to: file)
            model.openStudy(at: file)
            #expect(!model.error.isEmpty && model.input == "Ps 23" && model.studyFile == nil)
            model.saveList(to: file)
            #expect(try Data(contentsOf: file) == bytes)
        }
    }

    @Test func savedListsOpenAgainAndAreRemembered() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()

        model.input = "Ps 23\nJn 3:16\n"
        let study = folder.appendingPathComponent("Study.txt")
        model.saveList(to: study)
        #expect(try String(contentsOf: study, encoding: .utf8) == "Ps 23\nJn 3:16\n")
        #expect(model.listFile == study && model.status == "Saved Study.txt")

        model.input = "Rom 5:8"
        model.saveList()
        #expect(try String(contentsOf: study, encoding: .utf8) == "Rom 5:8\n", "Save writes to the same file again")

        let other = folder.appendingPathComponent("Other.txt")
        try Data("Gen 1:1\n1 Jn 4:10".utf8).write(to: other)
        model.openList(at: other)
        await model.finishPendingWork()
        #expect(model.input == "Gen 1:1\n1 Jn 4:10" && model.comparedInput == model.input, "an opened list is compared")
        #expect(model.recentLists.map(\.name) == ["Other.txt", "Study.txt"], "newest first, each once")

        // Remembered across launches, and kept by Restore Default Settings.
        model.restoreDefaults()
        let relaunched = AppModel(defaults: defaults, bibleFolder: nil)
        #expect(relaunched.recentLists.map(\.name) == ["Other.txt", "Study.txt"])
        relaunched.openRecentList(relaunched.recentLists[1])
        #expect(relaunched.input == "Rom 5:8")

        // A file that's gone is taken off the menu.
        try FileManager.default.removeItem(at: other)
        relaunched.openRecentList(try #require(relaunched.recentLists.first { $0.name == "Other.txt" }))
        #expect(relaunched.recentLists.map(\.name) == ["Study.txt"] && relaunched.error.contains("Other.txt"))
        relaunched.clearRecentLists()
        #expect(AppModel(defaults: defaults, bibleFolder: nil).recentLists.isEmpty)
    }

    @Test func recentListsKeepTheLatestFew() throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(defaults: defaults, bibleFolder: nil)
        for number in 1...10 { model.saveList(to: folder.appendingPathComponent("List \(number).txt")) }
        #expect(model.recentLists.count == AppModel.recentListLimit)
        #expect(model.recentLists.first?.name == "List 10.txt" && model.recentLists.last?.name == "List 3.txt")
    }

    @Test func picturesAreNotOpenedAsLists() throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(defaults: defaults, bibleFolder: nil)
        let before = model.input
        let picture = folder.appendingPathComponent("photo.png")
        try Data([0x89, 0x50, 0x4E, 0x47, 0x00, 0x00]).write(to: picture)
        model.openList(at: picture)
        #expect(model.input == before && model.error.contains("photo.png") && model.recentLists.isEmpty)
    }
}

@Suite("Undoing settings changes")
@MainActor
struct SettingsUndoTests {
    private func model() -> (AppModel, UndoManager) {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        forgetDefaults(name)
        let model = AppModel(defaults: UserDefaults(suiteName: name)!, bibleFolder: nil)
        let undo = UndoManager()
        // One group per change, as each click in the window would be.
        undo.groupsByEvent = false
        model.undoManager = undo
        return (model, undo)
    }

    @Test func aChangeCanBeUndoneAndRedone() {
        let (model, undo) = model()
        undo.beginUndoGrouping()
        model.options.countMarkers = true
        undo.endUndoGrouping()
        #expect(undo.canUndo && undo.undoActionName == "Change Settings")
        undo.undo()
        #expect(!model.options.countMarkers)
        #expect(undo.canRedo)
        undo.redo()
        #expect(model.options.countMarkers)
    }

    @Test func quickChangesAreOneStep() {
        let (model, undo) = model()
        undo.beginUndoGrouping()
        // Like a slider being dragged.
        for opacity in stride(from: 0.9, through: 0.3, by: -0.1) { model.options.highlightOpacity = opacity }
        undo.endUndoGrouping()
        undo.undo()
        #expect(model.options.highlightOpacity == 1)
        #expect(!undo.canUndo)
    }

    @Test func markingPhrasesIsUndoneToo() {
        let (model, undo) = model()
        undo.beginUndoGrouping()
        model.markPhrases = true
        undo.endUndoGrouping()
        #expect(model.options.markPhrases)
        undo.undo()
        #expect(!model.markPhrases && !model.options.markPhrases)
    }
}

@Suite("Marking styles")
@MainActor
struct MarkingStyleTests {
    private func model() -> AppModel {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        forgetDefaults(name)
        return AppModel(defaults: UserDefaults(suiteName: name)!, bibleFolder: nil)
    }

    @Test func defaultsAreTheStandardStyle() {
        #expect(model().currentMarkingStyle?.name == "Standard")
    }

    @Test func applyingAStyleChangesOnlyTheMarking() throws {
        let model = model()
        model.options.pdfSize = 17
        let print = MarkingStyle.builtIn.first { $0.name.hasPrefix("Print") }!
        model.applyMarkingStyle(print)
        #expect(!model.options.useColors && model.options.countMarkers)
        let phrases = model.options.phraseMarking
        #expect([phrases.styleTwice, phrases.styleThreeTimes, phrases.styleFourTimes].allSatisfy { $0.bookends.enabled },
                "shared phrases are bookended, so they stand out without color")
        #expect(!model.options.styleTwice.bookends.enabled, "words aren't")
        #expect(model.options.pdfSize == 17, "output settings aren't part of a style")
        #expect(model.currentMarkingStyle?.id == print.id)
        model.options.markerStyle = .letters
        #expect(model.currentMarkingStyle == nil, "a changed marking is custom")
        let nearest = try #require(model.nearestMarkingStyle)
        #expect(nearest.style.id == print.id && nearest.changes == ["occurrence markers"], "and says what changed from which style")
        #expect(QuickSetup.all.first { $0.name == "Print" }?.style.id == print.id, "Quick setup's Print is the Print style")
    }

    @Test func savedStylesSurviveRelaunchAndCanBeDeleted() async {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        forgetDefaults(name)
        let first = AppModel(defaults: UserDefaults(suiteName: name)!, bibleFolder: nil)
        first.options.colorStyle = .highlight
        first.options.styleTwice.bold = true
        first.saveMarkingStyle(named: "Quiz night")
        #expect(first.currentMarkingStyle?.name == "Quiz night")
        let second = AppModel(defaults: UserDefaults(suiteName: name)!, bibleFolder: nil)
        #expect(second.markingStyles.count == 1)
        let saved: MarkingStyle = second.markingStyles[0]
        #expect(saved.name == "Quiz night")
        second.applyMarkingStyle(saved)
        #expect(second.options.colorStyle == .highlight && second.options.styleTwice.bold)
        second.deleteMarkingStyle(saved.id)
        #expect(second.markingStyles.isEmpty)
    }

    @Test func aStyleDoesNotSwitchPhraseMarking() {
        let model = model()
        model.markPhrases = true
        model.applyMarkingStyle(MarkingStyle.builtIn[0])
        #expect(model.options.markPhrases && model.markPhrases)
    }
}

@Suite("Example lists")
@MainActor
struct ExampleListTests {
    @Test func anExampleReplacesTheListUndoably() {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        forgetDefaults(name)
        let model = AppModel(defaults: UserDefaults(suiteName: name)!, bibleFolder: nil)
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.undoManager = undo
        model.input = "Ps 117"
        undo.beginUndoGrouping()
        model.useExample(AppModel.examples[1].list)
        undo.endUndoGrouping()
        #expect(model.input.hasPrefix("Genesis 1:1"))
        undo.undo()
        #expect(model.input == "Ps 117")
        undo.redo()
        #expect(model.input.hasPrefix("Genesis 1:1"))
    }

    @Test func everyExampleReadsWithoutErrors() {
        for example in AppModel.examples {
            let selection = bundledBible.select(example.list)
            #expect(selection.errors.isEmpty, "\(example.title)")
            #expect(selection.verses.count >= 4, "\(example.title)")
        }
    }
}

@Suite("Faster previews")
@MainActor
struct FasterPreviewTests {
    /// While a slider is dragged the preview waits, and it's drawn once when the slider is let go.
    @Test func previewWaitsForTheSliderToBeLetGo() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.input = "Ps 23"
        model.compare()
        await model.finishPendingWork()
        let before = model.html

        model.adjusting = true
        model.options.colorStyle = .highlight
        model.options.highlightOpacity = 0.5
        await model.finishPendingWork()
        #expect(model.html == before, "nothing is redrawn while dragging")

        model.adjusting = false
        await model.finishPendingWork()
        #expect(model.html != before, "let go: drawn once with the new settings")
        #expect(model.html.contains("0.50)"), "the half-transparent highlight is in the new preview")
    }

    /// A long list of flash cards shows its first cards straight away; the limit writes only those.
    @Test func aQuickFirstDrawWritesOnlyTheFirstCards() throws {
        let comparison = Comparison(bundledBible.select("Ps 119:1-60").verses)
        var options = Options()
        options.flashcards = true; options.flashcardCustomPage = true
        var documents = Documents(comparison: comparison, options: options)
        documents.verseLimit = 5
        #expect(PDFDocument(data: try documents.pdf().data)?.pageCount == 10, "five cards, front and back")
        documents.verseLimit = nil
        #expect(PDFDocument(data: try documents.pdf().data)?.pageCount == 120)
    }
}
