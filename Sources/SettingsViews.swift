import SwiftUI
import AppKit

struct SectionTitle: View {
    let title: String
    var expanded: Bool?
    /// A symbol before the title, the same one the idea has elsewhere in the app.
    var symbol: String? = nil

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
                .rotationEffect(.degrees(expanded == true ? 90 : 0))
                .frame(width: 18, height: 18)
                .opacity(expanded == nil ? 0 : 1)
            if let symbol {
                Image(systemName: symbol).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            Text(title).font(.body.weight(.semibold))
        }
        .padding(.vertical, 2)
    }
}

struct SettingsSection<Content: View>: View {
    let title: String
    let summary: String?
    var symbol: String?
    @Binding var isExpanded: Bool
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ title: String, summary: String? = nil, symbol: String? = nil, isExpanded: Binding<Bool>, @ViewBuilder content: () -> Content) {
        self.title = title
        self.summary = summary
        self.symbol = symbol
        _isExpanded = isExpanded
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { isExpanded.toggle() }
            } label: {
                SectionTitle(title: title, expanded: isExpanded, symbol: symbol)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityHint(isExpanded ? "Hides these settings" : "Shows these settings")
            if isExpanded {
                content.padding(.leading, 24).padding(.top, 4)
            } else if let summary {
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .padding(.leading, 24)
            }
        }
        .inspectorRow()
    }
}

/// Expanding details is independent of enabling the marking.
struct SwitchSection<Content: View>: View {
    let title: String
    @Binding var isOn: Bool
    @Binding var isExpanded: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let help: String
    var symbol: String?
    @ViewBuilder let content: Content

    init(_ title: String, symbol: String? = nil, isOn: Binding<Bool>, isExpanded: Binding<Bool>, help: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        _isOn = isOn
        _isExpanded = isExpanded
        self.help = help
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) { isExpanded.toggle() }
                } label: {
                    SectionTitle(title: title, expanded: isExpanded, symbol: symbol)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
                Toggle(title, isOn: $isOn)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .accessibilityLabel("Mark \(title.lowercased())")
                    .help(help)
            }
            if isExpanded { content.padding(.leading, 24).padding(.top, 2).disabled(!isOn) }
        }
        .inspectorRow()
    }
}

extension View {
    /// Keep disclosure rows aligned with the inspector's primary controls.
    func inspectorRow() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
    }
}

extension AppModel {
    /// A SwiftUI color binding to one of the NSColor options, for ColorPicker.
    func colorBinding(_ path: WritableKeyPath<Options, NSColor>) -> Binding<Color> {
        Binding(get: { Color(nsColor: self.options[keyPath: path]) }, set: { self.options[keyPath: path] = NSColor($0) })
    }
}

/// The settings inspector's tabs: how words are matched and what's marked, how it looks, and the output.
enum SettingsTab: String, CaseIterable, Identifiable {
    // The raw values are saved (the last tab shown): Style keeps the Marking tab's and Output the Export
    // tab's, so someone who was on one of those comes back to it.
    case compare = "Compare", style = "Marking", output = "Export"
    var id: Self { self }

    var displayName: LocalizedStringResource {
        switch self {
        case .compare: "Compare"
        case .style: "Style"
        case .output: "Output"
        }
    }

    var settingsMenuLabel: LocalizedStringResource {
        switch self {
        case .compare: "Compare Settings"
        case .style: "Style Settings"
        case .output: "Output Settings"
        }
    }

    /// What the tab holds, shown when the pointer rests on it.
    var summary: LocalizedStringResource {
        switch self {
        case .compare: "What's marked: Compare: (the same word), word frequency, shared phrases, unique verse sections, word lists and cross-references (⌘1)"
        case .style: "How it looks: presets, colors, bold, italics, underlines, markers and priority (⌘2)"
        case .output: "What's made: format, labels, flash cards, word index and page design (⌘3)"
        }
    }

    var systemImage: String {
        switch self {
        case .compare: "text.magnifyingglass"
        case .style: "paintbrush"
        case .output: "doc.text"
        }
    }
}

/// A style section can explain why its controls are unavailable without taking up space when folded.
struct LookSection<Content: View>: View {
    let title: String
    let symbol: String
    let isOn: Bool
    @Binding var isExpanded: Bool
    @ViewBuilder let content: Content

    init(_ title: String, symbol: String, isOn: Bool, isExpanded: Binding<Bool>, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.isOn = isOn
        _isExpanded = isExpanded
        self.content = content()
    }

