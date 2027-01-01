import AppKit
import Observation
import os
import PDFKit
import UniformTypeIdentifiers

/// A word clicked in the preview: how many times the compared list uses it, and the verses it's in.
struct WordStudy: Identifiable {
    let id = UUID()
    /// The word as clicked ("LORD"), and its comparison key ("lord").
    let word: String, key: String
    let count: Int
    /// The verses containing it, in list order, named as the preview names them.
    let verses: [(index: Int, reference: String)]
    /// The verse the word was clicked in, when known.
    let clickedIn: Int?
}

extension AppModel {
    // MARK: Examples

    /// Example lists by topic, to see what comparing does in one click (the same as the web version's).
    static let examples: [(title: String, list: String)] = [
        ("God’s love", "John 3:16\n1 John 4:9-10\nRomans 5:8\nEphesians 2:4-5"),
        ("Creation", "Genesis 1:1\nJohn 1:1-3\nColossians 1:16-17\nHebrews 11:3\nPs 33:6"),
        ("The Good Shepherd", "Ps 23\nJohn 10:11-16\nEzekiel 34:11-16\n1 Peter 2:25\nHebrews 13:20"),
        ("Faith", "Hebrews 11:1-6\nRomans 10:17\nEphesians 2:8-9\nJames 2:17-18"),
    ]

    /// The book names a partly typed name in the verse list could be completed to (Tab completion).
    func bookCompletions(_ typed: String) -> [String] { bible?.completions(for: typed) ?? [] }

    /// Spans of whole books to compare in one go, written as the verse list reads them.
    static let wholeTexts: [(title: String, list: String)] = [
        ("Whole Bible", "Genesis–Revelation"),
        ("Old Testament", "Genesis–Malachi"),
        ("New Testament", "Matthew–Revelation"),
        ("Law (Genesis–Deuteronomy)", "Genesis–Deuteronomy"),
        ("Gospels (Matthew–John)", "Matthew–John"),
        ("Paul’s Letters (Romans–Philemon)", "Romans–Philemon"),
    ]

    /// Puts a span of whole books in the verse list and compares it. Edit → Undo puts back the list.
    func useWholeText(_ list: String) {
        replaceList(with: list, actionName: "Compare Whole Books")
    }

    /// Puts an example in the verse list and compares it. Edit → Undo puts back the list that was there.
    func useExample(_ list: String) {
        replaceList(with: list, actionName: "Use Example")
    }

    /// Replaces the verse list, undoably (and redoably), and compares it unless `compares` is false.
    func replaceList(with list: String, actionName: String, compares: Bool = true) {
        let previous = input
        input = list
        if compares { compare() }
        guard previous != list else { return }
        undoManager?.registerUndo(withTarget: self) { model in model.replaceList(with: previous, actionName: actionName, compares: compares) }
        undoManager?.setActionName(actionName)
    }

    // MARK: Marking styles

    /// The style the current marking matches, built-in or saved, if any.
    var currentMarkingStyle: MarkingStyle? {
        (MarkingStyle.builtIn + markingStyles).first { options.marksLike($0.options) }
    }

    /// For a marking that matches no style: the nearest one (fewest groups of settings changed, built-in
    /// styles first on a tie) and what's changed from it, such as ["occurrence markers"].
    var nearestMarkingStyle: (style: MarkingStyle, changes: [String])? {
        guard currentMarkingStyle == nil else { return nil }
        return (MarkingStyle.builtIn + markingStyles)
            .map { (style: $0, changes: options.markingDifferences(from: $0.options)) }
            .min { $0.changes.count < $1.changes.count }
    }

    /// Marks the verses as `style` does; Edit → Undo goes back.
    func applyMarkingStyle(_ style: MarkingStyle) {
        options = options.withMarking(from: style.options)
        undoManager?.setActionName("Use Style “\(style.name)”")
    }

    /// Saves the current marking as a style named `name`, replacing a saved style of that name.
    func saveMarkingStyle(named name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let style = MarkingStyle(name: name, options: options)
        if let index = markingStyles.firstIndex(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            markingStyles[index] = MarkingStyle(id: markingStyles[index].id, name: name, options: options)
        } else {
            markingStyles.append(style)
        }
        saveMarkingStyles()
    }

