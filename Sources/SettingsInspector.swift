import SwiftUI
import AppKit

/// The settings inspector on the right of the window, grouped by task. Each section only shows
/// options that apply to what's being exported, and remembers whether it's expanded.
struct SettingsInspector: View {
    @Bindable var model: AppModel
    @State private var searchText = ""
    /// The section a search result or "Show" just led to, outlined for a moment so it's easy to spot.
    @State var highlighted: SettingsDestination?
    /// Where to scroll once the chosen section is on screen.
    @State private var scrollTarget: SettingsDestination?
    @AppStorage(AppModel.Key.section("tab")) var tab = SettingsTab.output
    @AppStorage(AppModel.Key.section("format")) var formatOpen = true
    @AppStorage(AppModel.Key.section("flashcards")) var flashcardsOpen = true
    @AppStorage(AppModel.Key.section("pageDesign")) var pageDesignOpen = true
    @AppStorage(AppModel.Key.section("verseLabels")) var verseLabelsOpen = true
    @AppStorage(AppModel.Key.section("wordLists")) var wordListsOpen = true
    @AppStorage(AppModel.Key.section("priorities")) var prioritiesOpen = false
    /// Shows the fine controls (SettingsIndex.advanced). Off, the tabs keep to what most people need.
    @AppStorage(AppModel.Key.section("advanced")) var showsAdvanced = AppDefaults.showsAdvanced

    /// Whether the content is built from the verses (verses or flash cards) rather than a concordance.
    var verses: Bool { model.content.showsVerses }
    /// Whether the comparison finds shared phrases (so they can be marked, carded and listed).
    var phrases: Bool { model.markPhrases }
    var makingCards: Bool { model.content == .flashcards }

    /// Settings sections of the shown tab left out for the current contents and format, with where they
    /// apply, so an option that seems to have vanished can be found again.
    var hiddenSections: [HiddenSetting] {
        var hidden = [HiddenSetting]()
        switch tab {
        case .output:
            if model.content != .flashcards { hidden.append(.init(name: "Flash cards", detail: "Available when Contents is Flash cards.", destination: .flashcards)) }
            if !model.format.isPaged { hidden.append(.init(name: "Page design", detail: "Available for PDF, PNG and SVG output.", destination: .pageDesign)) }
        case .compare:
            if !verses {
                hidden.append(.init(name: "Unique verse sections", detail: "Available for Verses and Flash cards.", destination: .uniqueWords))
            }
        case .style:
            if !verses {
                hidden.append(.init(name: "Marking priority", detail: "Available for Verses and Flash cards.", destination: .priorities))
            } else if !showsAdvanced {
                hidden.append(.init(name: "Marking priority", detail: "An advanced setting.", destination: .priorities))
            }
        }
        return hidden
    }

    var body: some View {
        VStack(spacing: 0) {
            SettingsSearchField(text: $searchText) {
                if let first = SettingsIndex.search(searchText).first { reveal(first) }
            }
                .padding(.horizontal, 12)
                .padding(.top, 10)
            // The settings are split by task, so each tab is short enough to take in at a glance.
            SettingsTabPicker(selection: $tab)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider()
            // The settings take the panel's width rather than asking for their own: otherwise the panel
            // widened toward the settings' unwrapped width each time a change redrew them.
            GeometryReader { geometry in
              ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            switch tab {
                            case .compare: compareTab
                            case .style: styleTab
                            case .output: outputTab
                            }
                            Divider()
                            advancedToggle
                            if !hiddenSections.isEmpty {
                                Divider()
                                HiddenSettingsView(settings: hiddenSections, reveal: reveal)
                            }
                        } else {
                            SettingsSearchResults(query: searchText, resolve: resolved, select: { reveal($0) })
                        }
                    }
                    .padding(12)
                    .frame(width: geometry.size.width, alignment: .leading)
                }
                .onChange(of: scrollTarget) { _, target in
                    guard let target else { return }
                    scrollTarget = nil
                    // After the tab and section have been laid out.
                    Task { @MainActor in
                        withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(target, anchor: .top) }
                    }
                }
              }
            }
        }
        .font(.callout)
        .onChange(of: model.requestedSetting, initial: true) { _, destination in
            guard let destination else { return }
            model.requestedSetting = nil
            reveal(destination)
        }
    }

    /// Where a setting shows for the current contents: Compare: sits by Index entries for a word index.
    func resolved(_ destination: SettingsDestination) -> SettingsDestination {
        destination == .sameWord && !verses ? .format : destination
    }

    /// The switch for the fine controls, at the end of each tab.
    var advancedToggle: some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle("Show advanced settings", isOn: $showsAdvanced.animation(.easeInOut(duration: 0.15)))
                .toggleStyle(.switch)
                .controlSize(.small)
            Text(advancedSummary)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// What Show advanced settings adds on the current tab.
    private var advancedSummary: String {
        switch tab {
        case .compare: "Cross-reference options."
        case .style: "B I U per count, opacities, priority."
        case .output: "Bold numbers, book name styles, page breaks, text outline."
        }
    }

    /// Opens a search result, showing the advanced settings first if it's one of them.
    private func reveal(_ entry: SettingsIndex.Entry) {
        if SettingsIndex.advanced.contains(entry.title) { showsAdvanced = true }
        reveal(entry.destination)
    }

    private func reveal(_ destination: SettingsDestination) {
        let destination = resolved(destination)
        if destination == .priorities { showsAdvanced = true }
        searchText = ""
        switch destination {
        case .format: tab = .output; formatOpen = true
        case .verseLabels: tab = .output; verseLabelsOpen = true
        case .flashcards: model.content = .flashcards; tab = .output; flashcardsOpen = true
        case .pageDesign: model.format = .pdf; tab = .output; pageDesignOpen = true
        case .markingStyles, .useColors, .wordLook, .phraseLook, .listLook: tab = .style
        case .uniqueLook: if !verses { model.content = .verses }; tab = .style
        case .sameWord, .rareWords, .phrases: tab = .compare
        case .uniqueWords: if !verses { model.content = .verses }; tab = .compare
        case .priorities: model.content = .verses; tab = .style; prioritiesOpen = true
        case .wordLists: tab = .compare; wordListsOpen = true
        }
        scrollTarget = destination
        highlighted = destination
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.6))
            if highlighted == destination { withAnimation(.easeOut(duration: 0.4)) { highlighted = nil } }
        }
    }
}

