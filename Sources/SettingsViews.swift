import SwiftUI
import AppKit

struct SectionTitle: View {
    let title: String
    var expanded: Bool?

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .bold))
                .rotationEffect(.degrees(expanded == true ? 90 : 0))
                .frame(width: 18, height: 18)
                .opacity(expanded == nil ? 0 : 1)
            Text(title).font(.system(size: 13, weight: .semibold))
        }
        .padding(.vertical, 2)
    }
}

struct SettingsSection<Content: View>: View {
    let title: String
    let summary: String?
    @Binding var isExpanded: Bool
    @ViewBuilder let content: Content

    init(_ title: String, summary: String? = nil, isExpanded: Binding<Bool>, @ViewBuilder content: () -> Content) {
        self.title = title
        self.summary = summary
        _isExpanded = isExpanded
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { isExpanded.toggle() }
            } label: {
                SectionTitle(title: title, expanded: isExpanded).contentShape(Rectangle())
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
    }
}

/// A settings section that's switched on and off rather than folded: its title, with a switch on the
/// right; the settings show only while it's on.
struct SwitchSection<Content: View>: View {
    let title: String
    @Binding var isOn: Bool
    let help: String
    @ViewBuilder let content: Content

    init(_ title: String, isOn: Binding<Bool>, help: String, @ViewBuilder content: () -> Content) {
        self.title = title
        _isOn = isOn
        self.help = help
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                // The chevron's space is kept, so the title lines up with the folding sections.
                SectionTitle(title: title)
                Spacer()
                Toggle(title, isOn: $isOn.animation(.easeInOut(duration: 0.15)))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .accessibilityLabel("Mark \(title.lowercased())")
                    .help(help)
            }
            if isOn { content.padding(.leading, 24).padding(.top, 2) }
        }
    }
}

private extension AppModel {
    /// A SwiftUI color binding to one of the NSColor options, for ColorPicker.
    func colorBinding(_ path: WritableKeyPath<Options, NSColor>) -> Binding<Color> {
        Binding(get: { Color(nsColor: self.options[keyPath: path]) }, set: { self.options[keyPath: path] = NSColor($0) })
    }
}

/// The settings inspector's tabs.
enum SettingsTab: String, CaseIterable, Identifiable {
    case output = "Output", marking = "Marking", lists = "Lists"
    var id: Self { self }

    var systemImage: String {
        switch self {
        case .output: "arrow.up.doc"
        case .marking: "highlighter"
        case .lists: "list.bullet.rectangle"
        }
    }
}

/// An explicit tab control because macOS segmented pickers reduce option labels to text and discard
/// their SF Symbols. Drawing each image directly keeps the tabs visual and accessible on every supported OS.
struct SettingsTabPicker: View {
    @Binding var selection: SettingsTab

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SettingsTab.allCases) { tab in
                Button {
                    selection = tab
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.systemImage)
                        Text(tab.rawValue)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(selection == tab ? Color.white : Color.primary)
                .background(
                    selection == tab ? Color.accentColor : Color.clear,
                    in: RoundedRectangle(cornerRadius: 5)
                )
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
                .help(tab.rawValue)
            }
        }
        .padding(2)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Settings")
    }
}

/// The settings inspector on the right of the window, grouped by task. Each section only shows
/// options that apply to what's being exported, and remembers whether it's expanded.
struct SettingsInspector: View {
    @Bindable var model: AppModel
    @AppStorage(AppModel.Key.htmlPreviewMode) private var htmlPreviewMode = HTMLPreviewMode.webPage
    @AppStorage(AppModel.Key.section("tab")) private var tab = SettingsTab.output
    @AppStorage(AppModel.Key.section("format")) private var formatOpen = true
    @AppStorage(AppModel.Key.section("flashcards")) private var flashcardsOpen = true
    @AppStorage(AppModel.Key.section("pageDesign")) private var pageDesignOpen = true
    @AppStorage(AppModel.Key.section("verseLabels")) private var verseLabelsOpen = true
    @AppStorage(AppModel.Key.section("wordLists")) private var wordListsOpen = true
    @AppStorage(AppModel.Key.section("unique")) private var uniqueOpen = true
    @AppStorage(AppModel.Key.section("priorities")) private var prioritiesOpen = false

