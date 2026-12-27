import Testing
import Foundation
import AppKit
import PDFKit
@testable import Bible_Verse_Comparer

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

    /// Options indexing the words of the second of two lists (the first styles only).
    private func wordListOptions() -> Options {
        var options = Options()
        options.wordLists = [
            WordList(name: "Other", entries: ["world"], color: .cyan),
            WordList(name: "Gospel", entries: ["Love", "hated", "gave", "only begotten Son", "propitiation", "loved"], color: .yellow),
        ]
        options.wordLists[1].enabled = false
        // The index uses the lists that are on, except Style Only ones; choosing one switches it on.
        options.setUsesList(options.wordLists[1].id, true)
        options.setUsesList(options.wordLists[0].id, false)
        options.indexEntries = .wordLists
        return options
    }

    @Test func wordListIndexListsTheChosenListsWordsInTheVerses() throws {
        let docs = Documents(comparison: Self.sample, options: wordListOptions())
        let concordance = docs.concordance()
        #expect(concordance.title == "Gospel Index")
        // Matched by spelling: "Love" in the list finds "love" in 1 John 4:10; "hated" isn't in the verses.
        #expect(concordance.entries.map(\.word) == ["gave", "Love", "loved", "only begotten Son", "propitiation"])
        #expect(concordance.sections.map(\.title) == ["G", "L", "O", "P"], "one A–Z index")
        let loved = try entry("loved", in: concordance)
        #expect(docs.concordanceReferences(loved) == "John 3:16; 1 John 4:10 (×2)")
        #expect(docs.concordanceReferences(try entry("only begotten Son", in: concordance)) == "John 3:16", "a listed phrase matches its words in a row")
        #expect(concordance.summary == "5 words from Gospel · \(concordance.totalWords) occurrences · 4 verses")
        // Plain bold, without the list's color.
        let runs = docs.concordanceRuns(loved)
        #expect(runs.first?.bold == true && runs.first?.list == nil && runs.first?.background == nil)
    }

    @Test func wordListIndexCombinesTheChosenLists() throws {
        var options = wordListOptions()
        options.wordLists.append(WordList(name: "Places", entries: ["world", "Jerusalem"], color: .green))
        options.setUsesList(options.wordLists[2].id, true)
        options.setUsesList(options.wordLists[0].id, true)
        let concordance = Documents(comparison: Self.sample, options: options).concordance()
        // The names joined as the Mac's language joins a list ("Other, Gospel and Places").
        let joined = ListFormatter.localizedString(byJoining: ["Other", "Gospel", "Places"])
        #expect(concordance.title == "\(joined) Index")
        // One A–Z index; "world" is in two lists but listed once, and Jerusalem isn't in the verses.
        #expect(concordance.entries.map(\.word) == ["gave", "Love", "loved", "only begotten Son", "propitiation", "world"])
        #expect(options.usedListsName == joined)
        // Flash cards use the same lists.
        #expect(options.usedListIndices == [0, 1, 2])
    }

    @Test func wordListIndexFollowsSameWord() throws {
        var options = wordListOptions()
        options.wordLists[1].entries = ["love"]
        let forms = Comparison(Self.sample.verses.map(\.verse), matching: .forms)
        let concordance = Documents(comparison: forms, options: options).concordance()
        // With word forms, "love" also finds "loved" (three times) as well as "love" (twice).
        let love = try #require(concordance.entries.first)
        #expect(love.word == "love (loved)")
        #expect(love.count == 5)
        // By spelling it's only "love" (Romans 5:8, 1 John 4:10).
        #expect(Documents(comparison: Self.sample, options: options).concordance().entries.map(\.count) == [2])
    }

    @Test func wordListIndexCSVAndChoices() {
        let data = Documents(comparison: Self.sample, options: wordListOptions()).concordanceCSV()
        let lines = String(decoding: data, as: UTF8.self).dropFirst().components(separatedBy: "\r\n").filter { !$0.isEmpty }
        #expect(lines.first == "Word,Occurrences,Verses,References")
        #expect(lines.contains("loved,3,2,John 3:16; 1 John 4:10 (×2)"))
        // No list chosen says so.
        var options = wordListOptions()
        options.setUsesList(options.wordLists[1].id, false)
        let empty = Documents(comparison: Self.sample, options: options).concordance()
        #expect(empty.entries.isEmpty && empty.summary.hasPrefix("No word lists are chosen"))
        options.wordLists = []
        #expect(Documents(comparison: Self.sample, options: options).concordance().entries.isEmpty)
    }

    @Test func styleOnlyListsAreLeftOutOfTheIndex() {
        var options = wordListOptions()
        #expect(options.wordLists[0].enabled && options.wordLists[0].styleOnly)
        #expect(options.usedLists.map(\.name) == ["Gospel"])
        // Switched off, a list is in nothing; switched on again it's back in the index.
        options.wordLists[1].enabled = false
        #expect(options.usedLists.isEmpty)
        options.wordLists[0].styleOnly = false
        #expect(options.usedLists.map(\.name) == ["Other"])
        // Saved with the list.
        let saved = try? PropertyListDecoder().decode(WordList.self, from: PropertyListEncoder().encode(options.wordLists[1]))
        #expect(saved?.styleOnly == false)
        var styleOnly = options.wordLists[1]
        styleOnly.styleOnly = true
        #expect((try? PropertyListDecoder().decode(WordList.self, from: PropertyListEncoder().encode(styleOnly)))?.styleOnly == true)
    }

    @Test func aChoiceSavedBeforeStyleOnlyBecomesStyleOnly() throws {
        var options = Options()
        options.wordLists = [
            WordList(name: "Chosen", entries: ["world"], color: .cyan),
            WordList(name: "Not chosen", entries: ["love"], color: .yellow),
            WordList(name: "Off", entries: ["gave"], color: .green),
        ]
        options.wordLists[2].enabled = false
        // Settings from before: Used in chose only the first list.
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(options)) as? [String: Any])
        json["savedCardWordLists"] = [options.wordLists[0].id.uuidString]
        var old = try JSONDecoder().decode(Options.self, from: JSONSerialization.data(withJSONObject: json))
        old.adoptSavedListChoice()
        #expect(old.wordLists.map(\.styleOnly) == [false, true, false], "the list that was on but not chosen styles only")
        #expect(old.usedLists.map(\.name) == ["Chosen"])
        // Done once: the old choice isn't saved again.
        let again = try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any]
        #expect(again?["savedCardWordLists"] == nil)
    }

    @Test func indexEntriesChoiceIsSavedAndOldStudiesOpen() throws {
        var options = Options()
        options.indexEntries = .wordLists
        #expect(!options.concordanceOfPhrases)
        let decoded = try PropertyListDecoder().decode(Options.self, from: PropertyListEncoder().encode(options))
        #expect(decoded.indexEntries == .wordLists)
        options.indexEntries = .phrases
        #expect(options.concordanceOfPhrases && !options.concordanceOfWordLists)
        #expect(Options().indexEntries == .words)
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
        // Each reference is in a span naming its verse (for the app's preview).
        #expect(html.contains("(3): <span data-verse=\"0\">John 3:16</span>; <span data-verse=\"3\">1 John 4:10</span> (×2)"))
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

    @Test func aReferenceInTheIndexOpensItsVerse() async throws {
        let (defaults, name) = try freshDefaults()
        defer { forgetDefaults(name) }
        let model = await comparedModel("Jn 3:16\nRom 5:8", defaults: defaults)
        model.content = .concordance
        model.format = .csv
        await model.finishPendingWork()
        model.openVerseFromIndex(1)
        await model.finishPendingWork()
        #expect(model.content == .verses && model.format == .html, "CSV isn't a verses format, so it opens as HTML")
        #expect(model.previewRequest?.action == .verse(1), "the jump is made once the verses are shown")
    }

    @Test func theIndexBarKnowsItsLetters() async throws {
        let (defaults, name) = try freshDefaults()
        defer { forgetDefaults(name) }
        let model = await comparedModel("Jn 3:16", defaults: defaults)
        model.content = .concordance
        model.refresh(immediately: true)
        await model.finishPendingWork()
        #expect(model.indexSections.first == "B" && model.indexSections.contains("W"), "\(model.indexSections)")
        #expect(model.indexIsClickable)
        model.goToIndexSection(2)
        #expect(model.previewRequest?.action == .section(2))
    }

    @Test func formatsDependOnContent() {
        #expect(ExportContent.verses.formats == [.html, .pdf, .rtf, .png, .svg])
        #expect(ExportContent.flashcards.formats == [.pdf, .anki, .png, .svg])
        #expect(ExportContent.concordance.formats == [.html, .pdf, .rtf, .csv, .png, .svg])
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
        var options = Options.classicPhrases
        options.concordanceOfPhrases = true
        let documents = Documents(comparison: Comparison(Self.verses, unit: .longestPhrases()), options: options)
        let html = String(decoding: documents.concordanceHTML(), as: UTF8.self)
        #expect(html.contains("<h1>Phrase Index</h1>"))
        #expect(html.contains("in the beginning</strong>"))
        #expect(html.contains("background-color:#ffd6a5"), "shared twice: the twice highlight")
        let csv = String(decoding: documents.concordanceCSV(), as: UTF8.self)
        #expect(csv.hasPrefix("\u{FEFF}Phrase,Occurrences,Verses,References"))
        #expect(csv.contains("in the beginning,2,2,Test 1:1; Test 1:2"))
        #expect(documents.concordanceAttributed().string.hasPrefix("Phrase Index"))
        #expect(Concordance(documents.comparison).summary.hasPrefix("2 phrases · 4 occurrences"))
    }
}

