import AppKit
import Observation
import os
import PDFKit
import UniformTypeIdentifiers

/// Intervals shown in Instruments' Points of Interest track. Keeping the wrapper here makes the
/// production paths measurable without changing their results or maintaining a separate profiler build.
private enum PerformanceTrace {
    static let signposter = OSSignposter(
        subsystem: Bundle.main.bundleIdentifier ?? "BibleVerseComparer",
        category: "Performance"
    )

    static func measure<Value>(_ name: StaticString, _ work: () throws -> Value) rethrows -> Value {
        let state = signposter.beginInterval(name)
        defer { signposter.endInterval(name, state) }
        return try work()
    }

    static func event(_ name: StaticString) {
        signposter.emitEvent(name)
    }
}

enum ExportKind: String, CaseIterable, Identifiable {
    case html = "HTML", pdf = "PDF", rtf = "RTF", anki = "Anki deck", csv = "CSV"
    var id: String { rawValue }
    var ext: String { self == .anki ? "apkg" : rawValue.lowercased() }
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
        case .verses: [.html, .pdf, .rtf]
        case .flashcards: [.pdf, .anki]
        case .concordance: [.html, .pdf, .rtf, .csv]
        }
    }
    /// Whether the content is built from the verses themselves (with their marking, word lists and
    /// cross-references), as opposed to a concordance.
    var showsVerses: Bool { self != .concordance }
}

/// App state. The verse list and export settings are saved to UserDefaults whenever they change.
@MainActor @Observable final class AppModel {
    static let defaultInput = "John 3:16–17\nRomans 5:8\n1 John 4:10"
    static let defaultFilename = "Compared KJV Verses"
    enum Key {
        static let input = "verseList", options = "exportOptions", format = "exportFormat", filename = "exportFilename", content = "exportContent"
        // Window layout preferences, stored by the views with @AppStorage.
        static let versesShown = "versesShown", settingsShown = "settingsShown"
        /// Whether each settings section is expanded, by section name.
        static func section(_ name: String) -> String { "settingsSection." + name }
        /// The word lists, saved apart from the other settings so a settings change doesn't rewrite them
        /// (they're nearly all of the saved size). Not reset by Reset All Settings.
        static let wordLists = "wordLists"
        /// Verse list files opened or saved lately (File → Open Recent Verse List). Not reset by Reset All Settings.
        static let recentLists = "recentVerseLists"
        /// Marking styles the user saved. Not reset by Reset All Settings.
        static let markingStyles = "markingStyles"
        static let sectionNames = ["tab", "export", "format", "flashcards", "pageDesign", "marking", "verseLabels", "unique", "priorities", "wordLists", "references", "verseOptions"]
        static let autoCompare = "autoCompare"
        static let markPhrases = "markPhrases", longestPhraseMinimum = "longestPhraseMinimum"
        /// Set once the built-in word lists have been offered, so deleting them sticks.
        static let builtInWordListsAdded = "builtInWordListsAdded"
        static let htmlPreviewMode = "htmlPreviewMode"
        /// How much the preview is enlarged on screen (View → Zoom In/Out); exports keep their own sizes.
        static let previewZoom = "previewZoom"
        static let limitVerses = "limitVerses", verseLimit = "verseLimit", limitComparesWholeList = "limitComparesWholeList"
        /// Security-scoped bookmark to the Bible folder the user chose, reopened at launch.
        static let bibleBookmark = "bibleFolderBookmark"
        /// Everything Reset All Settings resets. The verse list is the user's content, so it is kept.
        static let resettable = [options, format, filename, content, versesShown, settingsShown, htmlPreviewMode, previewZoom, bibleBookmark, limitVerses, verseLimit, limitComparesWholeList, autoCompare, markPhrases, longestPhraseMinimum]
            + sectionNames.map(section)
    }

    /// Restores every setting to its default (the verse list is kept), including going back to the
    /// bundled KJV. Removing the stored values also resets the @AppStorage pins and section states,
    /// which observe UserDefaults and update at once.
    func restoreDefaults() {
        // Word lists are the user's content, like the verse list, so they survive a reset.
        let lists = options.wordLists
        options = Options()
        options.wordLists = lists
        content = .verses
        format = .html
        filename = Self.defaultFilename
        limitVerses = false
        verseLimit = Self.defaultVerseLimit
        limitComparesWholeList = false
        autoCompare = false
        markPhrases = false
        longestPhraseMinimum = ComparisonUnit.phraseLengths.lowerBound
        undoManager?.setActionName("Reset All Settings")
        for key in Key.resettable { defaults.removeObject(forKey: key) }
        backgroundStore.removeUnused(keeping: [])
        if let bundledFolder, bibleFolder?.standardizedFileURL != bundledFolder.standardizedFileURL {
            load(bundledFolder, source: .bundled, statusPrefix: "Settings restored to defaults · ")
        } else {
            status = "Settings restored to defaults."
        }
    }

    // MARK: Undoing settings changes

    /// The window's undo manager (set by ContentView), which Edit → Undo and Redo use.
    @ObservationIgnored weak var undoManager: UndoManager?
    /// Set while a quick run of changes (a slider drag, several clicks) is under way: the run is one undo step.
    @ObservationIgnored private var undoRunTask: Task<Void, Never>?
    /// Set while Undo or Redo puts settings back, so that isn't recorded as a new change.
    @ObservationIgnored private var restoringUndo = false

