import SwiftUI
import AppKit

/// The settings inspector on the right of the window, grouped by task. Each section only shows
/// options that apply to what's being exported, and remembers whether it's expanded.
struct SettingsInspector: View {
    @Bindable var model: AppModel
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
    var hiddenSections: [(name: String, appliesTo: String)] {
        var hidden = [(name: String, appliesTo: String)]()
        switch tab {
        case .output:
            if model.content != .flashcards { hidden.append(("Flash cards", "Choose Flash cards under Contents in the toolbar.")) }
            if model.format != .pdf { hidden.append(("Page design", "Background images and text shadow are for PDFs.")) }
        case .marking:
            if !verses {
                hidden.append(("Words that set each verse apart", "This marks the verses, so it applies to Verses and Flash cards."))
                hidden.append(("Advanced: Priorities", "Nothing overlaps in a word index, so there's nothing to rank."))
            }
        case .lists:
            if !verses { hidden.append(("Word lists", "These mark the verses, so they apply to Verses and Flash cards.")) }
        }
        return hidden
    }

    /// One line naming the sections left out here; hovering explains where each applies.
    var hiddenSectionsNote: some View {
        Label("Not shown for \(model.content.rawValue) as \(model.format.rawValue): \(hiddenSections.map(\.name).joined(separator: ", "))",
              systemImage: "info.circle")
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .help(hiddenSections.map { "\($0.name): \($0.appliesTo)" }.joined(separator: "\n"))
    }

    var body: some View {
        VStack(spacing: 0) {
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
                        switch tab {
                        case .output: outputTab
                        case .marking: markingTab
                        case .lists: listsTab
                        }
                        if !hiddenSections.isEmpty {
                            // The Lists tab has nothing else for a word index, so the note stands alone.
                            if tab != .lists || verses { Divider() }
                            hiddenSectionsNote
                        }
                    }
                    .padding(12)
                    .frame(width: geometry.size.width, alignment: .leading)
                }
            }
        }
        .font(.callout)
    }

    /// Custom word lists that are marked in the verses.
    @ViewBuilder var listsTab: some View {
        if verses {
            SettingsSection("Word lists", isExpanded: $wordListsOpen) { WordListsSection(model: model) }
        }
    }
}