/// A place in the settings that search results and "hidden settings" lead to.
enum SettingsDestination: Hashable {
    case format, verseLabels, flashcards, pageDesign, markingStyles, useColors, sameWord, rareWords, phrases,
         uniqueWords, priorities, wordLists, wordLook, phraseLook, uniqueLook, listLook

    /// The section's name, as its title reads.
    var section: String {
        switch self {
        case .format: "Format"
        case .verseLabels: "References & Numbering"
        case .flashcards: "Flash cards"
        case .pageDesign: "Page design"
        case .markingStyles: "Presets"
        case .useColors: "Use colors"
        case .sameWord: "Compare:"
        case .rareWords: "Word frequency"
        case .phrases: "Shared phrases"
        case .uniqueWords: "Unique verse sections"
        case .priorities: "Marking priority"
        case .wordLists: "Word lists"
        case .wordLook: "Word frequency"
        case .phraseLook: "Shared phrases"
        case .uniqueLook: "Unique verse sections"
        case .listLook: "Word lists"
        }
    }

    var tab: SettingsTab {
        switch self {
        case .format, .verseLabels, .flashcards, .pageDesign: .output
        case .markingStyles, .useColors, .priorities, .wordLook, .phraseLook, .uniqueLook, .listLook: .style
        case .sameWord, .rareWords, .phrases, .uniqueWords, .wordLists: .compare
        }
    }
}

struct HiddenSetting: Identifiable {
    let name: String
    let detail: String
    let destination: SettingsDestination
    var id: SettingsDestination { destination }
}

extension View {
    /// Marks a settings section as a place search can scroll to, outlined while it's the one just found.
    func settingsAnchor(_ destination: SettingsDestination, highlighted: SettingsDestination?) -> some View {
        id(destination)
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .stroke(Color.accentColor, lineWidth: 2)
                    .padding(-4)
                    .opacity(highlighted == destination ? 1 : 0)
                    .allowsHitTesting(false)
            }
    }
}

struct SettingsSearchField: View {
    @Binding var text: String
    /// Return: open the first result.
    var submit: () -> Void = {}

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Find a setting", text: $text).textFieldStyle(.plain)
                .onSubmit(submit)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Clear settings search")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
    }
}

/// Every setting by the words it's labeled with and the words someone might look for it by, so typing
/// "underline" or "opacity" in the settings search finds the controls themselves, not just their section.
enum SettingsIndex {
    struct Entry: Identifiable, Hashable {
        let title: String
        let keywords: String
        let destination: SettingsDestination
        var id: String { "\(destination.section)/\(title)" }
    }

    /// The settings shown only with Show advanced settings on (by title); Marking priority is all advanced.
    static let advanced: Set<String> = [
        "Bold numbers", "Use singular “Psalm” in references", "Book name style", "Maximum letters per book name",
        "Let long verses continue onto the next page",
        "Text outline", "Outline color", "Outline transparency", "Outline thickness", "Outline softness", "Softness resolution", "Same outline on both sides",
        "Bold, italic and underline", "Phrase bold, italic and underline", "Set each highlight's opacity separately",
        "Cross-reference placement", "Show earlier (<) or later (>) direction", "Make cross-references clickable",
        "Marking priority", "Rank each count separately", "Restore Default Order",
    ]