    /// Records a change to the settings for Undo: the first change of a run registers putting back the
    /// settings from before it; changes within the next moment join that step.
    private func recordUndo(from old: Options) {
        guard !restoringUndo, let undoManager, old != options else { return }
        if undoRunTask == nil {
            registerRestore(old, on: undoManager)
            undoManager.setActionName("Change Settings")
        }
        undoRunTask?.cancel()
        undoRunTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { self?.undoRunTask = nil }
        }
    }

    /// Registers putting `state` back, whose own undo (that is, redo) returns to the settings of that moment.
    private func registerRestore(_ state: Options, on undoManager: UndoManager) {
        undoManager.registerUndo(withTarget: self) { model in
            let current = model.options
            model.undoRunTask?.cancel()
            model.undoRunTask = nil
            model.restoringUndo = true
            model.options = state
            // What's marked is also kept outside the options; keep the two in step.
            if model.markPhrases != state.markPhrases { model.markPhrases = state.markPhrases }
            model.restoringUndo = false
            model.registerRestore(current, on: undoManager)
        }
    }

    var input: String { didSet { schedulePersistence(); inputChanged() } }
    var options: Options { didSet { recordUndo(from: oldValue); schedulePersistence(); refresh(); compareSettingsChanged() } }
    var format: ExportKind { didSet { defaults.set(format.rawValue, forKey: Key.format); refresh(immediately: true) } }
    /// Switching content keeps the format when the new content offers it, otherwise falls back to the
    /// content's first format (e.g. CSV → verses gives HTML, HTML → flash cards gives PDF).
    var content: ExportContent {
        didSet {
            defaults.set(content.rawValue, forKey: Key.content)
            // The renderers make a PDF into flash cards with this option, which follows the content.
            let cards = content == .flashcards
            if options.flashcards != cards { options.flashcards = cards }
            if content.formats.contains(format) { refresh(immediately: true) } else { format = content.formats[0] }
            compareSettingsChanged()
        }
    }
    var filename: String { didSet { defaults.set(filename, forKey: Key.filename) } }
    /// Compare only the first `verseLimit` verses of the list (after duplicates are removed).
    var limitVerses: Bool { didSet { defaults.set(limitVerses, forKey: Key.limitVerses); compareSettingsChanged() } }
    var verseLimit: Int {
        didSet {
            // Assigning inside didSet doesn't re-run it, so the clamped value carries on below.
            let clamped = min(max(verseLimit, 1), Self.maximumVerseLimit)
            if verseLimit != clamped { verseLimit = clamped }
            defaults.set(verseLimit, forKey: Key.verseLimit)
            if limitVerses { compareSettingsChanged() }
        }
    }
    /// With a limit on: compare every verse of the list (so colors and cross-references reflect all
    /// of them) but output only the first `verseLimit`.
    var limitComparesWholeList: Bool {
        didSet { defaults.set(limitComparesWholeList, forKey: Key.limitComparesWholeList); if limitVerses { compareSettingsChanged() } }
    }
    /// Re-compare by itself shortly after the verse list stops changing. Off by default, so typing
    /// never shows errors for half-written references unless someone asks for it.
    var autoCompare: Bool {
        didSet {
            defaults.set(autoCompare, forKey: Key.autoCompare)
            // Turning it off brings back the last comparison's preview while the list differs.
            if !autoCompare && input != comparedInput { refresh(immediately: true) }
            scheduleAutoCompare()
        }
    }
    /// Whether the comparison also finds the longest shared phrases, so they can be marked alongside words
    /// (whether words are marked is a display setting, `options.markWords`).
    var markPhrases: Bool {
        didSet {
            defaults.set(markPhrases, forKey: Key.markPhrases)
            if options.markPhrases != markPhrases { options.markPhrases = markPhrases }
            compareSettingsChanged()
        }
    }
    /// Whether a flash-card side is made of shared phrases, so the comparison has to find them even when
    /// they aren't marked.
    var cardsNeedPhrases: Bool {
        content == .flashcards && (options.cardFrontContent.showsPhrases || options.cardBackContent.showsPhrases)
    }
    /// The shortest shared run that counts for `.longestPhrases`.
    var longestPhraseMinimum: Int {
        didSet {
            let clamped = Comparison.clampedLength(longestPhraseMinimum)
            if longestPhraseMinimum != clamped { longestPhraseMinimum = clamped }
            defaults.set(longestPhraseMinimum, forKey: Key.longestPhraseMinimum)
            if activeUnit != .words { compareSettingsChanged() }
        }
    }
    /// Whether the word index lists shared phrases, so the comparison has to find them even when they
    /// aren't marked.
    var indexNeedsPhrases: Bool { content == .concordance && options.concordanceOfPhrases }
    var activeUnit: ComparisonUnit {
        markPhrases || cardsNeedPhrases || indexNeedsPhrases ? .longestPhrases(minimum: longestPhraseMinimum) : .words
    }
    static let defaultVerseLimit = 10
    /// The number of verses in the whole Bible, so any list can be limited to any of its lengths.
    static let maximumVerseLimit = 31_102
    struct VerseLimit: Equatable, Sendable { let count: Int; let comparesWholeList: Bool }
    var activeLimit: VerseLimit? { limitVerses ? VerseLimit(count: verseLimit, comparesWholeList: limitComparesWholeList) : nil }
    /// How many verses the last comparison's list selected before the limit, for the slider's range.
    var selectedCount = 0
    var status = "Loading the bundled KJV…"
    /// The status when nothing is happening: what the last comparison found, or the loaded Bible. The
    /// window's subtitle shows it, so the status bar only appears for anything else (work, errors, notices).
    private(set) var routineStatus = ""
    var showsStatusBar: Bool { busy || !error.isEmpty || status != routineStatus }
    /// The window's subtitle: the compared list's name (its file, else the title page's title, else how many
    /// references it has) and what the comparison found; before comparing, the Bible's summary.
    var windowSubtitle: String {
        guard comparison != nil, !comparedInput.isEmpty else { return routineStatus }
        let title = options.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let count = Self.referenceCount(comparedInput)
        let name = listFile?.deletingPathExtension().lastPathComponent
            ?? (options.titlePage && !title.isEmpty ? title : "\(count) \(count == 1 ? "reference" : "references")")
        return name + " · " + routineStatus
    }
    /// How many references a list has (one per line, or several separated by ";").
    nonisolated static func referenceCount(_ input: String) -> Int {
        input.components(separatedBy: .newlines).flatMap { $0.components(separatedBy: ";") }
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
    }
    var error = ""
    var warnings = [String]()
    var busy = false
    var html = ""
    var pdfData: Data?
    /// Where each verse starts in the PDF preview, for Go to Verse.
    var pdfAnchors = [Int: PDFAnchor]()
    var richText = NSAttributedString(string: "")
    /// The HTML preview's content as styled text, for the "Styled text" HTML preview mode, which works
    /// without WebKit (and so without the network permission WebKit needs in the sandbox).
    var htmlStyled = NSAttributedString(string: "")
    var comparison: Comparison? { didSet { studiedWord = nil } }
    var comparedInput = ""
    /// The limit the current comparison was made with; a different active limit means it's out of date.
    var comparedLimit: VerseLimit?
    /// What the current comparison counted; a different choice means it's out of date.
    var comparedUnit = ComparisonUnit.words
    var cardIndex = 0
    /// A reference from the compared list for the key's example (the second verse, as the one a first
    /// verse's words would point to), written the way the preview writes references.
    var sampleReference: String? {
        guard let verses = comparison?.verses, let verse = (verses.count > 1 ? verses[1] : verses.first)?.verse else { return nil }
        return options.reference(for: verse)
    }

    // MARK: Moving around the preview

    /// The latest request for the preview to move (Go to Verse, Back, Find); the shown preview carries it out.
    var previewRequest: PreviewRequest?
    var findShown = false
    var findText = ""
    /// "3 of 12" or "Not found" after a search; empty when there's nothing to say.
    var findStatus = ""
    /// Bumped by Find… so the find bar takes the keyboard focus again even when it's already open.
    var findFocusRequests = 0
    var showingGoToVerse = false
    /// The word last clicked in the preview, shown in the study bar until it's closed.
    var studiedWord: WordStudy?
    /// The word index's letter sections ("A", "B", …), for the index bar.
    var indexSections = [String]()
    /// Set while a settings slider is being dragged: the preview isn't re-rendered for every step, only once
    /// the slider is let go.
    @ObservationIgnored var adjusting = false {
        didSet { if oldValue && !adjusting { refresh(immediately: true) } }
    }
    /// A verse to go to once the verses are shown (after a reference in the word index is clicked).
    @ObservationIgnored private var pendingVerseJump: Int?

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

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var bible: Bible?
    /// The folder the current Bible was loaded from; nil while loading or after a failed load.
    var bibleFolder: URL?
    @ObservationIgnored private let bundledFolder = Bundle.main.resourceURL?.appendingPathComponent("Bible Books")
    /// The bundled KJV never changes, so it's read once per launch and shared: going back to it after a
    /// chosen folder (or Reset All Settings) is instant, and the tests' many models load it once.
    private static let bundledBible = Bundle.main.resourceURL.map { resources in
        Task.detached(priority: .userInitiated) {
            PerformanceTrace.measure("Bible Load") {
                Result { try Bible(folder: resources.appendingPathComponent("Bible Books")) }
            }
        }
    }

    /// Short label for the loaded Bible folder: "KJV (built in)" for the bundled one, otherwise its path
    /// with the home folder shown as "~". (The views truncate it from the front to fit.)
    var bibleFolderLabel: String {
        guard let folder = bibleFolder else { return "Choose Bible folder…" }
        if folder.standardizedFileURL == bundledFolder?.standardizedFileURL { return "KJV (built in)" }
        return Self.abbreviatingHome(folder.path)
    }

    /// Replaces the user's real home folder with "~". NSString.abbreviatingWithTildeInPath can't be
    /// used: in the App Sandbox it treats the app's private container as the home folder.
    static func abbreviatingHome(_ path: String) -> String {
        guard let entry = getpwuid(getuid()), let dir = entry.pointee.pw_dir else { return path }
        let home = String(cString: dir)
        if path == home { return "~" }
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }
    /// The current load or compare; starting a new one cancels it.
    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var renderTask: Task<Void, Never>?
    @ObservationIgnored private var exportTask: Task<Void, Never>?
    @ObservationIgnored private var persistenceTask: Task<Void, Never>?
    @ObservationIgnored private var limitTask: Task<Void, Never>?
    @ObservationIgnored private var autoCompareTask: Task<Void, Never>?

    var ready: Bool { comparison != nil && input == comparedInput && activeLimit == comparedLimit && activeUnit == comparedUnit && !busy }
    /// Whether the preview shows the last comparison. Without automatic comparing, editing the list keeps
    /// the last comparison on screen (settings still update it) until the list is compared again.
    /// The verse list as checked while typing (before comparing): how many references and verses it
    /// selects, and any lines that can't be read. Nil until the Bible has loaded.
    struct ListCheck: Equatable {
        let references: Int; let verses: Int; let duplicates: Int; let errors: [String]
        /// The list this check is of, so notes are only shown while they still match the text.
        var source = ""
        /// What each line selects, by line number (from 0); blank lines have none.
        var lines = [Int: LineNote]()
    }
    /// One line's result, shown at its end in the verse list: "4 verses", "already listed", or a problem.
    struct LineNote: Equatable, Sendable {
        let text: String
        let problem: Bool
    }

    /// Each line's note: how many verses it adds (or that they're all listed earlier), or why it can't be read.
    nonisolated static func lineNotes(_ input: String, in bible: Bible) -> [Int: LineNote] {
        var notes = [Int: LineNote](), seen = Set<String>()
        for (number, line) in input.components(separatedBy: .newlines).enumerated() {
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            let selection = bible.select(line)
            if !selection.errors.isEmpty {
                // The message without its "Line 1:" (it's about this line).
                let message = selection.errors[0].replacingOccurrences(of: #"^Line \d+: "#, with: "", options: .regularExpression)
                notes[number] = LineNote(text: "⚠︎ " + message, problem: true)
                continue
            }
            let added = selection.verses.filter { seen.insert($0.reference).inserted }.count
            let total = selection.verses.count
            let text = added == 0 ? "already listed"
                : added < total ? "\(added) new of \(total)"
                : added == 1 ? "1 verse" : "\(added) verses"
            notes[number] = LineNote(text: text, problem: false)
        }
        return notes
    }
    private(set) var listCheck: ListCheck?
    @ObservationIgnored private var listCheckTask: Task<Void, Never>?

    /// Checks the list a moment after typing stops, off the main thread.
    private func scheduleListCheck() {
        listCheckTask?.cancel()
        guard let bible else { listCheck = nil; return }
        let source = input
        listCheckTask = Task { @MainActor in
            await Self.pause(300)
            guard !Task.isCancelled else { return }
            let (selection, notes) = await Task.detached(priority: .utility) { (bible.select(source), Self.lineNotes(source, in: bible)) }.value
            guard !Task.isCancelled, input == source else { return }
            let check = ListCheck(references: selection.references, verses: selection.verses.count, duplicates: selection.duplicates, errors: selection.errors,
                                  source: source, lines: notes)
            if listCheck != check { listCheck = check }
        }
    }
    /// Waits for the check of the current list (for tests).
    func finishListCheck() async { await listCheckTask?.value }

    var showsComparison: Bool { comparison != nil && (input == comparedInput || !autoCompare) }
    /// Whether the list has been edited since it was compared, so the compared list can be put back.
    var canRestoreComparedList: Bool { comparison != nil && input != comparedInput && !busy }

    /// Puts back the verse list as it was last compared, discarding edits since; the preview then
    /// matches the list again without comparing.
    func restoreComparedList() {
        guard canRestoreComparedList else { return }
        input = comparedInput
    }

    /// Where chosen PDF background images are copied to; tests use their own folder.
    @ObservationIgnored let backgroundStore: BackgroundStore
    /// Marked verses kept between renders, so a change to an output-only setting (format, size, font,
    /// page…) doesn't mark every verse again.
    @ObservationIgnored let markingCache = MarkingCache()
    /// The last few comparisons, so turning Shared phrases off and on, or moving a slider back, reuses
    /// them instead of comparing again.
    @ObservationIgnored let recentComparisons = RecentComparisons()

    /// Set at launch (by the window, not by tests) so the saved list is compared once the Bible has loaded,
    /// and the preview is ready when the window opens.
    @ObservationIgnored private var comparesAfterLoading: Bool

    /// `backgroundStore` defaults to the app's own store only with the app's own settings (`.standard`):
    /// a model with other settings, such as a test's, gets an empty store of its own, so tidying up its
    /// unused images (Reset All Settings, choosing an image) can never delete the user's.
    init(defaults: UserDefaults = .standard, bibleFolder: URL? = Bundle.main.resourceURL?.appendingPathComponent("Bible Books"), backgroundStore: BackgroundStore? = nil, preloadsWordLists: Bool = false, comparesAtLaunch: Bool = false) {
        self.defaults = defaults
        comparesAfterLoading = comparesAtLaunch
        self.backgroundStore = backgroundStore ?? (defaults === UserDefaults.standard ? .shared
            : BackgroundStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent("Backgrounds-\(UUID().uuidString)", isDirectory: true)))
        input = defaults.string(forKey: Key.input) ?? Self.defaultInput
        var savedOptions = defaults.data(forKey: Key.options).flatMap(Options.decodingWithDefaults) ?? Options()
        if let lists = defaults.data(forKey: Key.wordLists).flatMap({ try? JSONDecoder().decode([WordList].self, from: $0) }) {
            savedOptions.wordLists = lists
        }
        let savedContent = defaults.string(forKey: Key.content).flatMap(ExportContent.init(rawValue:)) ?? .verses
        savedOptions.flashcards = savedContent == .flashcards
        options = savedOptions
        content = savedContent
        format = defaults.string(forKey: Key.format).flatMap(ExportKind.init(rawValue:)).flatMap { savedContent.formats.contains($0) ? $0 : nil } ?? savedContent.formats[0]
        filename = defaults.string(forKey: Key.filename) ?? Self.defaultFilename
        limitVerses = defaults.bool(forKey: Key.limitVerses)
        let savedLimit = defaults.integer(forKey: Key.verseLimit)
        verseLimit = (1...Self.maximumVerseLimit).contains(savedLimit) ? savedLimit : Self.defaultVerseLimit
        limitComparesWholeList = defaults.bool(forKey: Key.limitComparesWholeList)
        autoCompare = defaults.bool(forKey: Key.autoCompare)
        markPhrases = defaults.bool(forKey: Key.markPhrases)
        let savedMinimum = defaults.integer(forKey: Key.longestPhraseMinimum)
        longestPhraseMinimum = ComparisonUnit.phraseLengths.contains(savedMinimum) ? savedMinimum : ComparisonUnit.phraseLengths.lowerBound
        options.markPhrases = markPhrases
        recentLists = defaults.data(forKey: Key.recentLists).flatMap { try? JSONDecoder().decode([RecentList].self, from: $0) } ?? []
        markingStyles = defaults.data(forKey: Key.markingStyles).map(MarkingStyle.decodingSaved) ?? []
        if preloadsWordLists && !defaults.bool(forKey: Key.builtInWordListsAdded) {
            addBuiltInWordLists()
            defaults.set(true, forKey: Key.builtInWordListsAdded)
        }
        let hadBookmark = defaults.data(forKey: Key.bibleBookmark) != nil
        if let remembered = rememberedBibleFolder() {
            load(remembered, source: .remembered)
        } else if let folder = bibleFolder {
            // A bookmark that no longer resolves (typically: the folder was deleted) falls back with a note.
            load(folder, source: .bundled, statusPrefix: hadBookmark ? Self.unavailableNote : "")
        } else {
            error = "The built-in Bible wasn't found. Choose a Bible Books folder (File → Choose Bible Folder…)."
        }
    }

    isolated deinit {
        persistenceTask?.cancel()
        defaults.set(input, forKey: Key.input)
        save(options)
    }

    /// The word lists as last saved, so they're written only when they change.
    @ObservationIgnored private var savedWordLists: [WordList]?

    /// Writes the settings, and the word lists only if they changed since last saved.
    private func save(_ options: Options) {
        var settings = options
        settings.wordLists = []
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Key.options) }
        guard savedWordLists != options.wordLists else { return }
        if let data = try? JSONEncoder().encode(options.wordLists) { defaults.set(data, forKey: Key.wordLists) }
        savedWordLists = options.wordLists
    }

    // MARK: Verse list files

    /// The file the verse list was last opened from or saved to, so Save writes there again.
    var listFile: URL?
    /// A verse list file opened or saved lately, kept as a security-scoped bookmark so the sandboxed app
    /// can open it again after relaunching.
    struct RecentList: Codable, Identifiable, Equatable {
        let name: String
        let path: String
        let bookmark: Data
        var id: String { path }
    }
    private(set) var recentLists = [RecentList]()
    /// Marking styles the user saved, in the order saved (the built-in ones are MarkingStyle.builtIn).
    var markingStyles = [MarkingStyle]()
    static let recentListLimit = 8

    /// File → Open Verse List…: a text file of references replaces the verse list, which is then compared.
    func openList() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText]
        panel.message = "Choose a text file of verse references, one per line."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openList(at: url)
    }

    func openList(at url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let text = Self.verseListText(fromFiles: [url]) else {
            error = "“\(url.lastPathComponent)” isn't a text file of verse references."
            return
        }
        error = ""
        input = text
        listFile = url
        remember(url)
        if bible != nil { compare() }
    }

    /// File → Open Recent List: a list opened or saved before. One that's gone is taken off the menu.
    func openRecentList(_ list: RecentList) {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: list.bookmark, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale),
              FileManager.default.fileExists(atPath: url.path) else {
            recentLists.removeAll { $0 == list }
            saveRecentLists()
            error = "“\(list.name)” can no longer be found, so it was removed from Open Recent List."
            return
        }
        openList(at: url)
    }

    func clearRecentLists() {
        recentLists = []
        saveRecentLists()
    }

    /// File → Save Verse List: writes the verse list to the file it came from, or asks where the first time.
    func saveList() {
        if let listFile { saveList(to: listFile) } else { saveListAs() }
    }

    /// File → Save Verse List As…: writes the verse list to a new text file.
    func saveListAs() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = listFile?.lastPathComponent ?? "Verse List.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        saveList(to: url)
    }

    func saveList(to url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            try Data((input.trimmingCharacters(in: .whitespacesAndNewlines) + "\n").utf8).write(to: url, options: .atomic)
            listFile = url
            remember(url)
            status = "Saved \(url.lastPathComponent)"
        } catch {
            self.error = "Couldn't save “\(url.lastPathComponent)”: \(error.localizedDescription)"
        }
    }

    /// Puts a list file at the top of Open Recent List (once), keeping the latest few.
    private func remember(_ url: URL) {
        guard let bookmark = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) else { return }
        let path = url.standardizedFileURL.path
        recentLists.removeAll { $0.path == path }
        recentLists.insert(RecentList(name: url.lastPathComponent, path: path, bookmark: bookmark), at: 0)
        if recentLists.count > Self.recentListLimit { recentLists.removeLast(recentLists.count - Self.recentListLimit) }
        saveRecentLists()
    }

    private func saveRecentLists() {
        if let data = try? JSONEncoder().encode(recentLists) { defaults.set(data, forKey: Key.recentLists) }
    }

    static let unavailableNote = "Saved Bible folder unavailable; using bundled KJV · "

    /// Where a Bible folder came from, which decides whether it is remembered for the next launch.
    enum BibleSource { case bundled, chosen, remembered }

    /// Resolves the saved bookmark to the folder the user last chose, refreshing it if macOS reports it
    /// stale (e.g. the folder was renamed or moved). Returns nil, forgetting the bookmark, if it can't resolve.
    private func rememberedBibleFolder() -> URL? {
        guard let data = defaults.data(forKey: Key.bibleBookmark) else { return nil }
        var stale = false
        // Runs during launch on the main thread: never show UI or mount a disconnected (e.g. network)
        // volume here, which could hang the launch. An unreachable folder just falls back to the bundled KJV.
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale) else {
            defaults.removeObject(forKey: Key.bibleBookmark)
            return nil
        }
        if stale { rememberBibleFolder(url) }
        return url
    }

    /// Saves a security-scoped bookmark so the sandboxed app can reopen this folder after relaunch.
    /// The app only reads Bible folders, so the bookmark grants read-only access (least privilege),
    /// even though the open panel itself grants read-write.
    private func rememberBibleFolder(_ folder: URL) {
        let accessing = folder.startAccessingSecurityScopedResource()
        defer { if accessing { folder.stopAccessingSecurityScopedResource() } }
        if let data = try? folder.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess], includingResourceValuesForKeys: nil, relativeTo: nil) {
            defaults.set(data, forKey: Key.bibleBookmark)
        }
    }

    /// Waits for any in-flight load, compare, render or export to finish.
    /// Work can start more work (a compare starts a render; a failed remembered folder falls back to
    /// the bundled Bible), so this repeats until nothing new was started while waiting.
    func finishPendingWork() async {
        while true {
            let started = (operation, renderTask, exportTask, persistenceTask, limitTask, autoCompareTask)
            await started.0?.value
            await started.1?.value
            await started.2?.value
            await started.3?.value
            await started.4?.value
            await started.5?.value
            if started == (operation, renderTask, exportTask, persistenceTask, limitTask, autoCompareTask) { return }
        }
    }

    /// Loads a Bible folder. A chosen folder is remembered only once it loads successfully; a remembered
    /// one that no longer loads (moved, deleted, permission lost) is forgotten in favor of the bundled KJV.
    func load(_ folder: URL, source: BibleSource = .chosen, statusPrefix: String = "") {
        operation?.cancel()
        renderTask?.cancel()
        busy = true
        error = ""
        warnings = []
        bible = nil
        bibleFolder = nil
        listCheckTask?.cancel()
        listCheck = nil
        comparison = nil
        comparedInput = ""
        clearOutput()
        operation = Task {
            // A folder reopened from a bookmark is only readable inside start/stopAccessing. The whole
            // Bible is read into memory here, so access isn't needed afterwards.
            let accessing = folder.startAccessingSecurityScopedResource()
            let result = if folder.standardizedFileURL == bundledFolder?.standardizedFileURL, let shared = Self.bundledBible {
                await shared.value
            } else {
                await Task.detached(priority: .userInitiated) {
                    PerformanceTrace.measure("Bible Load") { Result { try Bible(folder: folder) } }
                }.value
            }
            if accessing { folder.stopAccessingSecurityScopedResource() }
            guard !Task.isCancelled else { return }
            busy = false
            switch result {
            case .success(let bible):
                self.bible = bible
                bibleFolder = folder
                if source == .chosen { rememberBibleFolder(folder) }
                routineStatus = "\(bible.verses.count) verses · \(bible.books.count) books · offline"
                status = statusPrefix + routineStatus
                scheduleListCheck()
                if comparesAfterLoading {
                    comparesAfterLoading = false
                    if !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { compare() }
                }
            case .failure(let error):
                if source == .remembered, let bundledFolder {
                    defaults.removeObject(forKey: Key.bibleBookmark)
                    load(bundledFolder, source: .bundled, statusPrefix: Self.unavailableNote)
                    return
                }
                self.error = error.localizedDescription
                status = "Bible loading failed."
            }
        }
    }

    /// Lets the user pick a PDF background image (photo, PDF or SVG) for every page, or, with
    /// `back`, for flash-card backs only. The file is checked and copied into the app's storage.
    func chooseBackground(back: Bool = false) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = BackgroundStore.supportedTypes
        panel.message = back ? "Choose a background image for the backs of the flash cards." : "Choose a background image for the PDF pages."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setBackground(from: url, back: back)
    }

    /// Loads one or more text files as word lists, optionally all in one color.
    func chooseWordLists() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.plainText, .commaSeparatedText, .tabSeparatedText]
        panel.message = "Choose word lists: text files with one word or phrase per line (or separated by commas)."
        let oneColor = NSButton(checkboxWithTitle: "Highlight all chosen lists in one color", target: nil, action: nil)
        panel.accessoryView = oneColor
        panel.isAccessoryViewDisclosed = true
        guard panel.runModal() == .OK else { return }
        addWordLists(from: panel.urls, sharingOneColor: oneColor.state == .on)
    }

    /// Adds each file as a list; with `sharingOneColor`, every list after the first shares the first's color.
    func addWordLists(from urls: [URL], sharingOneColor: Bool) {
        var leader: UUID?
        for url in urls {
            guard addWordList(from: url) else { continue }
            if sharingOneColor, let leader { shareColor(of: options.wordLists[options.wordLists.count - 1].id, with: leader) }
            leader = leader ?? options.wordLists.last?.id
        }
    }

    /// Adds the built-in lists (switched off), skipping any already present.
    func addBuiltInWordLists() {
        let present = Set(options.wordLists.compactMap(\.builtIn))
        let colors = WordList.defaultColors
        for name in WordList.builtInNames where !present.contains(name) {
            if let list = WordList.builtInList(name, color: colors[options.wordLists.count % colors.count]) { options.wordLists.append(list) }
        }
    }
    var missingBuiltInWordLists: Bool {
        Set(WordList.builtInNames).isSubset(of: Set(options.wordLists.compactMap(\.builtIn))) == false
    }

    /// Makes list `id` highlight in `leader`'s color. Lists already sharing `id`'s color follow along, so
    /// there's never a chain of links.
    func shareColor(of id: WordList.ID, with leader: WordList.ID) {
        guard id != leader, let leaderIndex = options.wordLists.firstIndex(where: { $0.id == leader }) else { return }
        let root = options.wordLists[leaderIndex].sharesColorWith ?? leader
        for index in options.wordLists.indices where options.wordLists[index].id == id || options.wordLists[index].sharesColorWith == id {
            options.wordLists[index].sharesColorWith = options.wordLists[index].id == root ? nil : root
        }
    }

    /// Gives list `id` its own color again, starting from the shared one.
    func useOwnColor(_ id: WordList.ID) {
        guard let index = options.wordLists.firstIndex(where: { $0.id == id }) else { return }
        let (color, opacity) = options.highlightColor(ofList: index)
        options.wordLists[index].color = color
        options.wordLists[index].opacity = opacity
        options.wordLists[index].sharesColorWith = nil
    }

    /// Adds the words in the text file at `url` as a new list named after the file; false if it couldn't.
    @discardableResult
    func addWordList(from url: URL) -> Bool {
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= WordList.maximumFileSize else { throw AppFailure("“\(url.lastPathComponent)” is larger than 5 MB, too big for a word list.") }
            let data = try Data(contentsOf: url)
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { throw AppFailure("“\(url.lastPathComponent)” isn't a text file.") }
            let entries = WordList.entries(from: text)
            guard !entries.isEmpty else { throw AppFailure("“\(url.lastPathComponent)” has no words in it.") }
            addWordList(named: url.deletingPathExtension().lastPathComponent, entries: entries)
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    /// Adds a list, in the next standard highlighter color.
    func addWordList(named name: String, entries: [String] = []) {
        let colors = WordList.defaultColors
        options.wordLists.append(WordList(name: name, entries: entries, color: colors[options.wordLists.count % colors.count]))
    }

    /// Removes a list; lists that shared its color keep that color as their own.
    func removeWordList(_ id: WordList.ID) {
        guard let index = options.wordLists.firstIndex(where: { $0.id == id }) else { return }
        let removed = options.wordLists[index]
        for follower in options.wordLists.indices where options.wordLists[follower].sharesColorWith == id {
            options.wordLists[follower].color = removed.color
            options.wordLists[follower].opacity = removed.opacity
            options.wordLists[follower].sharesColorWith = nil
        }
        options.wordLists.remove(at: index)
    }

    /// Imports `url` as a background (the testable part of chooseBackground).
    func setBackground(from url: URL, back: Bool = false) {
        do {
            let name = try backgroundStore.importImage(from: url)
            if back { options.backBackgroundImage = name } else { options.backgroundImage = name }
            backgroundStore.removeUnused(keeping: [options.backgroundImage, options.backBackgroundImage])
        } catch {
            self.error = error.localizedDescription
        }
    }

    func removeBackground(back: Bool = false) {
        if back { options.backBackgroundImage = nil } else { options.backgroundImage = nil }
        backgroundStore.removeUnused(keeping: [options.backgroundImage, options.backBackgroundImage])
    }

    /// The chosen image's original file name, for display.
    func backgroundName(back: Bool = false) -> String? {
        (back ? options.backBackgroundImage : options.backgroundImage).map { ($0 as NSString).lastPathComponent }
    }

    func chooseBible() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Choose the folder containing separate Bible-book JSON files."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // Loading clears the comparison; compare the list again with the new Bible so the preview returns.
        comparesAfterLoading = comparison != nil
        load(url, source: .chosen)
    }

    /// Whether the Bible in use is the KJV that ships with the app.
    var usingBundledBible: Bool { bibleFolder != nil && bibleFolder?.standardizedFileURL == bundledFolder?.standardizedFileURL }

    /// Goes back to the bundled KJV from a chosen folder, which is then no longer remembered.
    func useBundledBible() {
        guard let bundledFolder, !usingBundledBible else { return }
        defaults.removeObject(forKey: Key.bibleBookmark)
        comparesAfterLoading = comparison != nil
        load(bundledFolder, source: .bundled)
    }

    func compare() {
        guard !busy, let bible else { return }
        operation?.cancel()
        let source = input, limit = activeLimit, unit = activeUnit
        busy = true
        error = ""
        warnings = []
        status = "Comparing…"
        let recent = recentComparisons
        operation = Task {
            let (selection, result) = await Task.detached(priority: .userInitiated) { () -> (Bible.Selection, Comparison?) in
                PerformanceTrace.measure("Verse Comparison") {
                    let key = RecentComparisons.Key(bible: ObjectIdentifier(bible), source: source, limit: limit, unit: unit)
                    if let saved = recent.comparison(for: key) {
                        PerformanceTrace.event("Comparison Cache Hit")
                        return saved
                    }
                    let selection = PerformanceTrace.measure("Verse Selection") { bible.select(source) }
                    guard selection.errors.isEmpty, !selection.verses.isEmpty else { return (selection, nil) }
                    let comparison = PerformanceTrace.measure("Comparison Build") {
                        switch limit {
                        case nil: Comparison(selection.verses, unit: unit)
                        case let limit? where limit.comparesWholeList: Comparison(selection.verses, outputLimit: limit.count, unit: unit)
                        case let limit?: Comparison(Array(selection.verses.prefix(limit.count)), unit: unit)
                        }
                    }
                    recent.save(selection, comparison, for: key)
                    return (selection, comparison)
                }
            }.value
            guard !Task.isCancelled else { return }
            busy = false
            guard input == source else {
                status = autoCompare ? "Comparing…" : "Input changed. Compare again."
                scheduleAutoCompare()
                return
            }
            guard let result else {
                error = selection.errors.isEmpty ? "Enter at least one verse." : selection.errors.joined(separator: "\n")
                return
            }
            comparisonID += 1
            clearOutput()
            comparison = result
            comparedInput = source
            comparedLimit = limit
            comparedUnit = unit
            selectedCount = selection.verses.count
            cardIndex = 0
            let total = selection.verses.count, shown = result.shown.count
            let summary = switch (shown < total, result.verses.count == total) {
            case (false, _): total == 1 ? "1 verse compared" : "\(total) verses compared"
            case (true, true): "First \(shown) of \(total) verses shown · all \(total) compared"
            case (true, false): "First \(shown) of \(total) verses compared"
            }
            let unitNote = switch unit {
            case .words: ""
            case .longestPhrases(let minimum): minimum > 2 ? " · longest shared phrases of \(minimum)+ words" : " · longest shared phrases"
            }
            let duplicates = switch selection.duplicates {
            case 0: ""
            case 1: " · 1 duplicate removed"
            default: " · \(selection.duplicates) duplicates removed"
            }
            status = "\(summary)\(unitNote)\(duplicates)"
            routineStatus = status
            refresh(immediately: true)
            // The limit may have changed while this compare ran (a new compare can't start until it ends).
            compareSettingsChanged()
        }
    }

    func validOptions() -> Bool {
        let textSizes: [Double]
        switch format {
        case .html: textSizes = [options.htmlSize]
        case .pdf: textSizes = content == .flashcards ? [options.pdfFrontSize, options.pdfBackSize] : [options.pdfSize]
        case .rtf: textSizes = [options.rtfSize]
        case .anki: textSizes = [options.ankiFrontSize, options.ankiBackSize]
        case .csv: textSizes = []
        }
        guard textSizes.allSatisfy({ $0.isFinite && (6...576).contains($0) }) else {
            error = "Text sizes must be between 6 and 576 points."
            return false
        }
        return true
    }

    /// What a preview was rendered from. Each format's last output is kept with its key, so switching
    /// formats back, or undoing an edit back to the compared text, reuses it instead of rendering again.
    private struct RenderKey: Equatable { let comparison: Int; let options: Options; let slot: Slot }
    /// One preview per content and format: the verses and the concordance each have their own HTML, PDF, ….
    private struct Slot: Hashable { let content: ExportContent; let format: ExportKind }
    /// Bumped for every new comparison, so outputs rendered from an older one never match.
    @ObservationIgnored private var comparisonID = 0
    private struct CachedPreview {
        let key: RenderKey
        let output: RenderOutput
    }
    @ObservationIgnored private var cachedPreviews = [Slot: CachedPreview]()

    /// Re-renders the preview for the current format, debounced so rapid setting changes (sliders, typing,
    /// color wells) render once; one-off actions (Compare, switching format or contents) pass
    /// `immediately` and skip the pause.
    /// The previous preview stays on screen until the new one is ready, so the web and PDF views load
    /// once per change instead of loading a blank page first (and the preview doesn't flicker).
    func refresh(immediately: Bool = false) {
        renderTask?.cancel()
        // While a slider is being dragged, the preview waits; it's rendered once when the slider is let go.
        guard !adjusting else { return }
        if previewNote != nil { previewNote = nil }
        if !error.isEmpty { error = "" }
        guard let comparison, showsComparison else { return }
        guard validOptions() else { return }
        // Anki cards are drawn on demand by the card preview; there is nothing to render here.
        guard format != .anki else { warnings = []; return }
        let slot = Slot(content: content, format: format)
        let key = RenderKey(comparison: comparisonID, options: options, slot: slot)
        if let cached = cachedPreviews[slot], cached.key == key {
            show(cached.output)
            return
        }
        let options = options, store = backgroundStore
        renderTask = Task {
            if !immediately { await Self.pause(200) }
            guard !Task.isCancelled else { return }
            // Cancelling this task (a newer setting change) cancels the render too, which then stops early.
            let cache = markingCache
            // A long list of verses (or of flash cards) shows its first screenful straight away, while the rest renders.
            if slot.content == .verses || slot.content == .flashcards, comparison.shown.count > Self.firstDrawVerses * 3 {
                let first = Task.detached(priority: .userInitiated) { Self.render(comparison, options, slot, store, cache, verseLimit: Self.firstDrawVerses) }
                let early = await withTaskCancellationHandler { await first.value } onCancel: { first.cancel() }
                guard !Task.isCancelled else { return }
                if case .success(let rendered) = early {
                    show(rendered, complete: false)
                    previewNote = slot.content == .flashcards
                        ? "Showing the first \(Self.firstDrawVerses) flash cards while the rest are prepared…"
                        : "Showing the first \(Self.firstDrawVerses) of \(comparison.shown.count) verses while the rest are prepared…"
                }
            }
            let work = Task.detached(priority: .userInitiated) { Self.render(comparison, options, slot, store, cache) }
            let output = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard !Task.isCancelled else { return }
            previewNote = nil
            switch output {
            case .success(let rendered):
                cachedPreviews[slot] = CachedPreview(key: key, output: rendered)
                show(rendered)
            case .failure(let error):
                self.error = error.localizedDescription
            }
        }
    }

    /// The documents behind the Anki card preview, kept while the comparison and settings stay the
    /// same, so its cards are built once rather than on every redraw (such as clicking Next).
    @ObservationIgnored private var cardDocumentsCache: (key: RenderKey, documents: Documents)?
    func cardDocuments() -> Documents? {
        guard let comparison else { return nil }
        let key = RenderKey(comparison: comparisonID, options: options, slot: Slot(content: .flashcards, format: .anki))
        if let cached = cardDocumentsCache, cached.key == key { return cached.documents }
        let documents = Documents(comparison: comparison, options: options)
        cardDocumentsCache = (key, documents)
        return documents
    }

    /// A rendered preview, plus the exact bytes to save when rendering already produced them.
    /// NSAttributedString is immutable here and only handed from the render task to the main actor.
    private struct RenderOutput: @unchecked Sendable {
        enum Display { case html(String, styled: NSAttributedString), rich(NSAttributedString), pdf(Data, anchors: [Int: PDFAnchor] = [:]) }
        let display: Display
        let exportData: Data?
        var overflowing = [String]()
        /// A word index's letter sections, for the index bar's A–Z.
        var sections = [String]()
    }
    /// How many verses a long list's quick first draw shows.
    nonisolated static let firstDrawVerses = 40
    /// While a long preview is still rendering after its first draw, a note saying so (nil otherwise).
    var previewNote: String?

    private nonisolated static func render(_ comparison: Comparison, _ options: Options, _ slot: Slot, _ store: BackgroundStore, _ cache: MarkingCache, verseLimit: Int? = nil) -> Result<RenderOutput, Error> {
        PerformanceTrace.measure("Preview Render") { Result {
            var documents = Documents(comparison: comparison, options: options)
            documents.backgroundStore = store
            documents.useMarkingCache(cache)
            documents.verseLimit = verseLimit
            if slot.content == .verses { documents.prepareMarking() }
            switch (slot.content, slot.format) {
            // Anki cards are previewed by the card preview, not rendered here.
            case (.verses, .pdf), (.flashcards, _):
                let pdf = try documents.pdf()
                return RenderOutput(display: .pdf(pdf.data, anchors: pdf.anchors), exportData: pdf.data, overflowing: pdf.overflowing)
            case (.verses, .rtf):
                return RenderOutput(display: .rich(documents.preview()), exportData: nil)
            case (.concordance, .pdf):
                let data = try documents.concordancePDF()
                return RenderOutput(display: .pdf(data), exportData: data, sections: documents.concordance().sections.map(\.title))
            case (.concordance, .rtf):
                return RenderOutput(display: .rich(documents.concordanceAttributed(links: true)), exportData: nil, sections: documents.concordance().sections.map(\.title))
            case (.concordance, .csv):
                let data = documents.concordanceCSV()
                return RenderOutput(display: .rich(Documents.plainTextPreview(data)), exportData: data)
            case (.concordance, _):
                let data = documents.concordanceHTML()
                let styled = documents.concordanceAttributed(size: options.htmlSize, links: true)
                return RenderOutput(display: .html(String(decoding: data, as: UTF8.self), styled: styled), exportData: data, sections: documents.concordance().sections.map(\.title))
            case (.verses, _):
                let data = documents.html()
                let styled = documents.preview(size: options.htmlSize)
                return RenderOutput(display: .html(String(decoding: data, as: UTF8.self), styled: styled), exportData: data)
            }
        } }
    }

    /// Puts a preview on screen. The verses and the concordance share the preview views, so a cached
    /// preview is re-applied when switching back; unchanged values are skipped so views don't reload.
    private func show(_ output: RenderOutput, complete: Bool = true) {
        defer {
            if content == .concordance, indexSections != output.sections { indexSections = output.sections }
            if complete, content.showsVerses, let verse = pendingVerseJump {
                pendingVerseJump = nil
                previewRequest = PreviewRequest(action: .verse(verse))
            }
        }
        switch output.display {
        case .html(let page, let styled):
            if html != page { html = page }
            if htmlStyled !== styled { htmlStyled = styled }
        case .rich(let text): if richText !== text { richText = text }
        case .pdf(let data, let anchors):
            if pdfData != data { pdfData = data }
            if pdfAnchors != anchors { pdfAnchors = anchors }
        }
        warnings = output.overflowing
    }

    /// Typing only hides the preview, so avoid republishing every preview property per keystroke;
    /// re-render only once the text matches the compared input again.
    /// Re-compares with the new verse limit or comparison unit when the current list is already
    /// compared, debounced so dragging the slider compares once it settles rather than on every step.
    private func compareSettingsChanged() {
        limitTask?.cancel()
        guard comparison != nil, input == comparedInput, activeLimit != comparedLimit || activeUnit != comparedUnit else { return }
        limitTask = Task { @MainActor in
            await Self.pause(250)
            guard !Task.isCancelled else { return }
            compare()
        }
    }

    private func inputChanged() {
        scheduleListCheck()
        if input == comparedInput { autoCompareTask?.cancel(); refresh(immediately: true); return }
        if !error.isEmpty { error = "" }
        // Without automatic comparing the last comparison's preview (and its page warnings) stays up.
        guard autoCompare else { return }
        renderTask?.cancel()
        if !warnings.isEmpty { warnings = [] }
        scheduleAutoCompare()
    }

    /// With automatic comparing on, compares once the list has stopped changing for a moment.
    private func scheduleAutoCompare() {
        autoCompareTask?.cancel()
        guard autoCompare, input != comparedInput else { return }
        autoCompareTask = Task { @MainActor in
            await Self.pause(400)
            // Wait out a Bible load, export or earlier compare, which compare() would otherwise skip.
            while busy, !Task.isCancelled { await Self.pause(150) }
            guard !Task.isCancelled, input != comparedInput else { return }
            compare()
        }
    }

    /// Drops every format's output; used when the comparison itself changes, so a preview of the old
    /// verses is never shown while the new one renders.
    private func clearOutput() {
        cachedPreviews = [:]
        if !html.isEmpty { html = "" }
        if pdfData != nil { pdfData = nil }
        if richText.length > 0 { richText = NSAttributedString(string: "") }
        if htmlStyled.length > 0 { htmlStyled = NSAttributedString(string: "") }
    }

    /// The references in text files dropped on the verse list: each file's text, trimmed, one after another.
    /// Nil when none is readable text (such as a picture) or a file is too large to be a verse list.
    nonisolated static func verseListText(fromFiles urls: [URL]) -> String? {
        var parts = [String]()
        for url in urls {
            guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 1_048_576,
                  let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16),
                  !text.contains("\0") else { return nil }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { parts.append(trimmed) }
        }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    /// The preview's zoom steps, from half size to three times; Actual Size is 1.
    nonisolated static let previewZoomSteps: [Double] = [0.5, 0.67, 0.75, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3]
    /// The next zoom step up (or down) from `zoom`, staying within the steps.
    nonisolated static func previewZoom(from zoom: Double, larger: Bool) -> Double {
        let steps = previewZoomSteps
        return larger ? steps.first { $0 > zoom + 0.001 } ?? steps.last! : steps.last { $0 < zoom - 0.001 } ?? steps.first!
    }

    /// Waits before reacting to a change, so a burst of changes is handled once.
    private static func pause(_ milliseconds: Double) async {
        try? await Task.sleep(for: .milliseconds(milliseconds))
    }

    /// Coalesces rapid typing, stepper clicks and color adjustments into one settings write.
    private func schedulePersistence() {
        persistenceTask?.cancel()
        let input = input, options = options, defaults = defaults
        persistenceTask = Task { @MainActor in
            await Self.pause(350)
            guard !Task.isCancelled else { return }
            defaults.set(input, forKey: Key.input)
            save(options)
        }
    }

    func export() {
        guard ready, let comparison else { return }
        guard validOptions() else { return }
        let selected = format, selectedContent = content, options = options, store = backgroundStore, cache = markingCache
        let slot = Slot(content: selectedContent, format: selected)
        let key = RenderKey(comparison: comparisonID, options: options, slot: slot)
        let cached = cachedPreviews[slot]
        let cachedData = cached?.key == key ? cached?.output.exportData : nil
        let cachedOverflow = cached?.key == key ? cached?.output.overflowing ?? [] : []
        let name = filename.trimmingCharacters(in: .whitespacesAndNewlines)
        let deckName = name.isEmpty ? Self.defaultFilename : name
        let panel = NSSavePanel()
        // A word index is named after its title: "… Word Index" or "… Phrase Index".
        let indexSuffix = comparison.unit != .words && options.concordanceOfPhrases ? " Phrase Index" : " Word Index"
        panel.nameFieldStringValue = (selectedContent == .concordance ? deckName + indexSuffix : deckName) + "." + selected.ext
        panel.allowedContentTypes = [UTType(filenameExtension: selected.ext) ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // The name chosen is suggested next time (and names the next Anki deck), without a word index's suffix.
        var chosen = url.deletingPathExtension().lastPathComponent
        if selectedContent == .concordance, chosen.hasSuffix(indexSuffix) { chosen = String(chosen.dropLast(indexSuffix.count)) }
        if !chosen.isEmpty, chosen != filename { filename = chosen }
        busy = true
        error = ""
        status = "Creating \(selected.rawValue)…"
        exportTask = Task {
            let result = await Task.detached(priority: .userInitiated) {
                PerformanceTrace.measure("Export") { Result { () throws -> [String] in
                    let data: Data
                    var overflow = [String]()
                    if let cachedData {
                        data = cachedData
                        overflow = cachedOverflow
                    } else {
                        var documents = Documents(comparison: comparison, options: options)
                        documents.backgroundStore = store
                        documents.useMarkingCache(cache)
                        if selectedContent == .verses { documents.prepareMarking() }
                        switch (selectedContent, selected) {
                        case (.verses, .html): data = documents.html()
                        case (.verses, .rtf): data = documents.rtf()
                        case (.verses, .pdf), (.flashcards, .pdf): let pdf = try documents.pdf(); data = pdf.data; overflow = pdf.overflowing
                        case (.flashcards, .anki): data = try Anki.package(documents, deckName: deckName)
                        case (.concordance, .html): data = documents.concordanceHTML()
                        case (.concordance, .rtf): data = try documents.concordanceRTF()
                        case (.concordance, .pdf): data = try documents.concordancePDF()
                        case (.concordance, .csv): data = documents.concordanceCSV()
                        case (.verses, .csv), (.verses, .anki), (.flashcards, .html), (.flashcards, .rtf), (.flashcards, .csv), (.concordance, .anki): throw AppFailure("\(selectedContent.rawValue) can't be exported as \(selected.rawValue).")
                        }
                    }
                    try data.write(to: url, options: .atomic)
                    return overflow
                } }
            }.value
            busy = false
            switch result {
            case .success(let overflow):
                warnings = overflow
                status = "Saved \(url.lastPathComponent)"
            case .failure(let error):
                self.error = error.localizedDescription
                status = "Export failed. Adjust settings and retry."
            }
        }
    }
}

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

    /// Puts an example in the verse list and compares it. Edit → Undo puts back the list that was there.
    func useExample(_ list: String) {
        replaceList(with: list, actionName: "Use Example")
    }

    /// Replaces the verse list and compares it, undoably (and redoably).
    private func replaceList(with list: String, actionName: String) {
        let previous = input
        input = list
        compare()
        guard previous != list else { return }
        undoManager?.registerUndo(withTarget: self) { model in model.replaceList(with: previous, actionName: actionName) }
        undoManager?.setActionName(actionName)
    }

    // MARK: Marking styles

    /// The style the current marking matches, built-in or saved, if any.
    var currentMarkingStyle: MarkingStyle? {
        (MarkingStyle.builtIn + markingStyles).first { options.marksLike($0.options) }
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

    /// Shows what the compared list says about a word clicked in the preview. Clicks on anything that
    /// isn't a word of the verses (a reference, a number, the key) are ignored.
    func study(_ word: String, inVerse verse: Int? = nil) {
        guard let comparison, let key = Comparison.keys(in: word).first, let count = comparison.counts[key] else { return }
        let names = Dictionary(uniqueKeysWithValues: shownVerses.map { ($0.index, $0.reference) })
        let verses = (comparison.references[key] ?? []).map { index in
            (index, names[index] ?? { let v = comparison.verses[index].verse; return "\(v.book) \(v.chapter):\(v.number)" }())
        }
        studiedWord = WordStudy(word: word, key: key, count: count, verses: verses, clickedIn: verse)
    }

    /// Finds the studied word through the preview, one match at a time (⌘G for the next).
    func findStudiedWord() {
        guard let studiedWord else { return }
        findText = studiedWord.word
        findShown = true
        findNext()
    }

    /// Prints what's shown (the verses, flash cards or word index) as its PDF export would look, with the
    /// system print dialog, whose PDF menu also saves or previews it. Flash cards print one per page.
    func print() {
        guard let comparison, validOptions() else { return }
        let selectedContent = content, options = options, store = backgroundStore, cache = markingCache
        // The PDF made for the preview, when it's current, is printed as it is.
        let key = RenderKey(comparison: comparisonID, options: options, slot: Slot(content: selectedContent, format: .pdf))
        let cached = cachedPreviews[key.slot].flatMap { $0.key == key ? $0.output.exportData : nil }
        busy = true
        error = ""
        status = "Preparing to print…"
        exportTask = Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { () throws -> Data in
                    if let cached { return cached }
                    var documents = Documents(comparison: comparison, options: options)
                    documents.backgroundStore = store
                    documents.useMarkingCache(cache)
                    if selectedContent == .verses { documents.prepareMarking() }
                    return selectedContent == .concordance ? try documents.concordancePDF() : try documents.pdf().data
                }
            }.value
            busy = false
            status = ""
            switch result {
            case .success(let data):
                guard let document = PDFDocument(data: data) else { error = "The pages couldn't be prepared for printing."; return }
                let info = NSPrintInfo.shared.copy() as! NSPrintInfo
                info.jobDisposition = .spool
                // The pages are already laid out at their size; printing fits them to the paper.
                guard let operation = document.printOperation(for: info, scalingMode: .pageScaleToFit, autoRotate: true) else { return }
                operation.jobTitle = filename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Self.defaultFilename : filename
                if let window = NSApp.keyWindow ?? NSApp.mainWindow {
                    operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
                } else {
                    operation.run()
                }
            case .failure(let failure):
                error = failure.localizedDescription
            }
        }
    }
}