/// The word index chooses on its own whether it lists phrases; the Style tab only sets how they look.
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
        var options = Options.classicPhrases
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

@Suite("Filtering and linking the word index")
struct ConcordanceFilterTests {
    @Test func theFilterKeepsMatchingEntries() {
        var options = Options()
        options.concordanceFilter = "LOV"
        let concordance = Documents(comparison: ConcordanceTests.sample, options: options).concordance()
        #expect(concordance.entries.map(\.word) == ["love", "loved"], "\(concordance.entries.map(\.word))")
        #expect(concordance.summary.hasPrefix("2 words containing “LOV”"))
    }

    @Test func aBlankFilterListsEverything() {
        var options = Options()
        options.concordanceFilter = "  "
        #expect(Documents(comparison: ConcordanceTests.sample, options: options).concordance().entries.count
                == Documents(comparison: ConcordanceTests.sample, options: Options()).concordance().entries.count)
    }

    @Test func referencesNameTheirVersesWithoutDeadLinks() {
        let documents = Documents(comparison: ConcordanceTests.sample, options: Options())
        let html = String(decoding: documents.concordanceHTML(), as: UTF8.self)
        #expect(html.contains("<span data-verse=\"1\">John 3:17</span>"))
        #expect(!html.contains("href=\"#verse-"), "the saved index has no verses to link to")
        let preview = documents.concordanceAttributed(links: true)
        var links = 0, sections = 0
        preview.enumerateAttribute(.link, in: NSRange(location: 0, length: preview.length)) { value, _, _ in if value != nil { links += 1 } }
        preview.enumerateAttribute(.sectionAnchor, in: NSRange(location: 0, length: preview.length)) { value, _, _ in if value != nil { sections += 1 } }
        #expect(links > 0 && sections > 0)
        let rtf = documents.concordanceAttributed()
        var rtfLinks = 0
        rtf.enumerateAttribute(.link, in: NSRange(location: 0, length: rtf.length)) { value, _, _ in if value != nil { rtfLinks += 1 } }
        #expect(rtfLinks == 0, "the RTF export has no links")
    }
}