    /// Whether the content is built from the verses (verses or flash cards) rather than a concordance.
    private var verses: Bool { model.content.showsVerses }
    /// Whether the comparison finds shared phrases (so they can be marked, carded and listed).
    private var phrases: Bool { model.markPhrases }
    private var makingCards: Bool { model.content == .flashcards }
    /// Settings sections of the shown tab left out for the current contents and format, with where they
    /// apply, so an option that seems to have vanished can be found again.
    private var hiddenSections: [(name: String, appliesTo: String)] {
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
    private var hiddenSectionsNote: some View {
        Label("Not shown for \(model.content.rawValue) as \(model.format.rawValue): \(hiddenSections.map(\.name).joined(separator: ", "))",
              systemImage: "info.circle")
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .help(hiddenSections.map { "\($0.name): \($0.appliesTo)" }.joined(separator: "\n"))
    }

    /// "PDF format", "PDF flash card format", "HTML concordance format"…
    private var formatTitle: String {
        switch model.content {
        case .verses: "\(model.format.rawValue) format"
        case .flashcards: "\(model.format.rawValue) flash card format"
        case .concordance: "\(model.format.rawValue) word index format"
        }
    }

    private var formatSummary: String {
        var parts = model.format == .anki ? [model.filename, model.format.rawValue] : [model.format.rawValue]
        if model.format == .pdf { parts.append(model.options.customPage ? "Custom page" : "Letter") }
        return parts.joined(separator: " · ")
    }

    /// The ranking in use, highest first, for the folded Priorities section.
    private var prioritySummary: String {
        model.options.splitCountPriorities
            ? model.options.detailedPriority.map(\.title).joined(separator: " › ")
            : model.options.priority.map(\.title).joined(separator: " › ")
    }

    private var flashcardSummary: String {
        "Front: \(model.options.cardFrontContent.rawValue) · Back: \(model.options.cardBackContent.rawValue)"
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

    /// The file: its format, page and font, and the flash cards' sides.
    @ViewBuilder private var outputTab: some View {
        SettingsSection(formatTitle, summary: formatSummary, isExpanded: $formatOpen) { formatSection }
        Divider()
        SettingsSection("Verse numbers & Psalm", isExpanded: $verseLabelsOpen) { verseLabelsSection }
        if makingCards {
            Divider()
            SettingsSection("Flash cards", summary: flashcardSummary, isExpanded: $flashcardsOpen) {
                FlashcardSettingsView(model: model, phrases: phrases)
            }
        }
        if model.format == .pdf {
            Divider()
            SettingsSection("Page design", isExpanded: $pageDesignOpen) {
                VStack(alignment: .leading, spacing: 7) {
                    backgroundControls
                    textShadowControls
                }
            }
        }
    }

    /// What's marked in the verses and how.
    @ViewBuilder private var markingTab: some View {
        if !verses {
            Label("For a word index, this tab only sets how the listed words and phrases look. What the index lists is chosen on the Output tab.",
                  systemImage: "info.circle")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
        }
        // The master color switch: off gives black-and-white output with every style kept.
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                SectionTitle(title: "Use colors")
                Spacer()
                Toggle("Use colors", isOn: $model.options.useColors.animation(.easeInOut(duration: 0.15)))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .help("Turn every color off at once (word and phrase counts, opening and closing words, word lists) for black-and-white output. Bold, italics and underlines stay, and the colors below are kept for when it's back on.")
            }
            if !model.options.useColors {
                Text("All colors are off. Bold, italics, underlines and count numbers still show; the color settings below come back when this is on.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 24)
            }
        }
        Divider()
        SwitchSection("Rare Word Count", isOn: $model.options.markWords,
                      help: "Color and style each word by how many times it occurs in the list.") { wordsSection }
        Divider()
        SwitchSection("Shared phrases", isOn: $model.markPhrases,
                      help: "Find the longest runs of words each verse shares with others, and mark them (highlighted by default), alongside or instead of words.") { phrasesSection }
        if verses {
            Divider()
            SettingsSection("Words that set each verse apart", isExpanded: $uniqueOpen) {
                VStack(alignment: .leading, spacing: 10) {
                    UniqueMarkingControls(title: "beginnings", name: "Opening words", marking: $model.options.uniqueBeginning, markerPlacement: "after",
                                          colorsOn: model.options.useColors)
                    UniqueMarkingControls(title: "endings", name: "Closing words", marking: $model.options.uniqueEnding, markerPlacement: "before",
                                          matchesBeginnings: $model.options.uniqueEndingMatchesBeginning, colorsOn: model.options.useColors)
                }
            }
        }
        if verses {
            Divider()
            SettingsSection("Advanced: Priorities", summary: prioritySummary, isExpanded: $prioritiesOpen) {
                PriorityOrderEditor(options: $model.options)
            }
        }
    }

    /// Custom word lists that are marked in the verses.
    @ViewBuilder private var listsTab: some View {
        if verses {
            SettingsSection("Word lists", isExpanded: $wordListsOpen) { WordListsSection(model: model) }
        }
    }

    @ViewBuilder private var formatSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            switch model.format {
            case .html: sizeControl("Text size", value: $model.options.htmlSize)
            case .csv: Text(model.options.concordanceOfPhrases ? "A spreadsheet of the phrases, their counts and their verses, for Excel or Numbers." : "A spreadsheet of every word, its count and its verses, for Excel or Numbers.")
                .font(.caption).foregroundStyle(.secondary)
            case .pdf:
                if !makingCards {
                    sizeControl("Text size", value: $model.options.pdfSize)
                }
            case .rtf: sizeControl("Text size", value: $model.options.rtfSize)
            case .anki:
                LabeledContent("Deck name") {
                    TextField("Deck name", text: $model.filename).labelsHidden()
                }
                .help("The deck's name in Anki. Exports suggest the name you last saved under.")
            }
            if !verses {
                // What the index lists. Choosing phrases finds them for the index even when the Marking tab
                // doesn't mark them, as flash-card phrase sides do.
                Picker("Index of", selection: $model.options.concordanceOfPhrases) {
                    Text("Words").tag(false)
                    Text("Shared phrases").tag(true)
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .help("Words: every word with its count and verses. Shared phrases: each verse's longest shared runs, with their counts and verses.")
                if model.options.concordanceOfPhrases {
                    // The same setting as Marking → Shared phrases.
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Shortest phrase: \(model.longestPhraseMinimum) words").monospacedDigit()
                        Slider(value: Binding(get: { Double(model.longestPhraseMinimum) }, set: { model.longestPhraseMinimum = Int($0.rounded()) }),
                               in: Double(ComparisonUnit.phraseLengths.lowerBound)...Double(ComparisonUnit.phraseLengths.upperBound))
                            .accessibilityLabel("Shortest phrase")
                            .accessibilityValue("\(model.longestPhraseMinimum) words")
                    }
                    .help("The shortest shared phrase the index lists. The same setting as Marking → Shared phrases.")
                }
            }
            if model.format == .html { htmlPreviewControl }
            if model.format == .pdf {
                PDFFontPicker(font: $model.options.pdfFont)
                Picker("Page size", selection: $model.options.customPage) {
                    Text("Letter").tag(false)
                    Text("Custom").tag(true)
                }
                .fixedSize()
                if model.options.customPage {
                    HStack {
                        TextField("Width", value: $model.options.width, format: .number).frame(width: 55)
                        Text("×")
                        TextField("Height", value: $model.options.height, format: .number).frame(width: 55)
                        Text("inches")
                    }
                }
                // A concordance is always one running list; flash cards are always one card per page.
                if model.content == .verses {
                    Toggle("Let long verses continue onto the next page", isOn: $model.options.allowBreaks)
                }
            }
        }
    }

    /// Marking each word by how many times it's used in the list.
    @ViewBuilder private var wordsSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            countMarkingGroup(
                counted: "words",
                colorStyle: $model.options.colorStyle, opacity: $model.options.highlightOpacity, separate: $model.options.separateHighlightOpacities,
                rows: [
                    CountRow(title: "Used once", isOn: $model.options.colorOnce, text: \.blue, highlight: \.highlightOnce, style: $model.options.styleOnce, opacity: $model.options.highlightOnceOpacity),
                    CountRow(title: "Used twice", isOn: $model.options.colorTwice, text: \.green, highlight: \.highlightTwice, style: $model.options.styleTwice, opacity: $model.options.highlightTwiceOpacity),
                    CountRow(title: "Used 3 times", isOn: $model.options.colorThreeTimes, text: \.red, highlight: \.highlightThreeTimes, style: $model.options.styleThreeTimes, opacity: $model.options.highlightThreeTimesOpacity),
                ],
                note: "Words used four or more times are left unmarked. Their underline is double.",
                markers: $model.options.countMarkers, references: $model.options.showWordReferences,
                onlyColored: $model.options.referencesOnlyForColoredWords)
        }
    }

    /// Finding the longest runs of words the verses share, and marking them by how often they're shared.
    @ViewBuilder private var phrasesSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            // The label and value sit above the slider, so the narrow panel never cuts them off.
            VStack(alignment: .leading, spacing: 2) {
                Text("Shortest phrase: \(model.longestPhraseMinimum) words").monospacedDigit()
                Slider(value: Binding(get: { Double(model.longestPhraseMinimum) }, set: { model.longestPhraseMinimum = Int($0.rounded()) }),
                       in: Double(ComparisonUnit.phraseLengths.lowerBound)...Double(ComparisonUnit.phraseLengths.upperBound))
                    .accessibilityLabel("Shortest phrase")
                    .accessibilityValue("\(model.longestPhraseMinimum) words")
            }
            .help("The shortest shared phrase that counts. Raise it to see only longer passages the verses have in common.")
            countMarkingGroup(
                counted: "phrases",
                colorStyle: $model.options.phraseMarking.colorStyle, opacity: $model.options.phraseMarking.opacity, separate: $model.options.phraseMarking.separateOpacities,
                rows: [
                    CountRow(title: "Used twice", isOn: $model.options.phraseMarking.colorTwice, text: \.phraseMarking.twice, highlight: \.phraseMarking.highlightTwice, style: $model.options.phraseMarking.styleTwice, opacity: $model.options.phraseMarking.twiceOpacity),
                    CountRow(title: "Used 3 times", isOn: $model.options.phraseMarking.colorThreeTimes, text: \.phraseMarking.threeTimes, highlight: \.phraseMarking.highlightThreeTimes, style: $model.options.phraseMarking.styleThreeTimes, opacity: $model.options.phraseMarking.threeTimesOpacity),
                    CountRow(title: "Used 4 times", isOn: $model.options.phraseMarking.colorFourTimes, text: \.phraseMarking.fourTimes, highlight: \.phraseMarking.highlightFourTimes, style: $model.options.phraseMarking.styleFourTimes, opacity: $model.options.phraseMarking.fourTimesOpacity),
                ],
                note: "Phrases used only once, or five or more times, are left unmarked. Their underline is thick.",
                markers: $model.options.phraseMarking.countMarkers, references: $model.options.phraseMarking.showReferences,
                onlyColored: $model.options.phraseMarking.referencesOnlyForColored)
        }
    }

    /// Verse numbering and how Psalms are named.
    @ViewBuilder private var verseLabelsSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            if verses {
                Toggle("Number verses and flash cards (1. 2. 3.)", isOn: $model.options.numberVerses)
                    .help("Puts 1., 2., 3. before each verse in the order of your list, and before each flash card's front.")
                if model.options.numberVerses {
                    Toggle("Bold numbers", isOn: $model.options.boldNumbers).padding(.leading, 20)
                }
            }
            Toggle("Write “Psalm 23:1”, not “Psalms 23:1”", isOn: $model.options.singularPsalm)
                .help("Uses the singular “Psalm” in verse references and cross-references.")
        }
    }

    /// One count's settings: its color switch, text and highlight colors, style and highlight opacity.
    struct CountRow {
        let title: String
        let isOn: Binding<Bool>
        let text: WritableKeyPath<Options, NSColor>, highlight: WritableKeyPath<Options, NSColor>
        let style: Binding<CountStyle>
        let opacity: Binding<Double>
    }

    /// The marking of words or of shared phrases: whether counts color the text or its background, a
    /// row per count (color, style buttons, opacity), the opacity controls, and one line of options
    /// (count numbers, other verses). Colors follow the master Colors switch and each row's checkbox.
    @ViewBuilder private func countMarkingGroup(counted: String, colorStyle: Binding<ColorStyle>, opacity: Binding<Double>,
                                                separate: Binding<Bool>, rows: [CountRow], note: String, markers: Binding<Bool>,
                                                references: Binding<Bool>, onlyColored: Binding<Bool>) -> some View {
        let colorsOn = model.options.useColors
        let highlight = colorStyle.wrappedValue == .highlight
        VStack(alignment: .leading, spacing: 6) {
            if colorsOn {
                HStack {
                    Text("Color")
                    Picker("Color the", selection: colorStyle) {
                        ForEach(ColorStyle.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                .help("Text colors the \(counted) themselves. Background keeps them black on a highlighter color. Uncheck a count's box to leave it uncolored.")
            }
            // One aligned row per count: its name, color and style buttons. What's left unmarked, and the
            // group's underline, are in the rows' help rather than taking a line of their own.
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
                ForEach(rows, id: \.title) { row in
                    countRow(row, counted: counted, colorsOn: colorsOn, highlight: highlight, separateOpacity: highlight && separate.wrappedValue)
                }
            }
            .help(note)
            if colorsOn && highlight {
                VStack(alignment: .leading, spacing: 4) {
                    opacityControls(opacity: opacity, separate: separate, rows: rows)
                }
            }
            countOptions(counted: counted, markers: markers, references: references, onlyColored: onlyColored)
        }
    }

    /// One line of extras for a group: small count numbers and, for verses, the other verses sharing each
    /// word or phrase; the ⋯ button holds the reference choices.
    private func countOptions(counted: String, markers: Binding<Bool>, references: Binding<Bool>, onlyColored: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Toggle("Count numbers ¹²³", isOn: markers)
                .help("Adds a small number after each counted \(counted.dropLast()) saying how many times it's used, for color-blind readers and black-and-white printing, with a key at the top of HTML, RTF and PDF exports.")
            if verses {
                Toggle("List other verses", isOn: references)
                    .help("After each counted \(counted.dropLast()), lists the other compared verses that contain it, like [John 3:16].")
                ReferenceOptionsButton(model: model, counted: counted, onlyColored: onlyColored)
                    .disabled(!references.wrappedValue)
            }
        }
        .fixedSize()
    }

    /// One opacity for every highlight, or a checkbox to give each its own slider in its row.
    @ViewBuilder private func opacityControls(opacity: Binding<Double>, separate: Binding<Bool>, rows: [CountRow]) -> some View {
        if !separate.wrappedValue {
            HStack {
                Text("Opacity")
                Slider(value: opacity, in: Options.highlightOpacityRange).frame(width: 120)
                    .accessibilityLabel("Highlight opacity")
                Text("\(Int((opacity.wrappedValue * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
            }
            .help("How strong every highlight is; lower lets more of the page show through.")
        }
        Toggle("Set each highlight's opacity separately", isOn: Binding(
            get: { separate.wrappedValue },
            set: { isSeparate in
                // Each separate slider starts where the shared one was, so nothing changes until moved.
                if isSeparate { for row in rows { row.opacity.wrappedValue = opacity.wrappedValue } }
                separate.wrappedValue = isSeparate
            }))
    }

    /// A count's grid row: its name, its color checkbox and well (when colors are on) and its style
    /// buttons; with separate highlight opacities, that count's opacity slider on a row below.
    @ViewBuilder private func countRow(_ row: CountRow, counted: String, colorsOn: Bool, highlight: Bool, separateOpacity: Bool) -> some View {
        GridRow {
            Text(row.title)
                .accessibilityHidden(true)
            if colorsOn {
                colorControls(row.title, isOn: row.isOn, color: highlight ? row.highlight : row.text, counted: counted)
            }
            styleButtons(row.title, style: row.style, counted: counted)
        }
        if colorsOn && separateOpacity {
            GridRow {
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                HStack {
                    Slider(value: row.opacity, in: Options.highlightOpacityRange)
                        .accessibilityLabel("\(row.title) highlight opacity")
                        .help("How strong the background for \(counted) \(row.title.lowercased()) is; lower lets more of the page show through.")
                    Text("\(Int((row.opacity.wrappedValue * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
                }
                .gridCellColumns(2)
                .disabled(!row.isOn.wrappedValue)
            }
        }
    }

    /// Bold, italic and underline buttons for one count, like a text editor's.
    private func styleButtons(_ title: String, style: Binding<CountStyle>, counted: String) -> some View {
        HStack(spacing: 2) {
            Toggle(isOn: style.bold) { Image(systemName: "bold") }
                .help("Bold the \(counted) \(title.lowercased())")
                .accessibilityLabel("Bold \(counted) \(title.lowercased())")
            Toggle(isOn: style.italic) { Image(systemName: "italic") }
                .help("Italicize the \(counted) \(title.lowercased())")
                .accessibilityLabel("Italic \(counted) \(title.lowercased())")
            Toggle(isOn: style.underline) { Image(systemName: "underline") }
                .help("Underline the \(counted) \(title.lowercased()) (\(counted == "words" ? "double" : "thick"); the single underline marks unique beginnings and endings)")
                .accessibilityLabel("Underline \(counted) \(title.lowercased())")
        }
        .toggleStyle(.button)
        .controlSize(.small)
    }

    private func colorControls(_ title: String, isOn: Binding<Bool>, color: WritableKeyPath<Options, NSColor>, counted: String) -> some View {
        // "Twice" appears under both words and shared phrases, so VoiceOver names which.
        HStack(spacing: 4) {
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .accessibilityLabel("Color \(counted) \(title.lowercased())")
            // The checkbox stays usable; only the color well follows it.
            ColorPicker(title, selection: model.colorBinding(color), supportsOpacity: false)
                .labelsHidden()
                .disabled(!isOn.wrappedValue)
                .accessibilityLabel("Color for \(counted) \(title.lowercased())")
        }
        .help("Uncheck to leave \(counted) \(title.lowercased()) uncolored.")
    }

    /// PDF background images: one for every page, or with flash cards optionally a separate image for
    /// the backs, plus how the images are sized (shared by both sides).
    @ViewBuilder private var backgroundControls: some View {
        let flashcards = model.content == .flashcards
        backgroundRow(flashcards ? (model.options.sameBackgroundBothSides ? "Background (both sides)" : "Front background") : "Background image", back: false)
        if flashcards {
            Toggle("Same background image on both sides", isOn: $model.options.sameBackgroundBothSides)
            if !model.options.sameBackgroundBothSides {
                backgroundRow("Back background", back: true)
            }
        }
        if model.options.backgroundImage != nil || (flashcards && !model.options.sameBackgroundBothSides && model.options.backBackgroundImage != nil) {
            Picker("Image size", selection: $model.options.backgroundFit) {
                ForEach(BackgroundFit.allCases) { Text($0.rawValue).tag($0) }
            }
            .fixedSize()
            .help("Actual size: the image's real size. Scale to fit: as large as possible while showing the whole image. Stretch to fit: fills the page exactly, changing the proportions if needed. Fit width / Fit height: the page's width or height. Always centered.")
            Text(Self.fitDescription(model.options.backgroundFit))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// A shadow behind the PDF text to keep it readable over background images.
    @ViewBuilder private var textShadowControls: some View {
        Toggle("Text shadow (easier to read over a background)", isOn: $model.options.textShadow)
        if model.options.textShadow {
            HStack {
                Picker("Shadow color", selection: $model.options.shadowColorMode) {
                    ForEach(ShadowColorMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .fixedSize()
                .help("Custom color: one color for every shadow. Contrast with text: black or white, whichever stands out most against each text color, so dark text gets a light shadow and light text a dark one.")
                if model.options.shadowColorMode == .custom {
                    ColorPicker("Shadow color", selection: model.colorBinding(\.shadowColor), supportsOpacity: false)
                        .labelsHidden()
                        .help("The shadow's color. Use Transparency to make it fainter.")
                }
            }
            shadowSlider("Transparency", value: $model.options.shadowTransparency, in: 0...1,
                         label: "\(Int((model.options.shadowTransparency * 100).rounded()))%",
                         help: "0% is a solid shadow; 100% makes it invisible.")
            shadowSlider("Size", value: $model.options.shadowSize, in: Options.shadowSizeRange,
                         label: model.options.shadowSize == 0 ? "Glow" : String(format: "%.1f pt", model.options.shadowSize),
                         help: "How far the shadow sits from the text, down and to the right. At 0 it surrounds the letters evenly as a glow, usually the most readable over busy images.")
            shadowSlider("Fade", value: $model.options.shadowFade, in: Options.shadowFadeRange,
                         label: model.options.shadowFade == 0 ? "Sharp" : String(format: "%.1f pt", model.options.shadowFade),
                         help: "How soft the shadow's edges are: 0 is a crisp copy of the letters; higher values blur it into a soft haze.")
        }
    }

    private func shadowSlider(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, label: String, help: String) -> some View {
        HStack {
            Text(title).frame(width: 90, alignment: .leading)
            Slider(value: value, in: range).frame(width: 180)
            Text(label).monospacedDigit().foregroundStyle(.secondary).frame(width: 60, alignment: .leading)
        }
        .help(help)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Shadow \(title.lowercased())")
        .accessibilityValue(label)
    }

    private static func fitDescription(_ fit: BackgroundFit) -> String {
        switch fit {
        case .actualSize: "Centered at its real size; a large image is cropped by the page edges."
        case .scaleToFit: "As large as possible with the whole image showing; proportions kept."
        case .stretchToFit: "Fills the page exactly; the image is distorted if its shape differs from the page."
        case .fitWidth: "Spans the page's width; proportions kept, so the top and bottom may be cropped."
        case .fitHeight: "Spans the page's height; proportions kept, so the sides may be cropped."
        }
    }

    private func backgroundRow(_ title: String, back: Bool) -> some View {
        HStack {
            Text(title)
            if let name = model.backgroundName(back: back) {
                Text(name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.secondary)
                    .help(name)
                Button("Change…") { model.chooseBackground(back: back) }
                Button("Remove") { model.removeBackground(back: back) }
            } else {
                Button("Choose Image…") { model.chooseBackground(back: back) }
                    .help("A photo (centered at its real size) or a PDF/SVG vector image (scaled to the page).")
            }
        }
    }

    /// How HTML is previewed on screen (exported files are the same either way). Web page needs the
    /// app's outgoing-network permission (Signing & Capabilities → App Sandbox → Outgoing Connections);
    /// a build without it previews styled text and shows no choice, since the user can't change that.
    @ViewBuilder private var htmlPreviewControl: some View {
        if HTMLPreviewMode.webPagesAvailable {
            Picker("Preview", selection: $htmlPreviewMode) {
                ForEach(HTMLPreviewMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .help("Web page shows the HTML exactly as a browser would. Quick text uses the app's own text view: same words, colors and size, without WebKit.")
        }
    }

    private func sizeControl(_ title: String, value: Binding<Double>) -> some View {
        Stepper(value: value, in: 6...576, step: 1) {
            HStack {
                Text(title)
                TextField("pt", value: value, format: .number).frame(width: 50)
                Text("pt").foregroundStyle(.secondary)
            }
        }
        .fixedSize()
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

            if phrases && (model.options.cardFrontContent.showsVerse || model.options.cardBackContent.showsVerse) {
                Picker("Shared phrases on verse sides", selection: $model.options.flashcardVerseColoring) {
                    ForEach(FlashcardVerseColoring.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("Show: verses on the cards are marked as in the Verses output, shared phrases included. Hide: only the word marking, without the shared phrases.")
            }

            if model.format == .pdf {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Label("PDF card layout", systemImage: "doc.richtext")
                        .font(.subheadline.weight(.semibold))
                    Toggle("Center text on the front and back", isOn: $model.options.centerFlashcards)
                    Picker("Scale text to fit", selection: $model.options.flashcardScaling) {
                        ForEach(FlashcardScaling.allCases) { Text($0.rawValue).tag($0) }
                    }
                    if model.options.flashcardScaling != .off {
                        Toggle("Fill each card (ignore text sizes)", isOn: $model.options.ignoreSizesWhenScaling)
                            .help("Grow or shrink the selected sides to fill the card, instead of only shrinking text that does not fit.")
                    }
                }
            }
        }
    }

    private var frontSize: Binding<Double> {
        model.format == .pdf ? $model.options.pdfFrontSize : $model.options.ankiFrontSize
    }

    private var backSize: Binding<Double> {
        model.format == .pdf ? $model.options.pdfBackSize : $model.options.ankiBackSize
    }

    private var phraseFrequencyControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Create cards for phrases used:")
            HStack(spacing: 8) {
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
            // The same setting as Marking → Shared phrases, here so it can be set with phrase marking off.
            VStack(alignment: .leading, spacing: 2) {
                Text("Shortest phrase: \(model.longestPhraseMinimum) words").monospacedDigit()
                Slider(value: Binding(get: { Double(model.longestPhraseMinimum) }, set: { model.longestPhraseMinimum = Int($0.rounded()) }),
                       in: Double(ComparisonUnit.phraseLengths.lowerBound)...Double(ComparisonUnit.phraseLengths.upperBound))
                    .accessibilityLabel("Shortest phrase")
                    .accessibilityValue("\(model.longestPhraseMinimum) words")
            }
            .help("The shortest shared phrase that gets a card. Raise it for only longer passages the verses have in common. The same setting as Marking → Shared phrases.")
        }
    }

    private var wordFrequencyControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Create cards for words used:")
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
                Picker("Content", selection: $content) {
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
struct WordListsSection: View {
    @Bindable var model: AppModel
    @State private var editing: WordList.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if model.options.wordLists.isEmpty {
                Text("Highlight your own words and phrases, each list in its own color. Import text files with one word or phrase per line, or start a new list and type it in.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach($model.options.wordLists) { $list in
                // The name gets the room; the count sits under it, and the rest is in the ⋯ menu.
                HStack(spacing: 6) {
                    Toggle("Highlight \(list.name)", isOn: $list.enabled).labelsHidden()
                    if let index = model.options.wordLists.firstIndex(where: { $0.id == list.id }), list.sharesColorWith != nil {
                        // Sharing another list's color: show it; the menu changes or ends the sharing.
                        let shared = model.options.highlightColor(ofList: index)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color(nsColor: shared.color.withAlphaComponent(shared.opacity)))
                            .frame(width: 38, height: 20)
                            .overlay { Image(systemName: "link").font(.caption).foregroundStyle(.black.opacity(0.6)) }
                            .help("Shares the color of “\(leaderName(of: list))”")
                    } else {
                        ColorPicker("Color for \(list.name)", selection: color(of: $list), supportsOpacity: true)
                            .labelsHidden()
                            .help("The list's highlight; the color window's opacity slider makes it lighter.")
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        TextField("Name", text: $list.name)
                            .textFieldStyle(.plain)
                            .accessibilityLabel("List name")
                        Text(list.entries.count == 1 ? "1 word or phrase" : "\(list.entries.count.formatted()) words and phrases")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    listMenu(for: list)
                }
                .opacity(list.enabled ? 1 : 0.6)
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
                    .help("Place Names, Nouns, Proper Nouns, Verbs, Names of People and Names of Things, made from the KJV. They start switched off.")
            }
            if model.options.wordLists.contains(where: { $0.builtIn != nil }) {
                Label(WordList.builtInNote, systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.options.wordLists.count > 1 {
                Text("Use a list's ⋯ menu to edit its words or give several lists one color. A word in several lists takes the highest list's color.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func leaderName(of list: WordList) -> String {
        model.options.wordLists.first { $0.id == list.sharesColorWith }?.name ?? ""
    }

    /// A list's actions: edit its words, share another list's color (or go back to its own), remove it.
    private func listMenu(for list: WordList) -> some View {
        let others = model.options.wordLists.filter { $0.id != list.id && $0.sharesColorWith == nil }
        return Menu {
            Button("Edit Words…") { editing = list.id }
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
        .help("Edit, share a color with another list, or remove")
        .accessibilityLabel("Actions for \(list.name)")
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

/// Edits a list's words, one per line. Changes apply when the editor closes, so typing isn't interrupted.
struct WordListEditor: View {
    @Binding var list: WordList
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Name", text: $list.name).font(.headline)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(name, isOn: $marking.enabled)
                .help("The \(title == "beginnings" ? "opening" : "closing") words that set each verse apart from the others. Always worked out word by word.")
            if marking.enabled, let matchesBeginnings {
                Toggle("Same style as opening words", isOn: matchesBeginnings)
                    .padding(.leading, 20)
                    .help("Use the opening words' styles, color, divider and choices (the divider goes before the closing words). Turn off to style closing words separately.")
            }
            if marking.enabled && matchesBeginnings?.wrappedValue != true {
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
            Text("When two markings land on the same word, the higher one wins: its text color, underline, and count number and other verses show. Backgrounds blend, with the higher one on top. Bold and italics always combine.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Toggle("Rank each count separately", isOn: $options.splitCountPriorities.animation(.easeInOut(duration: 0.15)))
                .help("Split Rare Word Count (once, twice, 3 times) and Shared phrases (twice, 3 times, 4 times) into a row each, so, for example, phrases used twice can rank above words used once but below words used 3 times.")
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
                    Toggle("Only for colored \(counted)", isOn: $onlyColored)
                        .help("When a count's color box is unchecked, those \(counted) don't list other verses either.")
                    Divider()
                    Text("For words and phrases").font(.caption).foregroundStyle(.secondary)
                    Toggle("Mark each as earlier (<) or later (>) in your list", isOn: $model.options.directions)
                    switch model.format {
                    case .html: Toggle("Link each to its verse in the document", isOn: $model.options.htmlLinks)
                    case .pdf: Toggle("Link each to its verse in the document", isOn: $model.options.pdfLinks)
                    case .rtf: Toggle("Link each to its verse in the document", isOn: $model.options.rtfLinks)
                    case .anki, .csv: EmptyView()
                    }
                }
                .padding()
            }
    }
}

/// The font of PDF exports: suggested book fonts first, then every font family installed on this Mac.
/// Each name is shown in its own font, so the choice can be seen before it's made.
struct PDFFontPicker: View {
    @Binding var font: String
    private let installed = NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }.sorted()
    private var suggested: [String] { Options.suggestedPDFFonts.filter(installed.contains) }

    var body: some View {
        Picker("Font", selection: $font) {
            Section("Suggested") {
                ForEach(suggested, id: \.self) { name in Text(name).font(.custom(name, size: 13)).tag(name) }
            }
            Section("All fonts") {
                ForEach(installed, id: \.self) { name in Text(name).tag(name) }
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