    private static func entries(_ destination: SettingsDestination, _ settings: [(String, String)]) -> [Entry] {
        settings.map { Entry(title: $0.0, keywords: $0.1, destination: destination) }
    }

    static let entries: [Entry] =
        entries(.format, [
            ("Format", "file type output export pdf html rtf csv anki png svg spreadsheet image vector"),
            ("Text size", "font size points pt larger smaller"),
            ("Font", "typeface family serif pdf"),
            ("Load a font file", "custom font load add import ttf otf ttc typeface file"),
            ("Page size", "letter custom width height paper inches pdf png svg"),
            ("PNG images (transparent background)", "png image transparent transparency gimp photoshop canva picture export"),
            ("PNG and SVG background image", "png svg background image picture photo transparent page design"),
            ("SVG drawings (transparent background)", "svg vector drawing image transparent transparency gimp photoshop canva illustrator scalable export"),
            ("Let long verses continue onto the next page", "page break split pdf"),
            ("Title page with a key", "title card cover legend key"),
            ("Title", "heading name title page"),
            ("Deck name", "anki deck filename"),
            ("Index entries", "word index concordance words phrases word lists"),
        ])
        + entries(.verseLabels, [
            ("Number verses and cards (1. 2. 3.)", "numbering numbers order"),
            ("Bold numbers", "numbering bold"),
            ("Show verse notes", "notes comments annotations remarks"),
            ("Use singular “Psalm” in references", "psalm psalms singular references"),
            ("Book name style", "book names abbreviations abbreviate full short references"),
            ("Maximum letters per book name", "book names abbreviation length letters"),
        ])
        + entries(.flashcards, [
            ("Front and back", "card side content front back verse reference anki"),
            ("Mark shared phrases on verse sides", "card phrases marking"),
            ("Center text on both sides", "card center align"),
            ("Scale text to fit card", "card fit scaling shrink grow size"),
            ("Ignore chosen text sizes when scaling", "card fit scaling size"),
            ("Create cards for phrases appearing", "card phrases twice times"),
            ("Create cards for words appearing", "card words once twice times"),
            ("Shortest phrase", "card phrase length minimum words"),
        ])
        + entries(.pageDesign, [
            ("Background image", "image picture photo background pdf vector svg"),
            ("Same background image on both sides", "background card back"),
            ("Background image sizing", "background fit fill scale actual size width height"),
            ("Text outline", "outline halo shadow glow stroke border letters readability"),
            ("Outline color", "outline color contrast black white"),
            ("Outline transparency", "outline opacity transparency fainter"),
            ("Outline thickness", "outline width thickness"),
            ("Outline softness", "outline blur soft feather"),
            ("Softness resolution", "outline blur quality rings smooth"),
            ("Same outline on both sides", "outline card back"),
        ])
        + entries(.markingStyles, [
            ("Preset", "preset presets styles marking style save saved"),
            ("Save Current Marking as a Preset", "preset save style"),
        ])
        + entries(.useColors, [
            ("Use colors", "black and white grayscale print colour colors off"),
        ])
        + entries(.sameWord, [
            ("Compare:", "same word exact spelling word forms stemming love loved loveth strong's strongs hebrew greek original language matching"),
        ])
        + entries(.rareWords, [
            ("Word frequency", "rare words once twice three times count mark"),
            ("Mark words used once, twice, 3 times", "which counts once twice three times mark unmarked plain"),
            ("Show cross-references", "cross references other verses links brackets"),
            ("Cross-reference placement", "cross references end of verse after each word placement"),
            ("Show earlier (<) or later (>) direction", "cross references direction arrows"),
            ("Make cross-references clickable", "cross references links clickable"),
        ])
        + entries(.phrases, [
            ("Shared phrases", "phrases repeated longest runs highlight mark"),
            ("Mark phrases used twice, 3 times, 4 times", "which counts twice three four times mark unmarked plain"),
            ("Phrase cross-references", "cross references other verses"),
        ])
        + entries(.phrases, [
            ("Shortest shared phrase", "phrase length minimum words"),
        ])
        + entries(.wordLook, [
            ("Word colors", "color colour text background highlight once twice three"),
            ("Bold, italic and underline", "bold italic underline double style"),
            ("Highlight opacity", "opacity transparency highlight strength background"),
            ("Set each highlight's opacity separately", "opacity highlight separate"),
            ("Word markers []", "bookends parentheses brackets around surround superscript subscript custom markers"),
            ("Occurrence markers", "count numbers letters superscript subscript position color-blind colour blind black and white key"),
        ])
        + entries(.phraseLook, [
            ("Phrase colors", "color colour highlight background twice three four times"),
            ("Phrase bold, italic and underline", "bold italic underline thick style"),
            ("Phrase highlight opacity", "opacity transparency highlight"),
            ("Phrase markers []", "bookends parentheses brackets around surround superscript subscript custom markers"),
            ("Phrase occurrence markers", "count numbers letters superscript subscript position"),
            ("Number both ends of each phrase", "occurrence markers numbers start opening both ends bookends overlapping match"),
        ])
        + entries(.phrases, [
            ("Show overlapping phrases", "overlap overlapping nested inside longer phrases every bookends numbers"),
        ])
        + entries(.uniqueWords, [
            ("Opening words", "unique beginnings start"),
            ("Closing words", "unique endings end"),
        ])
        + entries(.uniqueLook, [
            ("Opening and closing words' look", "unique beginnings endings color underline bold italic style"),
            ("Same style as opening words", "unique endings match beginnings"),
            ("Divider", "marker slash bar separator / |"),
        ])
        + entries(.priorities, [
            ("Marking priority", "order overlap overlapping advanced precedence rank"),
            ("Rank each count separately", "priority order split counts"),
            ("Restore Default Order", "priority reset order"),
        ])
        + entries(.wordLists, [
            ("Word lists", "custom lists names nouns verbs places people things highlight markers superscript subscript bookends parentheses brackets"),
            ("Import Lists", "import text file list"),
            ("New List", "create add list"),
            ("Restore Built-in Lists", "built in place names nouns proper verbs people things"),
            ("Share a list's color", "color colour share same color"),
            ("Word list cross-references", "word lists references other verses [ref]"),
            ("Match word forms", "word lists stems forms love loved"),
            ("Edit Words and Phrases", "edit list words phrases"),
        ])
        + entries(.listLook, [
            ("List color", "word lists color colour highlight checkbox off"),
            ("Word list: highlight or color the text", "color colour text background highlight word lists style"),
            ("Word list bold, italic and underline", "word lists bold italic underline dotted style"),
            ("Word list markers and occurrence numbers", "word lists bookends superscript subscript numbers ¹²³ counts"),
        ])
        + entries(.wordLists, [
            ("Style Only (leave a list out of the word index and flash cards)", "style only word index concordance flash cards cards lists used in exclude leave out combine several multiple"),
            ("Marked by hand (word lists, verse by verse)", "unmark mark this verse here context meaning exclude include manual by hand list word clear"),
        ])