    func deleteMarkingStyle(_ id: MarkingStyle.ID) {
        markingStyles.removeAll { $0.id == id }
        saveMarkingStyles()
    }

    private func saveMarkingStyles() {
        if let data = try? JSONEncoder().encode(markingStyles) { defaults.set(data, forKey: Key.markingStyles) }
    }

    /// A typed reference must identify the actual occurrence. Falling back to a
    /// different verse could pick the wrong Strong's number or edit the wrong list.
    func studyEnteredWord(_ input: String, reference: String) -> String? {
        let words = Comparison.words(in: input)
        guard let comparison, words.count == 1, let word = words.first else {
            return String(localized: "Enter one word from the comparison.")
        }
        let reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        var index: Int?
        if !reference.isEmpty {
            let matches = shownVerses(matching: reference)
            guard matches.count == 1, let match = matches.first else {
                return String(localized: "Enter one verse from the preview, or leave the reference blank.")
            }
            guard comparison.verses[match.index].words.contains(where: { $0.form == word.form }) else {
                return String(localized: "That word doesn’t appear in this verse.")
            }
            index = match.index
        }
        guard study(word.text, inVerse: index) else {
            return String(localized: "That word doesn’t appear in the comparison.")
        }
        return nil
    }

    @discardableResult func study(_ word: String, inVerse verse: Int? = nil) -> Bool {
        guard let comparison, let key = comparison.key(of: word, inVerse: verse), let count = comparison.counts[key] else { return false }
        let names = Dictionary(uniqueKeysWithValues: shownVerses.map { ($0.index, $0.reference) })
        let verses = (comparison.references[key] ?? []).map { index in
            (index, names[index] ?? { let v = comparison.verses[index].verse; return "\(v.book) \(v.chapter):\(v.number)" }())
        }
        studiedWord = WordStudy(word: word, key: key, count: count, verses: verses, clickedIn: verse)
        return true
    }

    /// Finds the studied word through the preview, one match at a time (⌘G for the next).
    func findStudiedWord() {
        guard let studiedWord else { return }
        findText = studiedWord.word
        findShown = true
        findNext()
    }

    // MARK: Search the Bible

    /// The loaded Bible's search index, built in the background the first time it's needed.
    func bibleSearch() async -> BibleSearch? {
        guard let bible else { return nil }
        if let searchCache { return searchCache }
        let search = await Task.detached(priority: .userInitiated) { BibleSearch(bible) }.value
        // Another Bible may have loaded meanwhile; its index is built when asked for.
        guard self.bible === bible else { return nil }
        searchCache = search
        return search
    }

    // MARK: Memory pressure

    private struct WeakModel { weak var model: AppModel? }
    /// The models to tell when macOS is short of memory (one in the app; many in the tests).
    private static var watchedModels = [WeakModel]()
    private static var memoryPressureSource: DispatchSourceMemoryPressure?

