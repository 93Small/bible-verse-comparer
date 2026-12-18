import AppKit
import Observation
import os
import PDFKit
import UniformTypeIdentifiers

/// Intervals shown in Instruments' Points of Interest track. Keeping the wrapper here makes the
/// production paths measurable without changing their results or maintaining a separate profiler build.
enum PerformanceTrace {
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
    /// PNG images of the PDF's pages (one per page or card side) with a transparent background, for
    /// image editors and design tools such as GIMP, Photoshop and Canva.
    case png = "PNG"
    /// SVG drawings of the PDF's pages, the same way: transparent, and the letters drawn as shapes, so
    /// they scale to any size and need no fonts.
    case svg = "SVG"
    var id: String { rawValue }
    var ext: String { self == .anki ? "apkg" : rawValue.lowercased() }
    /// Laid out in pages, with the PDF settings (font, page size, text sizes, card layout).
    var isPaged: Bool { self == .pdf || isPageImages }
    /// Saved as a folder of transparent pages, one file per page or card side (PNG and SVG).
    var isPageImages: Bool { self == .png || self == .svg }
    /// The symbol beside the format's name in the toolbar's menu.
    var systemImage: String {
        switch self {
        case .html: "globe"
        case .pdf: "doc.richtext"
        case .rtf: "doc.text"
        case .anki: "rectangle.stack"
        case .csv: "tablecells"
        case .png: "photo"
        case .svg: "scribble.variable"
        }
    }
    /// What the format is for, in a few words (the toolbar's tooltip).
    var summary: String {
        switch self {
        case .html: "a web page"
        case .pdf: "pages to print or share"
        case .rtf: "styled text for Pages or Word"
        case .anki: "a deck for the Anki flash-card app"
        case .csv: "a spreadsheet"
        case .png: "transparent images of the pages"
        case .svg: "transparent vector drawings of the pages"
        }
    }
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
        case .verses: [.html, .pdf, .rtf, .png, .svg]
        case .flashcards: [.pdf, .anki, .png, .svg]
        case .concordance: [.html, .pdf, .rtf, .csv, .png, .svg]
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
        /// The built-in word lists already offered, so one added in a later version is offered once too.
        static let builtInWordListsOffered = "builtInWordListsOffered"
        /// How much the preview is enlarged on screen (View → Zoom In/Out); exports keep their own sizes.
        static let previewZoom = "previewZoom"
        static let limitVerses = "limitVerses", verseLimit = "verseLimit", limitComparesWholeList = "limitComparesWholeList"
        /// Security-scoped bookmark to the Bible folder the user chose, reopened at launch.
        static let bibleBookmark = "bibleFolderBookmark"
        /// The built-in translation in use (KJV when not set), unless a chosen folder is.
        static let translation = "translation"
        /// Everything Reset All Settings resets. The verse list is the user's content, so it is kept.
        static let resettable = [options, format, filename, content, versesShown, settingsShown, previewZoom, bibleBookmark, translation, limitVerses, verseLimit, limitComparesWholeList, autoCompare, markPhrases, longestPhraseMinimum]
            + sectionNames.map(section)
    }

    /// Restores every setting to its default (the verse list is kept), including going back to the
    /// bundled KJV. Removing the stored values also resets the @AppStorage pins and section states,
    /// which observe UserDefaults and update at once.
    func restoreDefaults() {
        // Word lists are the user's content, like the verse list, so they survive a reset.
        let lists = options.wordLists
        let notes = options.verseNotes
        options = Options()
        options.wordLists = lists
        options.verseNotes = notes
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
    /// What counts as the same word for the next comparison. Only the built-in KJV has Strong's numbers;
    /// with another Bible, words are matched by spelling instead.
    var activeMatching: WordMatching { options.wordMatching == .strongs && !strongsAvailable ? .exact : options.wordMatching }
    /// Whether the Bible in use has Strong's numbers (the built-in KJV).
    var strongsAvailable: Bool { translation == .kjv }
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
    /// What the last comparison found beyond the verse count: a limit, phrases, word forms, duplicates.
    private(set) var comparedNotes = ""
    /// The subtitle while the verse list is shown, which has the counts and what the comparison found
    /// under it: just the list's name, if it has one (its file or title page title).
    var windowSubtitleBesideList: String {
        guard comparison != nil, !comparedInput.isEmpty else { return routineStatus }
        let title = options.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return listFile?.deletingPathExtension().lastPathComponent ?? (options.titlePage && !title.isEmpty ? title : "")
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
    /// The HTML preview's content as styled text: the HTML preview shows this, since the app has no
    /// network permission, which WebKit needs to draw pages in the sandbox.
    var htmlStyled = NSAttributedString(string: "")
    var comparison: Comparison? { didSet { studiedWord = nil } }
    var comparedInput = ""
    /// The limit the current comparison was made with; a different active limit means it's out of date.
    var comparedLimit: VerseLimit?
    /// What the current comparison counted; a different choice means it's out of date.
    var comparedUnit = ComparisonUnit.words
    var comparedMatching = WordMatching.exact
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
    /// Whether the Search the Bible sheet is shown.
    var showingBibleSearch = false
    /// Whether the Related Verses sheet is shown.
    var showingRelatedVerses = false
    var showingNotes = false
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
    @ObservationIgnored var pendingVerseJump: Int?

    @ObservationIgnored let defaults: UserDefaults
    @ObservationIgnored var bible: Bible? { didSet { if bible !== oldValue { searchCache = nil } } }
    /// The loaded Bible's search index, built the first time Search the Bible is used.
    @ObservationIgnored var searchCache: BibleSearch?
    /// The folder the current Bible was loaded from; nil while loading or after a failed load.
    var bibleFolder: URL?
    @ObservationIgnored let bundledFolder = Bundle.main.resourceURL?.appendingPathComponent("Bible Books")
    /// The bundled KJV never changes, so it's read once per launch and shared: going back to it after a
    /// chosen folder (or Reset All Settings) is instant, and the tests' many models load it once.
    private static let bundledBible = Bundle.main.resourceURL.map { resources in
        Task.detached(priority: .userInitiated) {
            PerformanceTrace.measure("Bible Load") {
                Result { try Bible(folder: resources.appendingPathComponent("Bible Books")) }
            }
        }
    }

    /// Short label for the loaded Bible folder: "KJV (built in)" for a built-in translation, otherwise its
    /// path with the home folder shown as "~". (The views truncate it from the front to fit.)
    var bibleFolderLabel: String {
        guard let folder = bibleFolder else { return "Choose Bible folder…" }
        if let translation = Translation.at(folder) { return "\(translation.rawValue) (built in)" }
        return Self.abbreviatingHome(folder.path)
    }
    /// The built-in translation in use; nil for a chosen folder (or while loading).
    var translation: Translation? { Translation.at(bibleFolder) }

    /// Replaces the user's real home folder with "~". NSString.abbreviatingWithTildeInPath can't be
    /// used: in the App Sandbox it treats the app's private container as the home folder.
    static func abbreviatingHome(_ path: String) -> String {
        guard let entry = getpwuid(getuid()), let dir = entry.pointee.pw_dir else { return path }
        let home = String(cString: dir)
        if path == home { return "~" }
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }
    /// The current load or compare; starting a new one cancels it.
    @ObservationIgnored var operation: Task<Void, Never>?
    @ObservationIgnored private var renderTask: Task<Void, Never>?
    @ObservationIgnored var exportTask: Task<Void, Never>?
    @ObservationIgnored private var persistenceTask: Task<Void, Never>?
    @ObservationIgnored private var limitTask: Task<Void, Never>?
    @ObservationIgnored private var autoCompareTask: Task<Void, Never>?

    var ready: Bool { comparison != nil && input == comparedInput && activeLimit == comparedLimit && activeUnit == comparedUnit && activeMatching == comparedMatching && !busy }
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
    /// Font files loaded for the pages (Load Font…), and what's in it.
    @ObservationIgnored let fontStore: FontStore
    var loadedFonts = [FontStore.LoadedFont]()
    /// Marked verses kept between renders, so a change to an output-only setting (format, size, font,
    /// page…) doesn't mark every verse again.
    @ObservationIgnored let markingCache = MarkingCache()
    /// The last few comparisons, so turning Shared phrases off and on, or moving a slider back, reuses
    /// them instead of comparing again.
    @ObservationIgnored let recentComparisons = RecentComparisons()

    /// Set at launch (by the window, not by tests) so the saved list is compared once the Bible has loaded,
    /// and the preview is ready when the window opens.
    @ObservationIgnored var comparesAfterLoading: Bool

    /// `backgroundStore` defaults to the app's own store only with the app's own settings (`.standard`):
    /// a model with other settings, such as a test's, gets an empty store of its own, so tidying up its
    /// unused images (Reset All Settings, choosing an image) can never delete the user's.
    init(defaults: UserDefaults = .standard, bibleFolder: URL? = Bundle.main.resourceURL?.appendingPathComponent("Bible Books"), backgroundStore: BackgroundStore? = nil, fontStore: FontStore? = nil, preloadsWordLists: Bool = false, comparesAtLaunch: Bool = false) {
        self.defaults = defaults
        comparesAfterLoading = comparesAtLaunch
        self.backgroundStore = backgroundStore ?? (defaults === UserDefaults.standard ? .shared
            : BackgroundStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent("Backgrounds-\(UUID().uuidString)", isDirectory: true)))
        // Like the backgrounds, the user's loaded fonts belong to the app's own settings only.
        self.fontStore = fontStore ?? (defaults === UserDefaults.standard ? .shared
            : FontStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent("Fonts-\(UUID().uuidString)", isDirectory: true)))
        self.fontStore.registerAll()
        loadedFonts = self.fontStore.fonts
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
        if preloadsWordLists { offerNewBuiltInWordLists() }
        let hadBookmark = defaults.data(forKey: Key.bibleBookmark) != nil
        if let remembered = rememberedBibleFolder() {
            load(remembered, source: .remembered)
        } else if let folder = bibleFolder {
            // The built-in translation used last, in place of the KJV the app starts with.
            let saved = defaults.string(forKey: Key.translation).flatMap(Translation.init(rawValue:))
            let start = Translation.at(folder) == .kjv ? saved?.folder() ?? folder : folder
            // A bookmark that no longer resolves (typically: the folder was deleted) falls back with a note.
            load(start, source: .bundled, statusPrefix: hadBookmark ? Self.unavailableNote : "")
        } else {
            error = "The built-in Bible wasn't found. Choose a Bible Books folder (File → Choose Bible Folder…)."
        }
        Self.watchMemoryPressure(self)
    }

    isolated deinit {
        persistenceTask?.cancel()
        defaults.set(input, forKey: Key.input)
        save(options)
    }

    /// The word lists as last saved, so they're written only when they change.
    @ObservationIgnored private var savedWordLists: [WordList]?

    /// Writes the settings, and the word lists only if they changed since last saved.
    func save(_ options: Options) {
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
    var recentLists = [RecentList]()
    /// Marking styles the user saved, in the order saved (the built-in ones are MarkingStyle.builtIn).
    var markingStyles = [MarkingStyle]()
    static let recentListLimit = 8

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

    func compare() {
        guard !busy, let bible else { return }
        operation?.cancel()
        let source = input, limit = activeLimit, unit = activeUnit, matching = activeMatching
        busy = true
        error = ""
        warnings = []
        status = "Comparing…"
        let recent = recentComparisons
        operation = Task {
            let (selection, result) = await Task.detached(priority: .userInitiated) { () -> (Bible.Selection, Comparison?) in
                PerformanceTrace.measure("Verse Comparison") {
                    let key = RecentComparisons.Key(bible: ObjectIdentifier(bible), source: source, limit: limit, unit: unit, matching: matching)
                    if let saved = recent.comparison(for: key) {
                        PerformanceTrace.event("Comparison Cache Hit")
                        return saved
                    }
                    let selection = PerformanceTrace.measure("Verse Selection") { bible.select(source) }
                    let strongs = matching == .strongs ? StrongsIndex.shared : nil
                    guard selection.errors.isEmpty, !selection.verses.isEmpty else { return (selection, nil) }
                    let comparison = PerformanceTrace.measure("Comparison Build") {
                        switch limit {
                        case nil: Comparison(selection.verses, unit: unit, matching: matching, strongs: strongs)
                        case let limit? where limit.comparesWholeList: Comparison(selection.verses, outputLimit: limit.count, unit: unit, matching: matching, strongs: strongs)
                        case let limit?: Comparison(Array(selection.verses.prefix(limit.count)), unit: unit, matching: matching, strongs: strongs)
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
            comparedMatching = matching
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
            let matchingNote = switch matching {
            case .exact: ""
            case .forms: " · word forms counted as one word"
            case .strongs: " · counted by Strong’s numbers"
            }
            status = "\(summary)\(unitNote)\(matchingNote)\(duplicates)"
            routineStatus = status
            // Beside the verse list, which counts the verses itself, the subtitle needs only what it doesn't say.
            comparedNotes = ((shown < total ? [summary] : []) + [unitNote, matchingNote, duplicates].filter { !$0.isEmpty }.map { String($0.dropFirst(3)) })
                .joined(separator: " · ")
            refresh(immediately: true)
            // The limit may have changed while this compare ran (a new compare can't start until it ends).
            compareSettingsChanged()
        }
    }

    func validOptions() -> Bool {
        let textSizes: [Double]
        switch format {
        case .html: textSizes = [options.htmlSize]
        case .pdf, .png, .svg: textSizes = content == .flashcards ? [options.pdfFrontSize, options.pdfBackSize] : [options.pdfSize]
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
    struct RenderKey: Equatable { let comparison: Int; let options: Options; let slot: Slot }
    /// One preview per content and format: the verses and the concordance each have their own HTML, PDF, ….
    struct Slot: Hashable { let content: ExportContent; let format: ExportKind }
    /// Bumped for every new comparison, so outputs rendered from an older one never match.
    @ObservationIgnored var comparisonID = 0
    struct CachedPreview {
        let key: RenderKey
        let output: RenderOutput
    }
    @ObservationIgnored var cachedPreviews = [Slot: CachedPreview]()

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
    struct RenderOutput: @unchecked Sendable {
        /// An HTML page comes with its styled text, which the preview shows.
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
            // PNG and SVG pages are the PDF's, transparent: no background image behind the text.
            var documents = Documents(comparison: comparison, options: slot.format.isPageImages ? options.transparent : options)
            documents.backgroundStore = store
            documents.useMarkingCache(cache)
            documents.verseLimit = verseLimit
            if slot.content == .verses { documents.prepareMarking() }
            switch (slot.content, slot.format) {
            // Anki cards are previewed by the card preview, not rendered here.
            case (.verses, .pdf), (.verses, .png), (.verses, .svg), (.flashcards, _):
                let pdf = try documents.pdf()
                return RenderOutput(display: .pdf(pdf.data, anchors: pdf.anchors), exportData: pdf.data, overflowing: pdf.overflowing)
            case (.verses, .rtf):
                return RenderOutput(display: .rich(documents.preview()), exportData: nil)
            case (.concordance, .pdf), (.concordance, .png), (.concordance, .svg):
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
        guard comparison != nil, input == comparedInput, activeLimit != comparedLimit || activeUnit != comparedUnit || activeMatching != comparedMatching else { return }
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
}

/// The last few comparisons with what they were made from, newest first. Comparisons never change, so
/// one made from the same Bible, list, limit and unit can be shown again as it is. Up to four are kept,
/// fewer when they're long (about 4 MB per 600 verses): older ones go once the total passes the budget,
/// though the newest is always kept.
final class RecentComparisons: Sendable {
    struct Key: Equatable, Sendable {
        let bible: ObjectIdentifier, source: String, limit: AppModel.VerseLimit?, unit: ComparisonUnit
        var matching = WordMatching.exact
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

