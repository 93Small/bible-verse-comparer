import Foundation

/// Launch and reset both start with these values. Only launch overlays saved preferences.
struct AppDefaults {
    static let defaultInput = "John 3:16–17\nRomans 5:8\n1 John 4:10"
    static let defaultFilename = "Compared KJV Verses"
    static let defaultVerseLimit = 10
    static let maximumVerseLimit = 31_102
    static let versesShown = true
    static let settingsShown = true
    static let previewZoom = 1.0
    static let showsAdvanced = false

    var content = ExportContent.verses
    var format = ExportContent.verses.formats[0]
    var filename = defaultFilename
    var limitVerses = false
    var verseLimit = defaultVerseLimit
    var limitComparesWholeList = false
    var autoCompare = true
    var markPhrases = false
    var longestPhraseMinimum = ComparisonUnit.phraseLengths.lowerBound
}

@MainActor final class PreferencesStore {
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
        static let welcomeSeen = "welcomeSeen"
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

    let defaults: UserDefaults
    private var savedWordLists: [WordList]?

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func reset() {
        for key in Key.resettable { defaults.removeObject(forKey: key) }
    }

    func loadSettings() -> AppDefaults {
        var settings = AppDefaults()
        if let raw = defaults.string(forKey: Key.content), let content = ExportContent(rawValue: raw) {
            settings.content = content
        }
        let formats = settings.content.formats
        settings.format = defaults.string(forKey: Key.format).flatMap(ExportKind.init(rawValue:))
            .flatMap { formats.contains($0) ? $0 : nil } ?? formats[0]
        settings.filename = defaults.string(forKey: Key.filename) ?? settings.filename
        let limit = defaults.integer(forKey: Key.verseLimit)
        if (1...AppDefaults.maximumVerseLimit).contains(limit) { settings.verseLimit = limit }
        let minimum = defaults.integer(forKey: Key.longestPhraseMinimum)
        if ComparisonUnit.phraseLengths.contains(minimum) { settings.longestPhraseMinimum = minimum }
        settings.limitVerses = defaults.object(forKey: Key.limitVerses) as? Bool ?? settings.limitVerses
        settings.limitComparesWholeList = defaults.object(forKey: Key.limitComparesWholeList) as? Bool ?? settings.limitComparesWholeList
        settings.autoCompare = defaults.object(forKey: Key.autoCompare) as? Bool ?? settings.autoCompare
        settings.markPhrases = defaults.object(forKey: Key.markPhrases) as? Bool ?? settings.markPhrases
        return settings
    }

    func loadOptions(for settings: AppDefaults) -> Options {
        var savedOptions = defaults.data(forKey: Key.options).flatMap(Options.decodingWithDefaults) ?? Options()
        if let lists = defaults.data(forKey: Key.wordLists).flatMap({ try? JSONDecoder().decode([WordList].self, from: $0) }) {
            savedOptions.wordLists = WordList.removingStrayEntries(lists)
        }
        savedOptions.adoptSavedListChoice()
        savedOptions.flashcards = settings.content == .flashcards
        savedOptions.markPhrases = settings.markPhrases
        return savedOptions
    }

    /// Writes the settings, and the word lists only if they changed since last saved.
    func save(_ options: Options) {
        var settings = options
        settings.wordLists = []
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Key.options) }
        guard savedWordLists != options.wordLists else { return }
        if let data = try? JSONEncoder().encode(options.wordLists) { defaults.set(data, forKey: Key.wordLists) }
        savedWordLists = options.wordLists
    }
}