    /// Frees `model`'s rebuildable memory whenever macOS reports memory pressure.
    static func watchMemoryPressure(_ model: AppModel) {
        watchedModels.removeAll { $0.model == nil }
        watchedModels.append(WeakModel(model: model))
        guard memoryPressureSource == nil else { return }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { AppModel.freeRebuildableMemory() } }
        source.resume()
        memoryPressureSource = source
    }

    /// Lets go of what's quick to rebuild the next time it's needed: each Bible's search index
    /// (15 MB for the KJV, 0.2 s to rebuild) and the last list's repeated phrases.
    static func freeRebuildableMemory() {
        for watched in watchedModels { watched.model?.searchCache = nil }
        Comparison.forgetSavedRuns()
    }

    /// Adds verses found by Search the Bible to the end of the verse list, skipping verses it already
    /// lists and joining consecutive verses into ranges. Edit → Undo takes them off again.
    /// Returns how many verses were added.
    @discardableResult func addToList(_ verses: [Verse]) -> Int {
        let listed = Set(bible?.select(input).verses.map(\.reference) ?? [])
        let new = verses.filter { !listed.contains($0.reference) }
        guard !new.isEmpty else {
            status = verses.count == 1 ? "That verse is already in the list." : "Those verses are already in the list."
            return 0
        }
        var list = input
        if !list.isEmpty && !list.hasSuffix("\n") { list += "\n" }
        list += BibleSearch.referenceLines(new).joined(separator: "\n")
        replaceList(with: list, actionName: "Add Verses", compares: false)
        let skipped = verses.count - new.count
        status = "Added \(new.count) \(new.count == 1 ? "verse" : "verses") to the list"
            + (skipped > 0 ? " · \(skipped) already listed" : "")
        return new.count
    }

    // MARK: Same word

    /// The choices of what counts as the same word that work with the loaded Bible.
    var wordMatchingChoices: [WordMatching] { WordMatching.allCases }

    // MARK: Related verses

    /// The verses the Treasury of Scripture Knowledge gives for the verses in the list (as typed, compared
    /// or not), found in the background; nil when there's no Bible or Treasury.
    func relatedVerses() async -> [TreasuryOfScripture.Suggestion]? {
        guard let bible else { return nil }
        let input = input
        return await Task.detached(priority: .userInitiated) {
            guard let treasury = TreasuryOfScripture.shared else { return nil }
            return treasury.suggestions(for: bible.select(input).verses, in: bible)
        }.value
    }

    // MARK: Notes

    /// The verses of the list as typed (compared or not), for writing their notes.
    func listVerses() -> [Verse] {
        guard let bible else { return [] }
        return bible.select(input).verses
    }

    /// Replaces the notes (by verse reference) and whether exports show them, as one undoable step.
    /// Blank notes are dropped, and each is trimmed of blank lines and spaces at its ends.
    func setNotes(_ notes: [String: String], include: Bool) {
        let kept = notes.compactMapValues { note -> String? in
            let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
            return note.isEmpty ? nil : note
        }
        guard kept != options.verseNotes || include != options.includeNotes else { return }
        var changed = options
        changed.verseNotes = kept
        changed.includeNotes = include
        options = changed
        undoManager?.setActionName("Edit Notes")
    }
}

/// A starting point for a common job, in one click: what to make, its format, and a built-in marking style.
/// Every setting can still be changed afterwards.
struct QuickSetup: Identifiable, Equatable {
    let name: String
    let symbol: String
    let detail: String
    let content: ExportContent
    let format: ExportKind
    let style: MarkingStyle
    var useVerseCards = false
    var id: String { name }

    static let all: [QuickSetup] = {
        let styles = MarkingStyle.builtIn
        return [
            QuickSetup(name: "Memorize ¹²³", symbol: "number.square",
                       detail: "Colorblind-friendly PDF flash cards with the reference on the front and verse on the back. Numbers show how often words and phrases occur.",
                       content: .flashcards, format: .pdf, style: styles[4], useVerseCards: true),
            QuickSetup(name: "Memorize", symbol: "rectangle.on.rectangle.angled", detail: "Printable flash cards, one verse to a card, front and back.",
                       content: .flashcards, format: .pdf, style: styles[0]),
            QuickSetup(name: "Anki deck", symbol: "rectangle.stack", detail: "The same flash cards as a deck for the Anki app.",
                       content: .flashcards, format: .anki, style: styles[0]),
            QuickSetup(name: "Print", symbol: "printer", detail: "A PDF of the verses in the Print preset: black and white, with count numbers instead of colors.",
                       content: .verses, format: .pdf, style: styles[4]),
        ]
    }()
}

extension AppModel {
    /// Sets up a common job: its contents, format and marking style.
    func applyQuickSetup(_ setup: QuickSetup) {
        content = setup.content
        format = setup.format
        if setup.useVerseCards {
            var cards = options.withMarking(from: setup.style.options)
            cards.cardFrontContent = .verseReference
            cards.cardBackContent = .verseText
            options = cards
            undoManager?.setActionName("Use \(setup.name)")
        } else {
            applyMarkingStyle(setup.style)
        }
    }

    /// Whether the settings are what `setup` makes (its contents, format and marking style).
    func matches(_ setup: QuickSetup) -> Bool {
        content == setup.content && format == setup.format && currentMarkingStyle?.id == setup.style.id
            && (!setup.useVerseCards || (options.cardFrontContent == .verseReference && options.cardBackContent == .verseText))
    }
}