    var body: some View {
        SettingsSection(title, summary: isOn ? nil : String(localized: "Off"), symbol: symbol, isExpanded: $isExpanded) {
            if isOn {
                content
            } else {
                Text("Turn this on in Compare to customize its style.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// An explicit tab control because macOS segmented pickers reduce option labels to text and discard
/// their SF Symbols. Drawing each image directly keeps the tabs visual and accessible on every supported OS.
struct SettingsTabPicker: View {
    @Binding var selection: SettingsTab
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SettingsTab.allCases) { tab in
                Button {
                    selection = tab
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.systemImage)
                        Text(tab.displayName)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(selection == tab ? Color.accentColor : Color.primary)
                .background(
                    selection == tab ? Color.accentColor.opacity(0.14) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 5)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(selection == tab ? Color.accentColor.opacity(0.28) : Color.clear, lineWidth: 1)
                }
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
                .help(Text(tab.summary))
                .accessibilityHint(Text(tab.summary))
            }
        }
        .padding(2)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Settings")
    }
}


/// Card-specific controls are isolated from the rest of the inspector so changing one side does not
/// rebuild every output, marking and reference control.
struct FlashcardSettingsView: View {
    @Bindable var model: AppModel
    let phrases: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            FlashcardSideSettings(
                title: "Front",
                systemImage: "rectangle.leadinghalf.inset.filled",
                content: $model.options.cardFrontContent,
                textSize: frontSize
            )
            FlashcardSideSettings(
                title: "Back",
                systemImage: "rectangle.trailinghalf.inset.filled",
                content: $model.options.cardBackContent,
                textSize: backSize
            )

            if model.options.cardFrontContent.showsWords || model.options.cardBackContent.showsWords {
                wordFrequencyControls
            }
            if model.options.cardFrontContent.showsPhrases || model.options.cardBackContent.showsPhrases {
                phraseFrequencyControls
            }
            if model.options.cardFrontContent.showsListWords || model.options.cardBackContent.showsListWords {
                wordListControls
            }

            if phrases && (model.options.cardFrontContent.showsVerse || model.options.cardBackContent.showsVerse) {
                Picker("Mark shared phrases on verse sides", selection: $model.options.flashcardVerseColoring) {
                    ForEach(FlashcardVerseColoring.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("Show: verses on the cards are marked as in the Verses output, shared phrases included. Hide: only the word marking, without the shared phrases.")
            }

            if model.format.isPaged {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Label("Card layout", systemImage: "doc.richtext")
                        .font(.subheadline.weight(.semibold))
                    Toggle("Center text on both sides", isOn: $model.options.centerFlashcards)
                    Picker("Scale text to fit card", selection: $model.options.flashcardScaling) {
                        ForEach(FlashcardScaling.allCases) { Text($0.rawValue).tag($0) }
                    }
                    if model.options.flashcardScaling != .off {
                        Toggle("Ignore chosen text sizes when scaling", isOn: $model.options.ignoreSizesWhenScaling)
                            .help("Grow or shrink the selected sides to fill the card, instead of only shrinking text that does not fit.")
                    }
                }
            }
        }
    }

    private var frontSize: Binding<Double> {
        model.format.isPaged ? $model.options.pdfFrontSize : $model.options.ankiFrontSize
    }

    private var backSize: Binding<Double> {
        model.format.isPaged ? $model.options.pdfBackSize : $model.options.ankiBackSize
    }

    private var phraseFrequencyControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Create cards for phrases appearing:")
            // Seven boxes don't fit the panel's width on one line, so they wrap.
            FlowLayout(horizontalSpacing: 8, verticalSpacing: 4) {
                ForEach(CardPhraseCounts.choices, id: \.count) { choice in
                    Toggle("\(choice.count)×", isOn: $model.options.cardPhraseCounts[dynamicMember: choice.path])
                        .fixedSize()
                        .accessibilityLabel("Phrases used \(choice.label)")
                }
            }
            .help("Choose any combination from twice through eight times.")
            if model.options.cardPhraseCounts.isEmpty {
                Label("Choose at least one frequency to create phrase cards.", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            // The same setting as Compare → Shared phrases, here so it can be set with phrase marking off.
            VStack(alignment: .leading, spacing: 2) {
                Text("Shortest phrase: \(model.longestPhraseMinimum) words").monospacedDigit()
                Slider(value: Binding(get: { Double(model.longestPhraseMinimum) }, set: { model.longestPhraseMinimum = Int($0.rounded()) }),
                       in: Double(ComparisonUnit.phraseLengths.lowerBound)...Double(ComparisonUnit.phraseLengths.upperBound))
                    .accessibilityLabel("Shortest phrase")
                    .accessibilityValue("\(model.longestPhraseMinimum) words")
            }
            .help("The shortest shared phrase that gets a card. Raise it for only longer passages the verses have in common. The same setting as Compare → Shared phrases.")
        }
    }

