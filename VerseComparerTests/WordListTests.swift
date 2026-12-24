import Testing
import Foundation
import AppKit
import PDFKit
@testable import Bible_Verse_Comparer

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

    @Test func bookendsSurroundEachWordAndWholePhrase() throws {
        var list = WordList(name: "Test", entries: ["For", "God", "the world"], color: Self.yellow)
        var settings = options([list])
        settings.showWordReferences = false
        settings.useColors = false
        #expect(!list.bookends.enabled)
        list.bookends.enabled = true
        settings.wordLists = [list]
        let standard = Documents(comparison: Self.comparison, options: settings)
        let verse = standard.verse(0).map(\.text).joined()
        #expect(verse.contains("[For] [God]"))
        #expect(verse.contains("loved [the world],"))
        #expect(standard.card(.words, index: 0).map(\.text).joined().contains("[For] [God]"))

        list.bookends.opening = "<<"
        list.bookends.closing = ">>"
        list.superscriptText = "A"
        let data = try PropertyListEncoder().encode(list)
        settings.wordLists = [try PropertyListDecoder().decode(WordList.self, from: data)]
        let custom = Documents(comparison: Self.comparison, options: settings)
        #expect(custom.verse(0).map(\.text).joined().contains("<<the world>>A,"))
        #expect(String(decoding: custom.html(), as: UTF8.self).contains("&gt;&gt;<sup>A</sup>"))
        list.bookends.enabled = false
        #expect(list.bookends.opening == "<<")
        settings.wordLists = [list]
        let disabled = Documents(comparison: Self.comparison, options: settings)
        #expect(disabled.verse(0).map(\.text).joined().contains("loved the worldA,"))
    }

    @Test func customMarkersFollowEachMatchEvenWithoutColors() throws {
        var list = WordList(name: "Custom", entries: ["For", "God", "the world"], color: Self.yellow)
        list.superscriptText = "<A>"
        list.subscriptText = "x&y"
        let data = try PropertyListEncoder().encode(list)
        let saved = try PropertyListDecoder().decode(WordList.self, from: data)
        var settings = options([saved])
        settings.useColors = false
        settings.showWordReferences = false
        let documents = Documents(comparison: Self.comparison, options: settings)
        let runs = documents.verse(0)
        #expect(runs.filter(\.superscripted).map(\.text) == ["<A>", "<A>", "<A>"])
        #expect(runs.filter(\.subscripted).map(\.text) == ["x&y", "x&y", "x&y"])
        #expect(runs.allSatisfy { $0.list == nil })
        #expect(runs.map(\.text).joined().contains("the world<A>x&y,"))
        let html = String(decoding: documents.html(), as: UTF8.self)
        #expect(html.contains("<sup>&lt;A&gt;</sup><sub>x&amp;y</sub>"))
        let card = documents.card(.verseText, index: 0)
        #expect(card.filter(\.superscripted).count == 3)
        let text = documents.attributed(runs, size: 12)
        for (value, positive) in [("<A>", true), ("x&y", false)] {
            let index = (text.string as NSString).range(of: value).location
            let offset = try #require(text.attribute(.baselineOffset, at: index, effectiveRange: nil) as? NSNumber)
            #expect(positive ? offset.doubleValue > 0 : offset.doubleValue < 0)
        }
        settings.wordLists[0].enabled = false
        #expect(!Documents(comparison: Self.comparison, options: settings).verse(0).contains { $0.small })
    }

    @Test func sharedColorsKeepSeparateListMarkers() {
        var first = WordList(name: "First", entries: ["God"], color: Self.yellow)
        var other = WordList(name: "Other", entries: ["God", "world"], color: Self.aqua)
        first.superscriptText = "A"
        other.sharesColorWith = first.id
        other.subscriptText = "B"
        var settings = options([first, other])
        settings.showWordReferences = false
        let documents = Documents(comparison: Self.comparison, options: settings)
        #expect(documents.verse(0).filter(\.small).map(\.text) == ["A", "B"])
        #expect(documents.card(.words, index: 0).filter(\.small).map(\.text) == ["A", "B"])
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

    /// A list set to color text colors its words (a pale color darkened to read on white) instead of
    /// highlighting them, in every format.
    @Test func listsCanColorTheTextInstead() {
        var love = WordList(name: "Love", entries: ["loved"], color: Self.yellow)
        love.colorStyle = .text
        let options = options([love])
        let documents = Documents(comparison: Self.comparison, options: options)
        guard let loved = documents.verse(0).first(where: { $0.text == "loved" }) else { Issue.record("no run for “loved”"); return }
        let index = documents.colorIndex(of: loved)
        #expect(index == RunColor.allCases.count, "the list's own text color, above the word's count color")
        let color = documents.textColors[index]
        #expect(color == Options.readableOnWhite(Self.yellow))
        #expect(documents.background(for: loved) == nil, "no highlight")

        let html = String(decoding: documents.html(), as: UTF8.self)
        #expect(html.contains("color:\(hex(color))\">loved"))
        #expect(!html.contains("background-color:#ffec69"))
        let text = documents.attributed(documents.verse(0), size: 12)
        let range = (text.string as NSString).range(of: "loved")
        #expect(text.attribute(.foregroundColor, at: range.location, effectiveRange: nil) as? NSColor == color)
        #expect(text.attribute(.backgroundColor, at: range.location, effectiveRange: nil) == nil)
        let rtf = String(decoding: documents.rtf(), as: UTF8.self)
        let c = color.usingColorSpace(.sRGB)!
        #expect(rtf.contains("\\red\(Int((c.redComponent * 255).rounded()))\\green\(Int((c.greenComponent * 255).rounded()))\\blue\(Int((c.blueComponent * 255).rounded()));"))
        #expect((try? documents.pdf()) != nil)
    }

    /// Each list chooses for itself; a list sharing another's color follows that list's choice.
    @Test func eachListChoosesTextOrBackground() throws {
        var love = WordList(name: "Love", entries: ["loved"], color: Self.yellow)
        love.colorStyle = .text
        let world = WordList(name: "World", entries: ["world"], color: Self.yellow)
        var options = options([love, world])
        var documents = Documents(comparison: Self.comparison, options: options)
        let verse = documents.verse(0)
        let loved = try #require(verse.first { $0.text == "loved" })
        let worldRun = try #require(verse.first { $0.text == "world" })
        #expect(documents.colorIndex(of: loved) == RunColor.allCases.count)
        #expect(documents.background(for: loved) == nil)
        #expect(documents.colorIndex(of: worldRun) == worldRun.color.rawValue, "World still highlights")
        #expect(documents.background(for: worldRun) != nil)

        options.wordLists[1].sharesColorWith = love.id
        documents = Documents(comparison: Self.comparison, options: options)
        let shared = try #require(documents.verse(0).first { $0.text == "world" })
        #expect(documents.colorIndex(of: shared) == RunColor.allCases.count + 1, "follows Love, whose color it shares")
        #expect(documents.background(for: shared) == nil)
    }

    /// Lists saved before the choice existed still load, and highlight as they did.
    @Test func listsSavedBeforeTheChoiceStillHighlight() throws {
        var list = WordList(name: "Old", entries: ["God"], color: Self.yellow)
        list.colorStyle = nil
        let saved = try JSONEncoder().encode([list])
        #expect(!String(decoding: saved, as: UTF8.self).contains("colorStyle"))
        let loaded = try JSONDecoder().decode([WordList].self, from: saved)
        #expect(loaded == [list])
        #expect(!options(loaded).colorsText(ofList: 0))
    }

    @Test func paleColorsAreDarkenedToReadAsText() {
        let dark = NSColor(srgbRed: 0.1, green: 0.2, blue: 0.6, alpha: 1)
        #expect(Options.readableOnWhite(dark) == dark, "a dark color is kept as chosen")
        let yellow = Options.readableOnWhite(Self.yellow).usingColorSpace(.sRGB)!
        #expect(yellow.redComponent < 0.9 && yellow.redComponent > 0.4, "yellow is darkened, not turned black")
        #expect(Options.readableOnWhite(Self.yellow.withAlphaComponent(0.3)).alphaComponent == 1, "text is solid")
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
        #expect(try contains("Body Parts", "hand") && contains("Body Parts", "heart") && contains("Body Parts", "eyes"))
        #expect(try contains("Animals", "lamb") && contains("Animals", "lions") && contains("Animals", "dove") && contains("Animals", "serpent"))
        // Words that are mostly verbs in the KJV are left out.
        #expect(try !contains("Animals", "bear") && !contains("Animals", "fly") && !contains("Animals", "sow"))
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

    @Test func listsAddedInLaterVersionsAreOfferedOnce() async throws {
        // Someone who started with 1.0: the first six lists were added at first launch, and one removed.
        let (_, defaults, name) = try freshModel()
        defer { forgetDefaults(name) }
        let old = AppModel(defaults: defaults, bibleFolder: nil)
        for list in WordList.firstBuiltInNames.dropFirst() { if let made = WordList.builtInList(list, color: .yellow) { old.options.wordLists.append(made) } }
        defaults.set(true, forKey: AppModel.Key.builtInWordListsAdded)
        await old.finishPendingWork()

        let updated = AppModel(defaults: defaults, bibleFolder: nil, preloadsWordLists: true)
        let lists = updated.options.wordLists.compactMap(\.builtIn)
        // Body Parts and Animals are new to them, switched off; Place Names, which they removed, stays removed.
        #expect(lists.suffix(2) == ["Body Parts", "Animals"])
        #expect(!lists.contains("Place Names"))
        #expect(updated.options.wordLists.filter { $0.builtIn == "Animals" }.allSatisfy { !$0.enabled })

        // Removing Animals now sticks too.
        updated.removeWordList(try #require(updated.options.wordLists.first { $0.builtIn == "Animals" }).id)
        await updated.finishPendingWork()
        let relaunched = AppModel(defaults: defaults, bibleFolder: nil, preloadsWordLists: true)
        #expect(!relaunched.options.wordLists.contains { $0.builtIn == "Animals" })
        await relaunched.finishPendingWork()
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

extension WordListTests {
    /// Options marking only word lists: no counts, phrases, unique ends, references or colors.
    func listOnly(_ lists: [WordList]) -> Options {
        var settings = options(lists)
        settings.useColors = false
        settings.markWords = false
        settings.markPhrases = false
        settings.showWordReferences = false
        settings.uniqueBeginning.enabled = false
        settings.uniqueEnding.enabled = false
        return settings
    }

    @Test func listsBoldItalicizeAndUnderlineTheirWords() throws {
        var list = WordList(name: "Bold", entries: ["God", "the world"], color: Self.yellow)
        list.style.bold = true
        list.style.underline = true
        // Saved and opened again, the style is kept; a plain list stays plain.
        let saved = try PropertyListDecoder().decode(WordList.self, from: PropertyListEncoder().encode(list))
        #expect(saved.style == list.style)
        #expect(WordList(name: "Plain", entries: [], color: Self.yellow).style == WordList.Style())
        // Marked even with colors off.
        let documents = Documents(comparison: Self.comparison, options: listOnly([saved]))
        let runs = documents.verse(0)
        let god = try #require(runs.first { $0.text == "God" })
        #expect(god.bold && god.dottedUnderline && !god.italic && !god.doubleUnderline)
        #expect(runs.contains { $0.text == " " && $0.dottedUnderline }, "the underline runs on under “the world”")
        #expect(!(runs.first { $0.text == "loved" }?.bold ?? true))
        #expect(String(decoding: documents.html(), as: UTF8.self).contains("underline dotted"))
    }

    @Test func listsNumberTheirWordsByOccurrences() {
        var list = WordList(name: "Counted", entries: ["God", "the world"], color: Self.yellow)
        list.style.occurrences = true
        let documents = Documents(comparison: Self.comparison, options: listOnly([list]))
        let runs = documents.verse(0)
        #expect(runs.map(\.text).joined() == "For God2 so loved the world1, that he gave.", "God is in both verses, “the world” once")
        #expect(runs.first { $0.text == "2" }?.superscripted == true)
        var letters = listOnly([list])
        letters.markerStyle = .letters
        #expect(Documents(comparison: Self.comparison, options: letters).verse(0).map(\.text).joined().contains("GodB so"))
    }

    @Test func listsNameTheirWordsOtherVerses() {
        var list = WordList(name: "Referenced", entries: ["God", "the world"], color: Self.yellow)
        list.style.references = true
        var settings = listOnly([list])
        settings.referencePlacement = .afterWord
        let inline = Documents(comparison: Self.comparison, options: settings).verse(0).map(\.text).joined()
        #expect(inline.hasPrefix("For God[John 3:17] so"), "\(inline)")
        #expect(inline.contains("the world,"), "“the world” is in no other verse")
        settings.referencePlacement = .endOfVerse
        let gathered = Documents(comparison: Self.comparison, options: settings).verse(1).map(\.text).joined()
        #expect(gathered.hasSuffix("[God: John 3:16]"), "\(gathered)")
    }

    @Test func listsCanMatchWordForms() throws {
        let verses = Comparison([
            Verse(book: "John", chapter: 3, number: 16, text: "For God so loved the world."),
            Verse(book: "1 John", chapter: 4, number: 8, text: "God is love; he that loveth knoweth God."),
        ])
        var list = WordList(name: "Love", entries: ["love", "the worlds"], color: Self.yellow)
        #expect(!list.matchesForms, "lists match exact spellings unless asked")
        let exact = Documents(comparison: verses, options: options([list]))
        #expect(exact.listMarks(verses.verses[1]).lists.compactMap { $0 }.count == 1, "only “love”")
        list.matchesForms = true
        list.style.occurrences = true
        let saved = try PropertyListDecoder().decode(WordList.self, from: PropertyListEncoder().encode(list))
        #expect(saved.matchesForms)
        let forms = Documents(comparison: verses, options: listOnly([saved]))
        #expect(forms.verse(0).map(\.text).joined() == "For God so loved3 the world1.", "loved, love and loveth are three; “the worlds” finds “the world”")
        #expect(forms.verse(1).map(\.text).joined() == "God is love3; he that loveth3 knoweth God.")
        // The word index and flash cards find the forms too, even with Same word on exact spelling.
        let index = Concordance(verses, lists: [saved])
        #expect(index.entries.first?.count == 3)
        var spellings = saved
        spellings.matchesForms = false
        #expect(Concordance(verses, lists: [spellings]).entries.first?.count == 1)
        var cards = listOnly([saved])
        cards.cardFrontContent = .wordLists
        cards.setUsesList(saved.id, true)
        #expect(Documents(comparison: verses, options: cards).flashcards.first?.verseIndices == [0, 1])
    }

    @Test func aListCanBeOnWithItsColorOff() throws {
        var list = WordList(name: "Plain", entries: ["God"], color: Self.yellow)
        #expect(list.colored, "lists are colored unless their color is unchecked")
        list.colored = false
        list.style.bold = true
        let saved = try PropertyListDecoder().decode(WordList.self, from: PropertyListEncoder().encode(list))
        #expect(!saved.colored)
        let runs = Documents(comparison: Self.comparison, options: options([saved])).verse(0)
        let god = try #require(runs.first { $0.text == "God" })
        #expect(god.bold && god.list == nil && god.background == nil, "bold, but not highlighted")
        // With nothing but its color, an uncolored list marks nothing.
        list.style.bold = false
        #expect(Documents(comparison: Self.comparison, options: options([list])).listKeys.isEmpty)
    }

    @Test func eachCountCanBeLeftUnmarked() throws {
        var settings = Options()
        settings.uniqueBeginning.enabled = false
        settings.uniqueEnding.enabled = false
        settings.showWordReferences = false
        settings.styleTwice.bold = true
        // "For" and "God" are used twice: marked, then left plain.
        let marked = try #require(Documents(comparison: Self.comparison, options: settings).verse(0).first { $0.text == "God" })
        #expect(marked.bold && marked.color != .black)
        #expect(settings.marksWordCount(2))
        settings.setMarksWordCount(2, false)
        let saved = try PropertyListDecoder().decode(Options.self, from: PropertyListEncoder().encode(settings))
        #expect(!saved.marksWordCount(2) && saved.marksWordCount(1))
        let plain = try #require(Documents(comparison: Self.comparison, options: saved).verse(0).first { $0.text == "God" })
        #expect(!plain.bold && plain.color == .black, "unmarked: no color or style, though its color box is still checked")
        #expect(saved.colorTwice)
        // Words used once are still marked.
        #expect(Documents(comparison: Self.comparison, options: saved).verse(0).first { $0.text == "loved" }?.color != .black)
        var phrases = PhraseMarking()
        #expect(phrases.marksCount(2) && !phrases.marksCount(5))
        phrases.setMarksCount(3, false)
        #expect(!phrases.marksCount(3) && phrases.marksCount(4))
    }
}

@Suite("Word-list words left unmarked in a verse")
@MainActor
struct ListExclusionTests {
    static let comparison = Comparison([
        Verse(book: "Matthew", chapter: 7, number: 18, text: "A good tree cannot bear evil fruit."),
        Verse(book: "2 Kings", chapter: 2, number: 24, text: "There came forth two she bears and a bear."),
    ])
    static let animals = WordList(name: "Animals", entries: ["bear", "she bears"], color: WordListTests.yellow)

    func settings(excluding: Bool) -> Options {
        var options = Options()
        options.wordLists = [Self.animals]
        options.setUsesList(Self.animals.id, true)
        if excluding { options.setExcludedFromLists("bear", in: "Matthew 7:18", true) }
        return options
    }

    @Test func anExcludedWordIsUnmarkedOnlyInItsVerse() {
        let marked = Documents(comparison: Self.comparison, options: settings(excluding: false))
        #expect(marked.listMarks(Self.comparison.verses[0]).lists[4] == 0, "“bear” in Matthew 7:18 is marked without the exclusion")
        let documents = Documents(comparison: Self.comparison, options: settings(excluding: true))
        #expect(documents.listMarks(Self.comparison.verses[0]).lists.allSatisfy { $0 == nil })
        let other = documents.listMarks(Self.comparison.verses[1]).lists
        #expect(other.compactMap { $0 }.count == 3, "“she bears” and “bear” in 2 Kings 2:24 stay marked")
    }

    @Test func excludingAWordUnmarksTheListedPhraseItIsIn() {
        var options = settings(excluding: false)
        options.setExcludedFromLists("she", in: "2 Kings 2:24", true)
        let lists = Documents(comparison: Self.comparison, options: options).listMarks(Self.comparison.verses[1]).lists
        #expect(lists.compactMap { $0 }.count == 1, "only the lone “bear” is left: \(lists)")
    }

    @Test func theWordIndexAndCardsLeaveItOut() {
        let options = settings(excluding: true)
        let index = Concordance(Self.comparison, lists: [Self.animals], excluding: options.listExclusions)
        let bear = index.entries.first { $0.word.hasPrefix("bear") }
        #expect(bear?.verses.map(\.verse) == [1], "\(index.entries.map(\.word))")
        var cards = options
        cards.cardFrontContent = .wordLists
        #expect(Documents(comparison: Self.comparison, options: cards).flashcards.allSatisfy { !$0.verseIndices.contains(0) })
    }

    @Test func exclusionsAreSavedSortedAndRemovedWhenEmpty() throws {
        var options = Options()
        options.setExcludedFromLists("lamb", in: "John 1:29", true)
        options.setExcludedFromLists("bear", in: "John 1:29", true)
        #expect(options.listExclusions == ["John 1:29": ["bear", "lamb"]])
        let reloaded = try #require(Options.decodingWithDefaults(from: JSONEncoder().encode(options)))
        #expect(reloaded.excludesFromLists("lamb", in: "John 1:29") && !reloaded.excludesFromLists("lamb", in: "John 1:30"))
        options.setExcludedFromLists("bear", in: "John 1:29", false)
        options.setExcludedFromLists("lamb", in: "John 1:29", false)
        #expect(options.listExclusions.isEmpty)
        #expect(try #require(Options.decodingWithDefaults(from: Data("{}".utf8))).listExclusions.isEmpty, "older settings have none")
    }

    @Test func aWordCanBeMarkedAsAListsInOneVerse() {
        // "Animals" without "bear": marked by hand in 2 Kings 2:24 only.
        var animals = Self.animals
        animals.entries = ["lion"]
        var options = Options()
        options.wordLists = [animals]
        options.setUsesList(animals.id, true)
        options.setAddedToList("bear", in: "2 Kings 2:24", animals.id)
        let documents = Documents(comparison: Self.comparison, options: options)
        let marks = documents.listMarks(Self.comparison.verses[1]).lists
        #expect(marks == [nil, nil, nil, nil, nil, nil, nil, nil, 0], "only the last “bear”: \(marks)")
        #expect(documents.listMarks(Self.comparison.verses[0]).lists.allSatisfy { $0 == nil }, "not in Matthew 7:18")
        let index = Concordance(Self.comparison, lists: [animals], adding: options.listAdditions)
        #expect(index.entries.map(\.word) == ["bear"] && index.entries.first?.verses.map(\.verse) == [1])
        var cards = options
        cards.cardFrontContent = .wordLists
        #expect(Documents(comparison: Self.comparison, options: cards).flashcards.map(\.verseIndices) == [[1]])
        // Unmarking it there drops the hand mark; marking it by hand again drops the unmarking.
        options.setExcludedFromLists("bear", in: "2 Kings 2:24", true)
        #expect(options.listAdditions.isEmpty)
        options.setAddedToList("bear", in: "2 Kings 2:24", animals.id)
        #expect(options.listExclusions.isEmpty && options.addedList("bear", in: "2 Kings 2:24") == animals.id)
    }

    @Test func aHandMarkJoinsTheListsEntryForTheWord() {
        var options = settings(excluding: false)
        options.setAddedToList("she", in: "2 Kings 2:24", Self.animals.id)
        // "she" takes the list alone, so the listed phrase "she bears" is cut short there.
        let marks = Documents(comparison: Self.comparison, options: options).listMarks(Self.comparison.verses[1])
        #expect(marks.lists.compactMap { $0 }.count == 2 && marks.continues.allSatisfy { !$0 }, "“she” and the last “bear”: \(marks)")
        let index = Concordance(Self.comparison, lists: [Self.animals], adding: options.listAdditions)
        #expect(index.entries.first { $0.word.hasPrefix("bear") }?.verses.map(\.verse) == [0, 1])
        #expect(index.entries.contains { $0.word == "she" })
    }

    @Test func theClickedWordCanBeMarkedAndUnmarkedInItsVerse() throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults, bibleFolder: nil)
        model.options = settings(excluding: false)
        model.comparison = Self.comparison
        let bear = WordStudy(word: "bear", key: "bear", count: 2, verses: [], clickedIn: 0)
        let listed = try #require(model.listWord(in: bear))
        #expect(listed == ListWordInVerse(form: "bear", reference: "Matthew 7:18", state: .listed("Animals")))
        model.setExcludedFromLists(listed, true)
        #expect(model.listWord(in: bear)?.state == .excluded)
        let tree = WordStudy(word: "tree", key: "tree", count: 1, verses: [], clickedIn: 0)
        let unmarked = try #require(model.listWord(in: tree))
        #expect(unmarked.state == .unmarked)
        model.setAddedToList(unmarked, Self.animals.id)
        #expect(model.listWord(in: tree)?.state == .added("Animals"))
        #expect(model.listMarksByHand == ["tree (Matthew 7:18): Animals", "bear (Matthew 7:18): unmarked"])
        model.restoreDefaults()
        #expect(model.options.excludesFromLists("bear", in: "Matthew 7:18") && model.options.addedList("tree", in: "Matthew 7:18") == Self.animals.id,
                "kept by Reset All Settings, like notes")
        model.comparison = Self.comparison
        model.setAddedToList(try #require(model.listWord(in: tree)), nil)
        #expect(model.options.listAdditions.isEmpty)
        model.clearListMarksByHand()
        #expect(model.options.listExclusions.isEmpty)
        #expect(model.listWord(in: WordStudy(word: "bear", key: "bear", count: 2, verses: [], clickedIn: nil)) == nil, "clicked outside a verse")
    }
}