/// The last few comparisons with what they were made from, newest first. Comparisons never change, so
/// one made from the same Bible, list, limit and unit can be shown again as it is. Up to four are kept,
/// fewer when they're long (about 4 MB per 600 verses): older ones go once the total passes the budget,
/// though the newest is always kept.
final class RecentComparisons: Sendable {
    struct Key: Equatable, Sendable {
        let bible: ObjectIdentifier, source: String, limit: AppModel.VerseLimit?, unit: ComparisonUnit
    }
    private static let kept = 4
    static let verseBudget = 2_000
    private let entries = Locked<[(key: Key, selection: Bible.Selection, comparison: Comparison)]>([])

    func comparison(for key: Key) -> (Bible.Selection, Comparison)? {
        entries.withLock { entries in entries.first { $0.key == key }.map { ($0.selection, $0.comparison) } }
    }
    func save(_ selection: Bible.Selection, _ comparison: Comparison, for key: Key) {
        entries.withLock { entries in
            entries.removeAll { $0.key == key }
            entries.insert((key, selection, comparison), at: 0)
            if entries.count > Self.kept { entries.removeLast() }
            while entries.count > 1, entries.reduce(0, { $0 + $1.comparison.verses.count }) > Self.verseBudget { entries.removeLast() }
        }
    }
}