    /// Which word lists a Word lists side makes cards for, chosen on the Compare tab.
    private var wordListControls: some View {
        let names = model.options.usedListIndices.map { model.options.wordLists[$0].name }
        return ListUseSummary(label: "Cards from", names: names, empty: "no lists chosen") {
            model.requestedSetting = .wordLists
        }
    }

    private var wordFrequencyControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Create cards for words appearing:")
            HStack(spacing: 8) {
                ForEach(CardWordCounts.choices, id: \.count) { choice in
                    Toggle("\(choice.count)×", isOn: $model.options.cardWordCounts[dynamicMember: choice.path])
                        .fixedSize()
                        .accessibilityLabel("Words used \(choice.label)")
                }
            }
            .help("Choose any combination: words used once (unique to one verse), twice, or three times.")
            if model.options.cardWordCounts.isEmpty {
                Label("Choose at least one frequency to create word cards.", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }
}

struct FlashcardSideSettings: View {
    let title: String
    let systemImage: String
    @Binding var content: CardContent
    @Binding var textSize: Double

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Side content", selection: $content) {
                    ForEach(CardContent.allCases) { Text($0.rawValue).tag($0) }
                }
                FontSizeControl(title: "Text size", value: $textSize)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
        }
    }
}

struct FontSizeControl: View {
    let title: String
    @Binding var value: Double

