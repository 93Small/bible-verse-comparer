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

/// App state. The verse list and export settings are saved to UserDefaults whenever they change.
@MainActor @Observable final class AppModel {
    typealias Key = PreferencesStore.Key
    static let defaultInput = AppDefaults.defaultInput
    static let defaultFilename = AppDefaults.defaultFilename
    static let defaultVerseLimit = AppDefaults.defaultVerseLimit
    static let maximumVerseLimit = AppDefaults.maximumVerseLimit
    @ObservationIgnored private let preferences: PreferencesStore

    /// Restores every setting to its default (the verse list is kept), including going back to the
    /// bundled KJV. Removing the stored values also resets the @AppStorage pins and section states,
    /// which observe UserDefaults and update at once.
    func restoreDefaults() {
        // Word lists are the user's content, like the verse list, so they survive a reset.
        let lists = options.wordLists
        let notes = options.verseNotes
        let exclusions = options.listExclusions, additions = options.listAdditions
        options = Options()
        options.wordLists = lists
        options.verseNotes = notes
        options.listExclusions = exclusions
        options.listAdditions = additions
        let settings = AppDefaults()
        content = settings.content
        format = settings.format
        filename = settings.filename
        limitVerses = settings.limitVerses
        verseLimit = settings.verseLimit
        limitComparesWholeList = settings.limitComparesWholeList
        autoCompare = settings.autoCompare
        markPhrases = settings.markPhrases
        longestPhraseMinimum = settings.longestPhraseMinimum
        undoManager?.setActionName("Reset All Settings")
        preferences.reset()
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
    /// Re-compare by itself shortly after the verse list stops changing. Enabled by default.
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
    var indexNeedsPhrases: Bool { content == .concordance && options.indexEntries == .phrases }
    /// What counts as the same word for the next comparison. Only the built-in KJV has Strong's numbers;
    /// with another Bible, words are matched by spelling instead.
    var activeMatching: WordMatching { options.wordMatching == .strongs && !strongsAvailable ? .exact : options.wordMatching }
    /// Whether the Bible in use has Strong's numbers (the built-in KJV).
    var strongsAvailable: Bool { translation == .kjv }
    var activeUnit: ComparisonUnit {
        markPhrases || cardsNeedPhrases || indexNeedsPhrases ? .longestPhrases(minimum: longestPhraseMinimum) : .words
    }
    struct VerseLimit: Equatable, Sendable { let count: Int; let comparesWholeList: Bool }
    var activeLimit: VerseLimit? { limitVerses ? VerseLimit(count: verseLimit, comparesWholeList: limitComparesWholeList) : nil }
    /// How many verses the last comparison's list selected before the limit, for the slider's range.
    var selectedCount = 0
    var status = "Loading the bundled KJV…"
    /// Keep the last successful destination available from File even after dismissal.
    private(set) var lastExportURL: URL?
    private(set) var exportNotice: String?

    func exportCompleted(at url: URL, format: ExportKind, images: Int) {
        lastExportURL = url
        let detail = images == 0 ? url.lastPathComponent
            : "\(images) \(format.rawValue) \(images == 1 ? "image" : "images") in \(url.lastPathComponent)"
        exportNotice = "Export complete — \(detail)"
        status = routineStatus
    }

    func dismissExportNotice() {
        exportNotice = nil
    }

    func revealLastExport() {
        guard let url = lastExportURL else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        exportNotice = nil
        guard FileManager.default.fileExists(atPath: url.path) else {
            lastExportURL = nil
            error = "Couldn’t find “\(url.lastPathComponent)”. It may have been moved or deleted."
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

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
        let name = (studyFile ?? listFile)?.deletingPathExtension().lastPathComponent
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
        return (studyFile ?? listFile)?.deletingPathExtension().lastPathComponent ?? (options.titlePage && !title.isEmpty ? title : "")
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
    var showingWordStudy = false
    /// Whether the Search the Bible sheet is shown.
    var showingBibleSearch = false
    var bibleSearchQuery = ""
    var requestedSetting: SettingsDestination?
    var editorRequest: EditorRequest?

    struct EditorRequest: Identifiable {
        let id = UUID()
        var line: Int? = nil
    }

    var needsPhraseGuidance: Bool {
        guard ready, let comparison, comparison.unit != .words else { return false }
        let showsPhrases = content == .verses ? markPhrases : indexNeedsPhrases
        return showsPhrases && comparison.wholePhrases.allSatisfy { $0.isEmpty }
    }

    var needsCardGuidance: Bool {
        ready && content == .flashcards && options.cardFocus.isFocused && cardDocuments()?.flashcards.isEmpty == true
    }

    var showWelcome = false
    var tourStep: TourStep?
    // Reading is temporary. Keep the saved panel preferences and study untouched.
    var readingMode = false
    var canEnterReadingMode: Bool {
        tourStep == nil && showsComparison && !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func welcomeAppeared() {
        defaults.set(true, forKey: Key.welcomeSeen)
    }

    func startTour() {
        readingMode = false
        showWelcome = false
        if input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           bible != nil, !busy, let example = Self.examples.first {
            useExample(example.list)
        }
        tourStep = .references
    }

    func searchBible(for word: String) {
        bibleSearchQuery = word
        showingBibleSearch = true
    }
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

    /// Parses the verse list once, producing both the combined selection and each line's note.
    nonisolated static func checkList(_ input: String, in bible: Bible) -> (selection: Bible.Selection, notes: [Int: LineNote]) {
        var chosen = [Verse](), errors = [String](), duplicates = 0, references = 0
        var globalSeen = Set<String>(), notesSeen = Set<String>()
        var notes = [Int: LineNote]()
        for (number, line) in input.components(separatedBy: .newlines).enumerated() {
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            let lineSelection = bible.select(line)
            references += lineSelection.references
            duplicates += lineSelection.duplicates
            for error in lineSelection.errors {
                if error.hasPrefix("Line 1: ") {
                    errors.append("Line \(number + 1): " + error.dropFirst("Line 1: ".count))
                } else {
                    errors.append(error)
                }
            }
            for verse in lineSelection.verses {
                if globalSeen.insert(verse.reference).inserted { chosen.append(verse) } else { duplicates += 1 }
            }
            if let firstError = lineSelection.errors.first {
                // The message without its "Line 1:" (it's about this line).
                let message = firstError.hasPrefix("Line 1: ") ? String(firstError.dropFirst("Line 1: ".count)) : firstError
                notes[number] = LineNote(text: "⚠︎ " + message, problem: true)
                continue
            }
            let added = lineSelection.verses.filter { notesSeen.insert($0.reference).inserted }.count
            let total = lineSelection.verses.count
            let text = added == 0 ? "already listed"
                : added < total ? "\(added) new of \(total)"
                : added == 1 ? "1 verse" : "\(added) verses"
            notes[number] = LineNote(text: text, problem: false)
        }
        return (Bible.Selection(verses: chosen, errors: errors, duplicates: duplicates, references: references), notes)
    }

    /// Each line's note: how many verses it adds (or that they're all listed earlier), or why it can't be read.
    nonisolated static func lineNotes(_ input: String, in bible: Bible) -> [Int: LineNote] {
        checkList(input, in: bible).notes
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
            let (selection, notes) = await Task.detached(priority: .utility) { Self.checkList(source, in: bible) }.value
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
    @ObservationIgnored private let comparisonEngine = ComparisonEngine()

    /// Set at launch (by the window, not by tests) so the saved list is compared once the Bible has loaded,
    /// and the preview is ready when the window opens.
    @ObservationIgnored var comparesAfterLoading: Bool

    /// `backgroundStore` defaults to the app's own store only with the app's own settings (`.standard`):
    /// a model with other settings, such as a test's, gets an empty store of its own, so tidying up its
    /// unused images (Reset All Settings, choosing an image) can never delete the user's.
    init(defaults: UserDefaults = .standard, bibleFolder: URL? = Bundle.main.resourceURL?.appendingPathComponent("Bible Books"), backgroundStore: BackgroundStore? = nil, fontStore: FontStore? = nil, preloadsWordLists: Bool = false, comparesAtLaunch: Bool = false) {
        self.defaults = defaults
        showWelcome = defaults.object(forKey: Key.input) == nil && !defaults.bool(forKey: Key.welcomeSeen)
        let preferences = PreferencesStore(defaults: defaults)
        self.preferences = preferences
        comparesAfterLoading = comparesAtLaunch
        self.backgroundStore = backgroundStore ?? (defaults === UserDefaults.standard ? .shared
            : BackgroundStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent("Backgrounds-\(UUID().uuidString)", isDirectory: true)))
        // Like the backgrounds, the user's loaded fonts belong to the app's own settings only.
        self.fontStore = fontStore ?? (defaults === UserDefaults.standard ? .shared
            : FontStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent("Fonts-\(UUID().uuidString)", isDirectory: true)))
        self.fontStore.registerAll()
        loadedFonts = self.fontStore.fonts
        input = defaults.string(forKey: Key.input) ?? Self.defaultInput
        let settings = preferences.loadSettings()
        options = preferences.loadOptions(for: settings)
        content = settings.content
        format = settings.format
        filename = settings.filename
        limitVerses = settings.limitVerses
        verseLimit = settings.verseLimit
        limitComparesWholeList = settings.limitComparesWholeList
        autoCompare = settings.autoCompare
        markPhrases = settings.markPhrases
        longestPhraseMinimum = settings.longestPhraseMinimum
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
        savePreferences(options)
    }

    // MARK: Verse list files

    /// The file the verse list was last opened from or saved to, so Save writes there again.
    var listFile: URL?
    var studyFile: URL?
    var studyCreated: Date?
    @ObservationIgnored private var personalLibrary: (notes: [String: String], lists: [WordList], exclusions: [String: [String]], additions: [String: [String: UUID]])?

    // Opened studies own their notes and lists. Keep the personal library intact across launches.
    func beginStudy() {
        if personalLibrary == nil { personalLibrary = (options.verseNotes, options.wordLists, options.listExclusions, options.listAdditions) }
        undoRunTask?.cancel()
        undoRunTask = nil
        limitTask?.cancel()
        autoCompareTask?.cancel()
        operation?.cancel()
        renderTask?.cancel()
        busy = false
        comparison = nil
        comparedInput = ""
        clearOutput()
    }

    func leaveStudy() {
        studyFile = nil
        studyCreated = nil
        if let personalLibrary {
            options.verseNotes = personalLibrary.notes
            options.wordLists = personalLibrary.lists
            options.listExclusions = personalLibrary.exclusions
            options.listAdditions = personalLibrary.additions
            self.personalLibrary = nil
            undoManager?.removeAllActions()
        }
    }

    private func savePreferences(_ options: Options) {
        var saved = options
        if let personalLibrary {
            saved.verseNotes = personalLibrary.notes
            saved.wordLists = personalLibrary.lists
            saved.listExclusions = personalLibrary.exclusions
            saved.listAdditions = personalLibrary.additions
        }
        preferences.save(saved)
    }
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
        let engine = comparisonEngine
        operation = Task {
            let (selection, result) = await Task.detached(priority: .userInitiated) {
                engine.compare(source, in: bible, limit: limit, unit: unit, matching: matching)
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
    typealias Slot = PreviewRenderer.Slot
    typealias RenderOutput = PreviewRenderer.RenderOutput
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
            if slot.content == .verses || slot.content == .flashcards, comparison.shown.count > PreviewRenderer.firstDrawVerses * 3 {
                let first = Task.detached(priority: .userInitiated) { PreviewRenderer.render(comparison, options, slot, store, cache, verseLimit: PreviewRenderer.firstDrawVerses) }
                let early = await withTaskCancellationHandler { await first.value } onCancel: { first.cancel() }
                guard !Task.isCancelled else { return }
                if case .success(let rendered) = early {
                    show(rendered, complete: false)
                    previewNote = slot.content == .flashcards
                        ? "Showing the first \(PreviewRenderer.firstDrawVerses) flash cards while the rest are prepared…"
                        : "Showing the first \(PreviewRenderer.firstDrawVerses) of \(comparison.shown.count) verses while the rest are prepared…"
                }
            }
            let work = Task.detached(priority: .userInitiated) { PreviewRenderer.render(comparison, options, slot, store, cache) }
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

    /// While a long preview is still rendering after its first draw, a note saying so (nil otherwise).
    var previewNote: String?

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
        guard autoCompare, input != comparedInput, !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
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
            savePreferences(options)
        }
    }
}
