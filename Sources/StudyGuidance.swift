import SwiftUI

enum TourStep: Int, CaseIterable {
    case references, preview, key, settings, export

    var title: LocalizedStringResource {
        switch self {
        case .references: "Enter verses"
        case .preview: "Explore the preview"
        case .key: "Read the marking key"
        case .settings: "Customize your study"
        case .export: "Save or share"
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .references: "Enter one reference per line, such as John 3:16 or Psalm 23. You can also search the Bible."
        case .preview: "In the verse preview, click a word to see how often it appears and which verses share it."
        case .key: "The key shows how often words and phrases occur. Click a sample to change its marking. CSV has no markings."
        case .settings: "In Settings, Compare chooses what is marked, Style how it looks, and Output the layout and flash cards."
        case .export: "Save Study (⌘S) keeps your work editable. Choose a format and Export (⌘E) to share a copy."
        }
    }
}

extension View {
    func tourHighlight(_ active: Bool) -> some View {
        overlay {
            if active {
                RoundedRectangle(cornerRadius: 7).strokeBorder(Color.accentColor, lineWidth: 2)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

/// Compares a span of whole books, such as the whole Bible or a testament, replacing the verse list.
struct WholeTextMenu: View {
    let model: AppModel
    var body: some View {
        Menu("Compare Whole Books") {
            ForEach(AppModel.wholeTexts, id: \.title) { whole in
                Button(whole.title) {
                    model.useWholeText(whole.list)
                    model.showWelcome = false
                }
            }
        }
        .fixedSize()
        .disabled(model.busy || model.bibleFolder == nil)
        .help("Compare the whole Bible, a testament or a group of books. Edit → Undo restores your list.")
    }
}

struct ExampleMenu: View {
    let model: AppModel
    var body: some View {
        Menu("Try an Example") {
            ForEach(AppModel.examples, id: \.title) { example in
                Button(example.title) {
                    model.useExample(example.list)
                    model.showWelcome = false
                }
            }
        }
        .fixedSize()
        .disabled(model.busy || model.bibleFolder == nil)
        .help("Replace the verse list with an example. Edit → Undo restores your list.")
    }
}

struct StudyGuidance: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let step = model.tourStep {
                HStack {
                    Text(step.title).font(.headline)
                    Spacer()
                    Text("\(step.rawValue + 1) of \(TourStep.allCases.count)").foregroundStyle(.secondary)
                }
                Text(step.detail).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("End Tour") { model.tourStep = nil }
                    Spacer()
                    Button("Back") { model.tourStep = TourStep(rawValue: step.rawValue - 1) }
                        .disabled(step == .references)
                    Button(step == .export ? "Done" : "Next") {
                        model.tourStep = TourStep(rawValue: step.rawValue + 1)
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                Text("Welcome to Bible Verse Comparer").font(.headline)
                Text(model.autoCompare
                     ? "Edit the verse list to compare passages automatically. Click a word in the verse preview to see where it occurs."
                     : "Enter references and press ⌘↩ to compare. Click a word in the verse preview to see where it occurs.")
                    .fixedSize(horizontal: false, vertical: true)
                FlowLayout {
                    Button("Show Me How") { model.startTour() }
                    Button("Got It") { model.showWelcome = false }
                }
            }
        }
        .font(.callout)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.08))
    }
}

struct StartComparison: View {
    let model: AppModel
    @AppStorage(AppModel.Key.versesShown) private var versesShown = AppDefaults.versesShown

    var body: some View {
        ContentUnavailableView {
            Label("Start a comparison", systemImage: "book.pages")
        } description: {
            VStack(spacing: 12) {
                Text(model.autoCompare
                     ? "Enter one reference per line. The preview updates automatically."
                     : "Enter one reference per line, then press ⌘↩ to compare.")
                if model.input.isEmpty {
                    Text("Example comparison").font(.caption).foregroundStyle(.secondary)
                    MarkingExample(options: model.options)
                }
            }
        } actions: {
            VStack(spacing: 10) {
                Button("Enter Bible References") {
                    versesShown = true
                    model.editorRequest = .init()
                }
                .buttonStyle(.borderedProminent)
                if !versesShown && !model.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button("Compare Verses", action: model.compare).disabled(model.bibleFolder == nil)
                }
                Button("Search the Bible…") { model.showingBibleSearch = true }
                    .disabled(model.bibleFolder == nil)
                Button("Open Saved Study…", action: model.openList)
                ExampleMenu(model: model)
                WholeTextMenu(model: model)
            }
        }
    }
}

struct PhraseGuidance: View {
    let model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("No shared phrases found").font(.headline)
            Text("No repeated phrase meets the minimum of \(model.longestPhraseMinimum) words.")
            FlowLayout {
                if model.longestPhraseMinimum > ComparisonUnit.phraseLengths.lowerBound {
                    Button("Reduce Minimum") { model.longestPhraseMinimum -= 1 }
                }
                Button("Adjust Settings") { model.requestedSetting = .phrases }
                Button("Find Related Verses") { model.showingRelatedVerses = true }
            }
        }
        .font(.callout)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct EmptyCards: View {
    let model: AppModel
    var body: some View {
        ContentUnavailableView {
            Label("No flash cards generated", systemImage: "rectangle.stack")
        } description: {
            if model.options.cardFocus.showsListWords {
                Text(model.options.usedListIndices.isEmpty
                     ? "Switch on a word list on the Compare tab (Style Only lists are left out)."
                     : "None of the chosen word lists' words are in these verses. Choose another list or add more verses.")
            } else if model.options.cardFocus.showsPhrases {
                Text(model.options.cardPhraseCounts.isEmpty
                     ? "Select at least one phrase frequency in Flash cards."
                     : "No shared phrases match the selected frequencies. Try a different frequency or a shorter phrase.")
            } else {
                Text(model.options.cardWordCounts.isEmpty
                     ? "Select at least one word frequency in Flash cards."
                     : "No words match the selected frequencies. Try another frequency or add more verses.")
            }
        } actions: {
            Button("Adjust Flash Cards") { model.requestedSetting = .flashcards }
            if model.options.cardFocus.showsPhrases {
                Button("Phrase Settings") { model.requestedSetting = .phrases }
            }
            Button("Find Related Verses") { model.showingRelatedVerses = true }
        }
    }
}