    var body: some View {
        Stepper(value: $value, in: 6...576, step: 1) {
            LabeledContent(title) {
                HStack(spacing: 4) {
                    TextField("Points", value: $value, format: .number)
                        .frame(width: 52)
                    Text("pt").foregroundStyle(.secondary)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Word lists highlighted in the verses, each in its own color. Lists load from text files or are typed in.
/// The word lists on the Compare tab: which lists mark the verses (a switch each), whether each also
/// lists its words' other verses, and managing the lists. How each list looks is on the Style tab.
struct WordListsSection: View {
    @Bindable var model: AppModel
    @State private var editing: WordList.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if model.options.wordLists.isEmpty {
                Text("Mark your own words and phrases, each list in its own color.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .help("Import text files with one word or phrase per line, or start a new list and type it in.")
            }
            ForEach($model.options.wordLists) { $list in
                // The name gets the room; the count sits under it, and the rest is in the ⋯ menu.
                HStack(spacing: 8) {
                    // A switch reads as on or off at a glance, and stays bright while the rest of an off list dims.
                    Toggle("Use \(list.name)", isOn: $list.enabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .help(list.enabled ? "Marking the words in “\(list.name)” — click to turn the list off" : "“\(list.name)” is off — click to mark its words")
                    VStack(alignment: .leading, spacing: 1) {
                        TextField("Name", text: $list.name)
                            .textFieldStyle(.plain)
                            .accessibilityLabel("List name")
                        Text((list.entries.count == 1 ? "1 word or phrase" : "\(list.entries.count.formatted()) words and phrases") + (list.matchesForms ? " · word forms" : "") + (list.styleOnly ? " · style only" : ""))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(list.enabled ? 1 : 0.6)
                    // Like a count's "Show cross-references": what's added to the verses, so it's here.
                    Toggle(isOn: $list.style.references) { Text("[ref]").font(.caption.monospaced()) }
                        .toggleStyle(.button)
                        .controlSize(.small)
                        .disabled(!list.enabled)
                        .help("After each word or phrase from “\(list.name)”, the other verses it's in, placed like the counts' cross-references")
                        .accessibilityLabel("Cross-references for \(list.name)")
                    listMenu(for: list)
                }
                .popover(isPresented: Binding(get: { editing == list.id }, set: { if !$0 { editing = nil } }), arrowEdge: .leading) {
                    WordListEditor(list: $list)
                }
            }
            HStack {
                Button("Import Lists…", action: model.chooseWordLists)
                    .help("Choose one or more text files; each becomes a list. Tick “one color” in the dialog to give them all the same color.")
                Button("New List") {
                    model.addWordList(named: "List \(model.options.wordLists.count + 1)")
                    editing = model.options.wordLists.last?.id
                }
            }
            if model.missingBuiltInWordLists {
                Button("Restore Built-in Lists") { model.addBuiltInWordLists() }
                    .help("Place Names, Nouns, Proper Nouns, Verbs, Names of People, Names of Things, Body Parts and Animals, made from the KJV. They start switched off.")
            }
            if model.options.wordLists.contains(where: { $0.builtIn != nil }) {
                Label(WordList.builtInNote, systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.options.wordLists.contains(where: \.enabled) {
                Text("Lists that are on are also in the word index and Word lists flash cards, unless set to Style Only in their ⋯ menu. Colors, B I U and numbers for each list are on the Style tab.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Where the context changes what a word means, click it in the preview to unmark it in that verse, or to mark it as a list’s word there only.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let byHand = model.listMarksByHand
            if !byHand.isEmpty {
                HStack(alignment: .firstTextBaseline) {
                    Text("Marked by hand: \(byHand.joined(separator: "; "))")
                        .font(.caption)
                        .lineLimit(3)
                        .help(byHand.joined(separator: "\n"))
                    Spacer(minLength: 4)
                    Button("Clear") { model.clearListMarksByHand() }
                        .controlSize(.small)
                        .help("Drop every word marked or unmarked by hand, verse by verse, so the lists mark just their own words")
                }
            }
        }
    }

    /// A list's actions: edit its words, match word forms, style only (left out of the word index and
    /// flash cards), share another list's color (or go back to its own), remove it.
    private func listMenu(for list: WordList) -> some View {
        let others = model.options.wordLists.filter { $0.id != list.id && $0.sharesColorWith == nil }
        return Menu {
            Button("Edit Words & Phrases…") { editing = list.id }
            Toggle("Match Word Forms", isOn: Binding(get: { list.matchesForms }, set: { on in
                if let index = model.options.wordLists.firstIndex(where: { $0.id == list.id }) { model.options.wordLists[index].matchesForms = on }
            }))
            .help("Also mark other forms of the list's words: “love” marks loved, loveth and loving too")
            Toggle("Style Only", isOn: Binding(get: { list.styleOnly }, set: { on in
                if let index = model.options.wordLists.firstIndex(where: { $0.id == list.id }) { model.options.wordLists[index].styleOnly = on }
            }))
            .help("Mark the list's words in the verses but leave them out of the word index and Word lists flash cards")
            Menu("Color") {
                if list.sharesColorWith != nil {
                    Button("Use Its Own Color") { model.useOwnColor(list.id) }
                    Divider()
                }
                ForEach(others) { other in
                    Button("Same Color as “\(other.name)”") { model.shareColor(of: list.id, with: other.id) }
                        .disabled(other.id == list.sharesColorWith)
                }
            }
            .disabled(others.isEmpty && list.sharesColorWith == nil)
            Divider()
            Button("Remove List", role: .destructive) { model.removeWordList(list.id) }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Edit, match word forms, style only (not in the word index or flash cards), share a color with another list, or remove")
        .accessibilityLabel("Actions for \(list.name)")
    }
}

/// How each word list that's on looks, on the Style tab, laid out like a count's row: its color checkbox
/// and color, B I U, markers and occurrence numbers, then whether its color is the text or a highlight.
struct WordListStylesSection: View {
    @Bindable var model: AppModel
    /// Whether the master Colors switch is on; off, the color controls are hidden (the choices are kept).
    var colorsOn: Bool { model.options.useColors }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !model.options.wordLists.contains(where: \.enabled) {
                Text(model.options.wordLists.isEmpty ? "No word lists yet. Add one on the Compare tab." : "No word list is on. Turn lists on on the Compare tab.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach($model.options.wordLists) { $list in
                if list.enabled {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(list.name).lineLimit(1)
                        HStack(spacing: 6) {
                            if colorsOn { colorControls(for: $list) }
                            ListMarkingButtons(list: $list, markerStyle: model.options.markerStyle)
                        }
                        if colorsOn { colorStylePicker(for: $list) }
                    }
                }
            }
            if model.options.wordLists.filter(\.enabled).count > 1 {
                Text("A word in several lists takes the highest list's color.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The color checkbox and color (or the shared color, for a list sharing another's).
    @ViewBuilder private func colorControls(for list: Binding<WordList>) -> some View {
        let name = list.wrappedValue.name
        // Like a count's color checkbox: unchecked, the list still marks its words with the buttons beside it.
        Toggle("Color \(name)", isOn: list.colored)
            .labelsHidden()
            .help(list.wrappedValue.colored ? "Uncheck to leave the words in “\(name)” uncolored, marked only by the buttons beside it" : "Check to color the words in “\(name)”")
        if let index = model.options.wordLists.firstIndex(where: { $0.id == list.wrappedValue.id }), list.wrappedValue.sharesColorWith != nil {
            let shared = model.options.highlightColor(ofList: index)
            RoundedRectangle(cornerRadius: 4)
                .fill(Color(nsColor: shared.color.withAlphaComponent(shared.opacity)))
                .frame(width: 30, height: 16)
                .overlay { Image(systemName: "link").font(.caption).foregroundStyle(.black.opacity(0.6)) }
                .help("Shares the color of “\(leaderName(of: list.wrappedValue))” (change it in the list's ⋯ menu on the Compare tab)")
        } else {
            ColorPicker("Color for \(name)", selection: color(of: list), supportsOpacity: true)
                .labelsHidden()
                .controlSize(.small)
                .help("The list's color; the color window's opacity slider makes a highlight lighter.")
                .disabled(!list.wrappedValue.colored)
        }
    }

    /// Whether a list colors its words' text or highlights them, labeled as for the counts. A list
    /// sharing another's color follows that list, so it shows the choice without changing it.
    private func colorStylePicker(for list: Binding<WordList>) -> some View {
        let shared = list.wrappedValue.sharesColorWith != nil
        let index = model.options.wordLists.firstIndex { $0.id == list.wrappedValue.id }
        let style = Binding<ColorStyle>(
            get: { index.map { model.options.colorsText(ofList: $0) ? .text : .highlight } ?? .highlight },
            set: { list.wrappedValue.colorStyle = $0 })
        return HStack(spacing: 6) {
            Text("Color").foregroundStyle(.secondary)
            Picker("Color style for \(list.wrappedValue.name)", selection: style) {
                ForEach(ColorStyle.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .controlSize(.small)
        }
        .font(.caption)
        .disabled(!list.wrappedValue.colored || shared)
        .help(shared ? "Follows “\(leaderName(of: list.wrappedValue))”, whose color this list shares"
                     : "Text colors the words themselves (a pale color is darkened to read on white). Background keeps them black on a highlighter color.")
    }

    private func leaderName(of list: WordList) -> String {
        model.options.wordLists.first { $0.id == list.sharesColorWith }?.name ?? ""
    }

    /// The list's color with its opacity as the alpha, so the color window's opacity slider sets it.
    private func color(of list: Binding<WordList>) -> Binding<Color> {
        Binding(get: { Color(nsColor: list.wrappedValue.color.withAlphaComponent(list.wrappedValue.opacity)) },
                set: { newValue in
                    let color = NSColor(newValue).usingColorSpace(.sRGB) ?? .yellow
                    list.wrappedValue.color = NSColor(srgbRed: color.redComponent, green: color.greenComponent, blue: color.blueComponent, alpha: 1)
                    list.wrappedValue.opacity = max(Double(color.alphaComponent), Options.highlightOpacityRange.lowerBound)
                })
    }
}

/// A word list's marking besides its color, laid out like a count's row: bold, italic and underline, its
/// markers, and an occurrence number.
struct ListMarkingButtons: View {
    @Binding var list: WordList
    /// The words' occurrence marker style, which the list's numbers follow (¹ ² ³ or A B C).
    let markerStyle: OccurrenceMarker

    var body: some View {
        HStack(spacing: 4) {
            HStack(spacing: 2) {
                Toggle(isOn: $list.style.bold) { Image(systemName: "bold") }
                    .help("Bold the words in “\(list.name)”")
                    .accessibilityLabel("Bold \(list.name)")
                Toggle(isOn: $list.style.italic) { Image(systemName: "italic") }
                    .help("Italicize the words in “\(list.name)”")
                    .accessibilityLabel("Italic \(list.name)")
                Toggle(isOn: $list.style.underline) { Image(systemName: "underline") }
                    .help("Underline the words in “\(list.name)” (dotted, told apart from the counts' underlines)")
                    .accessibilityLabel("Underline \(list.name)")
            }
            CountMarkersButton(described: "words in “\(list.name)”", style: markers)
            Toggle(isOn: $list.style.occurrences) {
                Text(markerStyle == .letters ? "ᴬᴮᶜ" : "¹²³")
            }
            .help("After each word or phrase from “\(list.name)”, how many times it occurs in the verses, in the occurrence markers' style")
            .accessibilityLabel("Occurrence numbers for \(list.name)")
        }
        .toggleStyle(.button)
        .controlSize(.small)
    }

    /// The list's bookends, superscript and subscript as a count's style, for the count rows' markers button.
    private var markers: Binding<CountStyle> {
        Binding(get: {
            var style = CountStyle()
            style.bookends = list.bookends
            style.markers.superscriptText = list.superscriptText
            style.markers.subscriptText = list.subscriptText
            return style
        }, set: { style in
            list.bookends = style.bookends
            list.superscriptText = style.markers.superscriptText
            list.subscriptText = style.markers.subscriptText
        })
    }
}

/// Edits a list's words, one per line. Changes apply when the editor closes, so typing isn't interrupted.
struct WordListEditor: View {
    @Binding var list: WordList
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Name", text: $list.name).font(.headline)
            Toggle("Match word forms", isOn: $list.matchesForms)
                .help("Also mark other forms of the list's words: “love” marks loved, loveth and loving too")
            Text(list.matchesForms ? "“love” also marks loved, loveth and loving." : "Only the spellings listed are marked.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Style only (not in the word index or flash cards)", isOn: $list.styleOnly)
                .help("Mark the list's words in the verses but leave them out of the word index and Word lists flash cards")
            Text("One word or phrase per line. Case and punctuation don't matter.").font(.caption).foregroundStyle(.secondary)
            if list.builtIn != nil {
                Text(WordList.builtInNote).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 280, alignment: .leading)
            }
            TextEditor(text: $text)
                .font(.system(.body, design: .monospaced))
                .frame(width: 280, height: 220)
            Text("\(WordList.entries(from: text).count) words and phrases").font(.caption).foregroundStyle(.secondary)
        }
        .padding()
        .onAppear { text = list.entries.joined(separator: "\n") }
        .onDisappear { list.entries = WordList.entries(from: text) }
    }
}

/// The marking of unique beginnings (or endings): on/off, its styles and color, its marker, and for words
/// that are also counted, whether each style follows this marking or the count's.
struct UniqueMarkingControls: View {
    /// "beginnings" or "endings", for help and VoiceOver; `name` is the visible label ("Opening words").
    let title: String
    let name: String
    @Binding var marking: UniqueMarking
    /// "after" for beginnings, "before" for endings: where the marker goes.
    let markerPlacement: String
    /// For endings: whether they take the beginnings' style, which hides their own style controls.
    var matchesBeginnings: Binding<Bool>? = nil
    /// The master Colors switch: off, the color controls are hidden (the color choice is kept).
    var colorsOn = true
    /// Only the look (the Style tab): the on/off switch is on the Compare tab, and nothing shows while off.
    var styleOnly = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if styleOnly {
                if marking.enabled { Text(name) }
            } else {
                Toggle(name, isOn: $marking.enabled)
                    .help("The \(title == "beginnings" ? "opening" : "closing") words that set each verse apart from the others. Always worked out word by word.")
            }
            if styleOnly, marking.enabled, let matchesBeginnings {
                Toggle("Same style as opening words", isOn: matchesBeginnings)
                    .padding(.leading, 20)
                    .help("Use the opening words' styles, color, divider and choices (the divider goes before the closing words). Turn off to style closing words separately.")
            }
            if styleOnly && marking.enabled && matchesBeginnings?.wrappedValue != true {
                VStack(alignment: .leading, spacing: 6) {
                    // Laid out like a count's row: color box and well (with colors on), then B I U.
                    HStack(spacing: 8) {
                        if colorsOn {
                            HStack(spacing: 4) {
                                Toggle("Color", isOn: $marking.colored).labelsHidden()
                                    .accessibilityLabel("Color \(name.lowercased())")
                                ColorPicker("Color", selection: colorBinding, supportsOpacity: false).labelsHidden()
                                    .disabled(!marking.colored)
                                    .accessibilityLabel("Color for \(name.lowercased())")
                            }
                            .help("Check to color the \(name.lowercased()).")
                        }
                        HStack(spacing: 2) {
                            Toggle(isOn: $marking.bold) { Image(systemName: "bold") }
                                .help("Bold the \(name.lowercased())").accessibilityLabel("Bold \(name.lowercased())")
                            Toggle(isOn: $marking.italic) { Image(systemName: "italic") }
                                .help("Italicize the \(name.lowercased())").accessibilityLabel("Italic \(name.lowercased())")
                            Toggle(isOn: $marking.underline) { Image(systemName: "underline") }
                                .help("Underline the \(name.lowercased())").accessibilityLabel("Underline \(name.lowercased())")
                        }
                        .toggleStyle(.button)
                        .controlSize(.small)
                    }
                    if colorsOn && marking.colored {
                        HStack {
                            Text("Color")
                            Picker("Color the", selection: $marking.colorStyle) {
                                ForEach(ColorStyle.allCases) { Text($0.rawValue).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .fixedSize()
                        }
                        .help("Text colors the \(name.lowercased()) themselves. Background keeps them black on a highlighter color.")
                    }
                    HStack {
                        Toggle("Divider \(markerPlacement) them", isOn: $marking.showMarker)
                        TextField("Marker", text: $marking.marker)
                            .frame(width: 54)
                            .disabled(!marking.showMarker)
                            .accessibilityLabel("Divider \(markerPlacement) \(name.lowercased())")
                    }
                    .help("A divider \(markerPlacement) the \(name.lowercased()), such as / or | (up to \(UniqueMarking.maximumMarkerLength) characters).")
                }
                .padding(.leading, 20)
            }
        }
    }

    private var colorBinding: Binding<Color> {
        Binding(get: { Color(nsColor: marking.color) },
                set: { marking.color = NSColor($0).usingColorSpace(.sRGB) ?? marking.color })
    }
}

/// The one ranking of every kind of marking, reordered with the arrow buttons: where two clash, the
/// higher one's text color, underline, or count number and other verses shows, and backgrounds blend
/// with the higher one on top. Bold and italics always combine. With "Rank each count separately",
/// repeated words and shared phrases are split into a row per count.
struct PriorityOrderEditor: View {
    @Binding var options: Options

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Where two markings meet, the higher one wins.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .help("When two markings land on the same word, the higher one's text color, underline, count number and other verses show. Backgrounds blend, with the higher one on top. Bold and italics always combine.")
            Toggle("Rank each count separately", isOn: $options.splitCountPriorities.animation(.easeInOut(duration: 0.15)))
                .help("Split Word frequency (once, twice, 3 times) and Shared phrases (twice, 3 times, 4 times) into a row each, so, for example, phrases used twice can rank above words used once but below words used 3 times.")
            if options.splitCountPriorities {
                rows(options.detailedPriority, title: \.title) { options.detailedPriorityOrder = $0 }
                Button("Restore Default Order") { options.detailedPriorityOrder = MarkingSource.defaultOrder.flatMap(\.items) }
                    .disabled(options.detailedPriority == MarkingSource.defaultOrder.flatMap(\.items))
                    .controlSize(.small)
            } else {
                rows(options.priority, title: \.title) { options.priorityOrder = $0 }
                Button("Restore Default Order") { options.priorityOrder = MarkingSource.defaultOrder }
                    .disabled(options.priority == MarkingSource.defaultOrder)
                    .controlSize(.small)
            }
        }
    }

    /// The ranked rows, each with up and down buttons; `save` stores a new order.
    private func rows<Item: Hashable>(_ ranked: [Item], title: KeyPath<Item, String>, save: @escaping ([Item]) -> Void) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(ranked.enumerated()), id: \.element) { index, item in
                HStack(spacing: 8) {
                    Text("\(index + 1).").monospacedDigit().foregroundStyle(.secondary).frame(width: 18, alignment: .trailing)
                    Text(item[keyPath: title]).lineLimit(1).minimumScaleFactor(0.85)
                    Spacer()
                    Button { move(ranked, from: index, by: -1, save: save) } label: { Image(systemName: "chevron.up") }
                        .disabled(index == 0)
                        .accessibilityLabel("Move \(item[keyPath: title]) up")
                    Button { move(ranked, from: index, by: 1, save: save) } label: { Image(systemName: "chevron.down") }
                        .disabled(index == ranked.count - 1)
                        .accessibilityLabel("Move \(item[keyPath: title]) down")
                }
                .buttonStyle(.borderless)
                .padding(.vertical, 4)
                .padding(.horizontal, 6)
                if index < ranked.count - 1 { Divider() }
            }
        }
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Marking priority, highest first")
    }

    private func move<Item>(_ ranked: [Item], from index: Int, by offset: Int, save: ([Item]) -> Void) {
        var new = ranked
        new.swapAt(index, index + offset)
        withAnimation(.easeInOut(duration: 0.15)) { save(new) }
    }
}

/// The ⋯ button after a group's "Other verses": whether only colored counts list them, and the choices
/// shared by words and phrases (earlier/later marks, links).
struct ReferenceOptionsButton: View {
    @Bindable var model: AppModel
    let counted: String
    @Binding var onlyColored: Bool
    @State private var showing = false

    var body: some View {
        Button { showing.toggle() } label: { Image(systemName: "ellipsis.circle") }
            .buttonStyle(.borderless)
            .help("Choices for the other verses listed after \(counted)")
            .accessibilityLabel("Other verses options for \(counted)")
            .popover(isPresented: $showing, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Only show for colored \(counted)", isOn: $onlyColored)
                        .help("When a count's color box is unchecked, those \(counted) don't list other verses either.")
                    Divider()
                    Text("Shared cross-reference settings").font(.caption).foregroundStyle(.secondary)
                    Picker("Cross-reference placement", selection: $model.options.referencePlacement) {
                        ForEach(ReferencePlacement.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .fixedSize()
                    .help("After each word keeps the other verses next to what they share. At the end of the verse gathers them after the verse, each after its word or phrase, so the verse reads without interruption.")
                    Toggle("Show earlier (<) or later (>) direction", isOn: $model.options.directions)
                    switch model.format {
                    case .html: Toggle("Make cross-references clickable", isOn: $model.options.htmlLinks)
                    case .pdf: Toggle("Make cross-references clickable", isOn: $model.options.pdfLinks)
                    case .rtf: Toggle("Make cross-references clickable", isOn: $model.options.rtfLinks)
                    case .anki, .csv, .png, .svg: EmptyView()
                    }
                }
                .padding()
            }
    }
}

/// The font of PDF exports: fonts the user loaded, suggested book fonts, then every font family on this
/// Mac. Each name is shown in its own font, so the choice can be seen before it's made.
struct PDFFontPicker: View {
    @Binding var font: String
    /// The families of the loaded font files (Load Font…).
    var loaded: [String] = []
    private var installed: [String] { InstalledFontCatalog.families }
    private var suggested: [String] { Options.suggestedPDFFonts.filter(installed.contains) }

    var body: some View {
        let installed = installed
        Picker("Font", selection: $font) {
            if !loaded.isEmpty {
                Section("Loaded fonts") {
                    ForEach(loaded, id: \.self) { name in Text(name).font(.custom(name, size: 13)).tag(name) }
                }
            }
            Section("Suggested") {
                ForEach(suggested, id: \.self) { name in Text(name).font(.custom(name, size: 13)).tag(name) }
            }
            Section("All fonts") {
                ForEach(installed.filter { !loaded.contains($0) }, id: \.self) { name in Text(name).tag(name) }
            }
            // A saved font that's since been removed stays selectable, so the menu still shows it.
            if !installed.contains(font) {
                Text("\(font) (not installed: Times New Roman is used)").tag(font)
            }
        }
        .fixedSize()
        .help("The typeface of the PDF: verses, flash cards and word indexes. Bold and italics use the same family.")
    }
}

/// A count's own markers, as one small button showing them (highlighted while any is on): bookends
/// around each word or phrase, and a superscript and subscript after it. Clicking opens their editor.
struct CountMarkersButton: View {
    /// For help and VoiceOver, such as "words used twice".
    let described: String
    @Binding var style: CountStyle
    @State private var editing = false

    var body: some View {
        Toggle(isOn: Binding(get: { style.hasMarkers }, set: { _ in editing = true })) { label }
            .toggleStyle(.button)
            .controlSize(.small)
            .fixedSize()
            .help("Bookends, a superscript or a subscript for the \(described)")
            .accessibilityLabel("Markers for the \(described)")
            .accessibilityValue(style.hasMarkers ? "On" : "Off")
            .popover(isPresented: $editing) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Markers for the \(described)").font(.headline)
                    Toggle("Bookends", isOn: $style.bookends.enabled)
                    HStack {
                        TextField("Opening", text: $style.bookends.opening)
                            .accessibilityLabel("Opening bookend")
                        Text("match")
                        TextField("Closing", text: $style.bookends.closing)
                            .accessibilityLabel("Closing bookend")
                    }
                    .disabled(!style.bookends.enabled)
                    Grid(alignment: .leading) {
                        GridRow {
                            Text("Superscript")
                            TextField("e.g. A", text: text(\.superscriptText)).accessibilityLabel("Superscript")
                        }
                        GridRow {
                            Text("Subscript")
                            TextField("e.g. 1", text: text(\.subscriptText)).accessibilityLabel("Subscript")
                        }
                    }
                    Text("Shown with or without colors and occurrence markers.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Clear") {
                            style.bookends.enabled = false
                            style.markers.superscriptText = nil
                            style.markers.subscriptText = nil
                        }
                        Spacer()
                        Button("Done") { editing = false }.keyboardShortcut(.defaultAction)
                    }
                }
                .frame(width: 260)
                .padding()
            }
    }

    private func text(_ key: WritableKeyPath<CustomMarkers, String?>) -> Binding<String> {
        Binding(get: { style.markers[keyPath: key] ?? "" }, set: { style.markers[keyPath: key] = $0.isEmpty ? nil : $0 })
    }

    /// The markers as they'll look ("[]ᴬ"), shortened so the row stays narrow; a plain "[]" when none.
    private var label: Text {
        guard style.hasMarkers else { return Text("[]").monospaced() }
        let ends = style.bookends.enabled ? (String(style.bookends.opening.prefix(2)), String(style.bookends.closing.prefix(2))) : ("", "")
        var result = Text(ends.0 + ends.1).monospaced()
        if let upper = style.markers.superscriptText { result = result + Text(String(upper.prefix(2))).font(.caption2).baselineOffset(4) }
        if let lower = style.markers.subscriptText { result = result + Text(String(lower.prefix(2))).font(.caption2).baselineOffset(-2) }
        return result
    }
}

/// A one-line summary of word lists chosen on the Compare tab, with a button that goes there.
struct ListUseSummary: View {
    let label: String
    let names: [String]
    let empty: String
    let change: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(label): ") + Text(names.isEmpty ? empty : names.formatted(.list(type: .and))).foregroundStyle(names.isEmpty ? .orange : .secondary)
                Spacer(minLength: 4)
                Button("Change…", action: change)
                    .controlSize(.small)
                    .help("Choose the lists on the Compare tab")
            }
            Text("Word lists are chosen on the Compare tab.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