    /// The settings matching every word typed, in any order, those whose name matches first. Words typed
    /// together that are in a setting's keywords also rank it high, for a former name ("same word" finds
    /// Compare:).
    static func search(_ query: String) -> [Entry] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        func has(_ text: String, _ word: String) -> Bool {
            text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        let found = entries.filter { entry in
            let text = "\(entry.title) \(entry.destination.section) \(entry.keywords)"
            return words.allSatisfy { has(text, $0) }
        }
        // Ranked: the name has the words as typed; the keywords do (several words, so a one-word search
        // still puts names first); the name has every word; the rest.
        let phrase = words.joined(separator: " ")
        func rank(_ entry: Entry) -> Int {
            if has(entry.title, phrase) { return 0 }
            if words.count > 1, has(entry.keywords, phrase) { return 1 }
            if words.allSatisfy({ has(entry.title, $0) }) { return 2 }
            return 3
        }
        // Sorting by rank alone keeps the index order within a rank.
        return found.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
}

struct SettingsSearchResults: View {
    let query: String
    /// Where each setting shows for the current contents.
    var resolve: (SettingsDestination) -> SettingsDestination = { $0 }
    let select: (SettingsIndex.Entry) -> Void

    private var matches: [SettingsIndex.Entry] { SettingsIndex.search(query) }

    var body: some View {
        if matches.isEmpty {
            ContentUnavailableView("No Settings Found", systemImage: "magnifyingglass", description: Text("Try a word such as font, underline, opacity, outline or PDF."))
                .frame(maxWidth: .infinity)
                .padding(.top, 24)
        } else {
            ForEach(matches) { entry in
                Button { select(entry) } label: {
                    HStack(spacing: 10) {
                        let place = resolve(entry.destination)
                        Image(systemName: place.tab.systemImage).frame(width: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.title).foregroundStyle(.primary)
                            Text(entry.title == place.section ? place.tab.rawValue : "\(place.tab.rawValue) › \(place.section)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider()
            }
        }
    }
}

struct HiddenSettingsView: View {
    let settings: [HiddenSetting]
    let reveal: (SettingsDestination) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Settings hidden by current output", systemImage: "info.circle")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(settings) { setting in
                Button { reveal(setting.destination) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(setting.name)
                            Text(setting.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("Show").font(.caption)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