/// A word clicked in a verse, as the word lists see it there: marked by a list's entries, marked as a
/// list's by hand, left unmarked by hand (where the context gives it another meaning), or not marked.
struct ListWordInVerse: Equatable {
    enum State: Equatable {
        /// Marked by the named list, which holds it.
        case listed(String)
        /// Marked as the named list's by hand, in this verse only.
        case added(String)
        /// Left unmarked by the word lists in this verse.
        case excluded
        /// Not marked by any list here.
        case unmarked
    }
    /// The word's lowercased spelling, and the verse's reference: what the hand marks are kept by.
    let form: String, reference: String
    let state: State
}

extension AppModel {
    // MARK: Word lists, verse by verse

    /// The clicked word as the word lists see it in the verse it was clicked in. Nil for a word clicked
    /// outside a verse, or with no word list on that marks words.
    func listWord(in study: WordStudy) -> ListWordInVerse? {
        guard let index = study.clickedIn, let comparison, comparison.verses.indices.contains(index),
              let form = Comparison.keys(in: study.word).first, !markableLists.isEmpty else { return nil }
        let row = comparison.verses[index]
        let reference = row.verse.reference
        func word(_ state: ListWordInVerse.State) -> ListWordInVerse { ListWordInVerse(form: form, reference: reference, state: state) }
        if options.excludesFromLists(form, in: reference) { return word(.excluded) }
        let marks = Documents(comparison: comparison, options: options).listMarks(row)
        guard let list = zip(row.words, marks.lists).lazy.compactMap({ $0.form == form ? $1 : nil }).first,
              options.wordLists.indices.contains(list) else { return word(.unmarked) }
        let name = options.wordLists[list].name
        return word(options.addedList(form, in: reference) == options.wordLists[list].id ? .added(name) : .listed(name))
    }

    /// The word lists that are on and mark their words: those a word can be marked as by hand.
    var markableLists: [WordList] {
        options.wordLists.filter { $0.enabled && $0.marksWords(useColors: options.useColors) }
    }

    /// Leaves the word unmarked by the word lists in its verse (`excluded`), or marks it there again, as
    /// one undoable step. The word index and Word lists flash cards leave it out there too.
    func setExcludedFromLists(_ word: ListWordInVerse, _ excluded: Bool) {
        change(excluded ? "Unmark List Word Here" : "Mark List Word Here") {
            $0.setExcludedFromLists(word.form, in: word.reference, excluded)
        }
    }

    /// Marks the word as the list `list`'s (by id) in its verse only, or with nil drops that mark, as one
    /// undoable step. The word index and Word lists flash cards count it there too.
    func setAddedToList(_ word: ListWordInVerse, _ list: UUID?) {
        change(list == nil ? "Unmark List Word Here" : "Mark as List Word Here") {
            $0.setAddedToList(word.form, in: word.reference, list)
        }
    }

    /// Drops every word marked or unmarked by hand in particular verses, as one undoable step.
    func clearListMarksByHand() {
        change("Clear Words Marked by Hand") {
            $0.listExclusions = [:]
            $0.listAdditions = [:]
        }
    }

    /// The words marked or unmarked by hand, for the Word lists settings: "bear (2 Kings 2:24): Animals".
    var listMarksByHand: [String] {
        let names = Dictionary(options.wordLists.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let references = Set(options.listExclusions.keys).union(options.listAdditions.keys)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return references.flatMap { reference in
            (options.listAdditions[reference] ?? [:]).sorted { $0.key < $1.key }
                .map { "\($0.key) (\(reference)): \(names[$0.value] ?? "a removed list")" }
                + (options.listExclusions[reference] ?? []).map { "\($0) (\(reference)): unmarked" }
        }
    }

    /// Changes the settings with `body` as one undoable step named `action`; nothing when it changes nothing.
    private func change(_ action: String, _ body: (inout Options) -> Void) {
        var changed = options
        body(&changed)
        guard changed != options else { return }
        options = changed
        undoManager?.setActionName(action)
    }
}
