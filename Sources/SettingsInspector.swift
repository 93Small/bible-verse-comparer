import SwiftUI
import AppKit

/// The settings inspector on the right of the window, grouped by task. Each section only shows
/// options that apply to what's being exported, and remembers whether it's expanded.
struct SettingsInspector: View {
    @Bindable var model: AppModel
    @State private var searchText = ""
    @AppStorage(AppModel.Key.htmlPreviewMode) var htmlPreviewMode = HTMLPreviewMode.webPage
    @AppStorage(AppModel.Key.section("tab")) var tab = SettingsTab.output
    @AppStorage(AppModel.Key.section("format")) var formatOpen = true
    @AppStorage(AppModel.Key.section("flashcards")) var flashcardsOpen = true
    @AppStorage(AppModel.Key.section("pageDesign")) var pageDesignOpen = true
    @AppStorage(AppModel.Key.section("verseLabels")) var verseLabelsOpen = true
    @AppStorage(AppModel.Key.section("wordLists")) var wordListsOpen = true
    @AppStorage(AppModel.Key.section("unique")) var uniqueOpen = true
    @AppStorage(AppModel.Key.section("priorities")) var prioritiesOpen = false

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
            if model.format != .pdf { hidden.append(.init(name: "Page design", detail: "Available for PDF output.", destination: .pageDesign)) }
        case .marking:
            if !verses {
                hidden.append(.init(name: "Unique verse sections", detail: "Available for Verses and Flash cards.", destination: .uniqueWords))
                hidden.append(.init(name: "Marking priority", detail: "Available for Verses and Flash cards.", destination: .priorities))
            }
        case .lists:
            if !verses { hidden.append(.init(name: "Word lists", detail: "Available for Verses and Flash cards.", destination: .wordLists)) }
        }
        return hidden
    }

    var body: some View {
        VStack(spacing: 0) {
            SettingsSearchField(text: $searchText)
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
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            switch tab {
                            case .output: outputTab
                            case .marking: markingTab
                            case .lists: listsTab
                            }
                            if !hiddenSections.isEmpty {
                                if tab != .lists || verses { Divider() }
                                HiddenSettingsView(settings: hiddenSections, reveal: reveal)
                            }
                        } else {
                            SettingsSearchResults(query: searchText, select: reveal)
                        }
                    }
                    .padding(12)
                    .frame(width: geometry.size.width, alignment: .leading)
                }
            }
        }
        .font(.callout)
    }

    private func reveal(_ destination: SettingsDestination) {
        searchText = ""
        switch destination {
        case .format: tab = .output; formatOpen = true
        case .verseLabels: tab = .output; verseLabelsOpen = true
        case .flashcards: model.content = .flashcards; tab = .output; flashcardsOpen = true
        case .pageDesign: model.format = .pdf; tab = .output; pageDesignOpen = true
        case .rareWords, .phrases: tab = .marking
        case .uniqueWords: model.content = .verses; tab = .marking; uniqueOpen = true
        case .priorities: model.content = .verses; tab = .marking; prioritiesOpen = true
        case .wordLists: model.content = .verses; tab = .lists; wordListsOpen = true
        }
    }

    /// Custom word lists that are marked in the verses.
    @ViewBuilder var listsTab: some View {
        if verses {
            SettingsSection("Word lists", isExpanded: $wordListsOpen) { WordListsSection(model: model) }
        }
    }
}

enum SettingsDestination: Hashable {
    case format, verseLabels, flashcards, pageDesign, rareWords, phrases, uniqueWords, priorities, wordLists
}

struct HiddenSetting: Identifiable {
    let name: String
    let detail: String
    let destination: SettingsDestination
    var id: SettingsDestination { destination }
}

struct SettingsSearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Find a setting", text: $text).textFieldStyle(.plain)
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

struct SettingsSearchResults: View {
    let query: String
    let select: (SettingsDestination) -> Void

    private struct Entry: Identifiable {
        let title: String, detail: String, keywords: String
        let tab: SettingsTab
        let destination: SettingsDestination
        var id: SettingsDestination { destination }
    }

    private static let entries = [
        Entry(title: "Output format", detail: "File type, page, font and title", keywords: "pdf html rtf csv anki size deck", tab: .output, destination: .format),
        Entry(title: "References & Numbering", detail: "Numbering, book names and reference wording", keywords: "number singular psalms abbreviation reference", tab: .output, destination: .verseLabels),
        Entry(title: "Flash cards", detail: "Front, back, text size and scaling", keywords: "anki card side font fit center", tab: .output, destination: .flashcards),
        Entry(title: "Page design", detail: "PDF backgrounds and text outline", keywords: "image background outline shadow halo border pdf", tab: .output, destination: .pageDesign),
        Entry(title: "Word frequency", detail: "Mark words by how often they occur", keywords: "rare once twice three color style", tab: .marking, destination: .rareWords),
        Entry(title: "Shared phrases", detail: "Find and mark repeated phrases", keywords: "phrase repeated longest", tab: .marking, destination: .phrases),
        Entry(title: "Unique verse sections", detail: "Unique words, beginnings and endings", keywords: "unique beginning ending", tab: .marking, destination: .uniqueWords),
        Entry(title: "Marking priority", detail: "Resolve overlapping markings", keywords: "advanced order overlap priority", tab: .marking, destination: .priorities),
        Entry(title: "Word lists", detail: "Custom lists and highlight colors", keywords: "names nouns verbs custom", tab: .lists, destination: .wordLists)
    ]

    private var matches: [Entry] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return Self.entries.filter { "\($0.title) \($0.detail) \($0.keywords)".localizedCaseInsensitiveContains(needle) }
    }

    var body: some View {
        if matches.isEmpty {
            ContentUnavailableView("No Settings Found", systemImage: "magnifyingglass", description: Text("Try a word such as font, phrase, color or PDF."))
                .frame(maxWidth: .infinity)
                .padding(.top, 24)
        } else {
            ForEach(matches) { entry in
                Button { select(entry.destination) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: entry.tab.systemImage).frame(width: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.title).foregroundStyle(.primary)
                            Text(entry.detail).font(.caption).foregroundStyle(.secondary)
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
