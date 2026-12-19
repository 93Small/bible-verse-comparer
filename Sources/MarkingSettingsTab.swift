import SwiftUI
import AppKit

private struct FrequencyMarkerButton: View {
    let title: String
    let counted: String
    @Binding var markers: CustomMarkers
    @State private var editing = false

    var body: some View {
        Button {
            editing = true
        } label: {
            Label(title, systemImage: markers.isActive ? "checkmark.circle.fill" : "pencil.circle")
        }
        .buttonStyle(.borderless)
        .help("Customize markers for \(counted) \(title.lowercased())")
        .popover(isPresented: $editing) {
            VStack(alignment: .leading, spacing: 10) {
                Text("\(counted.capitalized) \(title.lowercased())").font(.headline)
                CustomMarkerEditor(markers: $markers, showsBookends: false)
                HStack {
                    Button("Clear") { markers = CustomMarkers() }
                    Spacer()
                    Button("Done") { editing = false }.keyboardShortcut(.defaultAction)
                }
            }
            .frame(width: 280)
            .padding()
        }
    }
}

/// The Marking tab: what's marked in the verses and how (colors, styles, count numbers, references).
extension SettingsInspector {
    /// What's marked in the verses and how.
    @ViewBuilder var markingTab: some View {
        if !verses {
            Label("For a word index, this tab only sets how the listed words and phrases look. What the index lists is chosen on the Export tab.",
                  systemImage: "info.circle")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
        }
        // The tab-wide choices share one card, like the sections below: the style, colors on or off, and
        // (for verses) what counts as the same word.
        VStack(alignment: .leading, spacing: 8) {
            MarkingStylePicker(model: model)
                .padding(.leading, 24)   // lines its symbol up with the section symbols under it
                .settingsAnchor(.markingStyles, highlighted: highlighted)
            Divider()
            useColorsSection
            // For a word index, what counts as one word decides what the index lists, so it's on the Export tab.
            if verses {
                Divider()
                wordMatchingSection
                    .settingsAnchor(.sameWord, highlighted: highlighted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .settingsCard()
        Divider()
        SwitchSection("Word frequency", symbol: "number", isOn: $model.options.markWords,
                      help: "Color and style each word by how many times it occurs in the list.") { wordsSection }
            .settingsAnchor(.rareWords, highlighted: highlighted)
        Divider()
        SwitchSection("Shared phrases", symbol: "text.quote", isOn: $model.markPhrases,
                      help: "Find the longest runs of words each verse shares with others, and mark them (highlighted by default), alongside or instead of words.") { phrasesSection }
            .settingsAnchor(.phrases, highlighted: highlighted)
        if verses {
            Divider()
            SwitchSection("Unique verse sections", symbol: "text.line.first.and.arrowtriangle.forward", isOn: $model.options.marksUniqueSections,
                          help: "Mark each verse's opening and closing words that no other compared verse shares.") {
                VStack(alignment: .leading, spacing: 10) {
                    UniqueMarkingControls(title: "beginnings", name: "Opening words", marking: $model.options.uniqueBeginning, markerPlacement: "after",
                                          colorsOn: model.options.useColors)
                    UniqueMarkingControls(title: "endings", name: "Closing words", marking: $model.options.uniqueEnding, markerPlacement: "before",
                                          matchesBeginnings: $model.options.uniqueEndingMatchesBeginning, colorsOn: model.options.useColors)
                }
            }
            .settingsAnchor(.uniqueWords, highlighted: highlighted)
        }
        if verses && showsAdvanced {
            Divider()
            SettingsSection("Marking priority", summary: prioritySummary, symbol: "list.number", isExpanded: $prioritiesOpen) {
                PriorityOrderEditor(options: $model.options)
            }
            .settingsAnchor(.priorities, highlighted: highlighted)
        }
    }

    /// The master color switch: off gives black-and-white output with every style kept.
    var useColorsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                SectionTitle(title: "Use colors", symbol: "paintpalette")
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
        .settingsAnchor(.useColors, highlighted: highlighted)
    }

    /// What counts as the same word: exact spellings, word forms, or (with the KJV) Strong's numbers.
    @ViewBuilder var wordMatchingSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                // The title keeps its one line; the menu takes what's left (it's sized to its longest choice).
                SectionTitle(title: "Same word", symbol: "equal.circle").fixedSize()
                Spacer(minLength: 8)
                wordMatchingPicker.frame(maxWidth: 180)
            }
            wordMatchingCaption.padding(.leading, 24)
        }
    }

    /// The Same word choice. One setting, shown on the Marking tab for verses and flash cards and on the
    /// Export tab (by Index entries) for a word index.
    var wordMatchingPicker: some View {
        Picker("Same word", selection: $model.options.wordMatching) {
            ForEach(model.wordMatchingChoices) { Text($0.title).tag($0) }
        }
        .labelsHidden()
        .help("What counts as the same word when counting, marking, listing other verses and making the word index. Changing it compares the list again.")
    }

    /// What the chosen Same word means, or why Strong's numbers aren't used with this Bible.
    var wordMatchingCaption: some View {
        Text(model.options.wordMatching == .strongs && !model.strongsAvailable
             ? "Only the built-in KJV has Strong’s numbers, so with this Bible words are matched by exact spelling."
             : model.options.wordMatching.summary.prefix(1).capitalized + model.options.wordMatching.summary.dropFirst() + ".")
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The ranking in use, highest first, for the folded Priorities section.
    var prioritySummary: String {
        model.options.splitCountPriorities
            ? model.options.detailedPriority.map(\.title).joined(separator: " › ")
            : model.options.priority.map(\.title).joined(separator: " › ")
    }

    /// Marking each word by how many times it's used in the list.
    @ViewBuilder var wordsSection: some View {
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
                markers: $model.options.countMarkers, markerStyle: $model.options.markerStyle,
                markerPosition: $model.options.markerPosition,
                references: $model.options.showWordReferences,
                onlyColored: $model.options.referencesOnlyForColoredWords)
        }
    }

    /// Finding the longest runs of words the verses share, and marking them by how often they're shared.
    @ViewBuilder var phrasesSection: some View {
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
                markers: $model.options.phraseMarking.countMarkers, markerStyle: $model.options.phraseMarking.markerStyle,
                markerPosition: $model.options.phraseMarking.markerPosition,
                references: $model.options.phraseMarking.showReferences,
                onlyColored: $model.options.phraseMarking.referencesOnlyForColored)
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
    @ViewBuilder func countMarkingGroup(counted: String, colorStyle: Binding<ColorStyle>, opacity: Binding<Double>,
                                                separate: Binding<Bool>, rows: [CountRow], note: String, markers: Binding<Bool>, markerStyle: Binding<OccurrenceMarker>,
                                                markerPosition: Binding<MarkerPosition>, references: Binding<Bool>, onlyColored: Binding<Bool>) -> some View {
        let colorsOn = model.options.useColors
        let highlight = colorStyle.wrappedValue == .highlight
        VStack(alignment: .leading, spacing: 6) {
            if colorsOn {
                HStack {
                    Text("Color")
                    Picker("Color style", selection: colorStyle) {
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
                // Bold, italic and underline are advanced, but stay in view while a count uses them.
                let styles = showsAdvanced || rows.contains {
                    let style = $0.style.wrappedValue
                    return style.bold || style.italic || style.underline
                }
                ForEach(rows, id: \.title) { row in
                    countRow(row, counted: counted, colorsOn: colorsOn, highlight: highlight, separateOpacity: highlight && separate.wrappedValue, styles: styles)
                }
            }
            .help(note)
            if colorsOn && highlight {
                VStack(alignment: .leading, spacing: 4) {
                    opacityControls(opacity: opacity, separate: separate, rows: rows)
                }
            }
            countOptions(counted: counted, rows: rows, markers: markers, markerStyle: markerStyle, markerPosition: markerPosition, references: references, onlyColored: onlyColored)
        }
    }

    /// One line of extras for a group: small count numbers and, for verses, the other verses sharing each
    /// word or phrase; the ⋯ button holds the reference choices.
    func countOptions(counted: String, rows: [CountRow], markers: Binding<Bool>, markerStyle: Binding<OccurrenceMarker>, markerPosition: Binding<MarkerPosition>, references: Binding<Bool>, onlyColored: Binding<Bool>) -> some View {
        // A line each, so the narrow panel never cuts them off.
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: markers) { Label("Occurrence markers", systemImage: "textformat.superscript") }
                .help("Show how many times each counted \(counted.dropLast()) occurs, even without color.")
            if markers.wrappedValue {
                Picker("Marker style for \(counted)", selection: markerStyle) {
                    Text("Numbers").tag(OccurrenceMarker.numbers)
                    Text("Letters").tag(OccurrenceMarker.letters)
                    Text("Custom").tag(OccurrenceMarker.custom)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                if markerStyle.wrappedValue == .custom {
                    ForEach(rows, id: \.title) { row in
                        FrequencyMarkerButton(title: row.title, counted: counted, markers: row.style.markers)
                    }
                } else {
                    Picker("Marker position for \(counted)", selection: markerPosition) {
                        Text("Superscript").tag(MarkerPosition.superscript)
                        Text("Subscript").tag(MarkerPosition.subscript)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    if markerStyle.wrappedValue == .letters {
                        Text("A = 1 · B = 2 · C = 3 · D = 4").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if verses {
                HStack(spacing: 6) {
                    Toggle(isOn: references) { Label("Show cross-references", systemImage: "textformat.subscript") }
                        .help("After each counted \(counted.dropLast()), lists the other compared verses that contain it, like [John 3:16].")
                    if showsAdvanced {
                        ReferenceOptionsButton(model: model, counted: counted, onlyColored: onlyColored)
                            .disabled(!references.wrappedValue)
                    }
                }
            }
        }
    }

    /// One opacity for every highlight, or a checkbox to give each its own slider in its row.
    @ViewBuilder func opacityControls(opacity: Binding<Double>, separate: Binding<Bool>, rows: [CountRow]) -> some View {
        if !separate.wrappedValue {
            HStack {
                Text("Opacity")
                Slider(value: opacity, in: Options.highlightOpacityRange) { model.adjusting = $0 }.frame(width: 120)
                    .accessibilityLabel("Highlight opacity")
                Text("\(Int((opacity.wrappedValue * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
            }
            .help("How strong every highlight is; lower lets more of the page show through.")
        }
        // Advanced, but kept in view while it's on, so the separate sliders never appear unexplained.
        if showsAdvanced || separate.wrappedValue {
        Toggle("Set each highlight's opacity separately", isOn: Binding(
            get: { separate.wrappedValue },
            set: { isSeparate in
                // Each separate slider starts where the shared one was, so nothing changes until moved.
                if isSeparate { for row in rows { row.opacity.wrappedValue = opacity.wrappedValue } }
                separate.wrappedValue = isSeparate
            }))
        }
    }

    /// A count's grid row: its name, its color checkbox and well (when colors are on) and its style
    /// buttons; with separate highlight opacities, that count's opacity slider on a row below.
    @ViewBuilder func countRow(_ row: CountRow, counted: String, colorsOn: Bool, highlight: Bool, separateOpacity: Bool, styles: Bool) -> some View {
        GridRow {
            Text(row.title)
                .accessibilityHidden(true)
            if colorsOn {
                colorControls(row.title, isOn: row.isOn, color: highlight ? row.highlight : row.text, counted: counted)
            }
            HStack(spacing: 4) {
                if styles {
                    styleButtons(row.title, style: row.style, counted: counted)
                }
                BookendsButton(described: "\(counted) \(row.title.lowercased())", bookends: row.style.bookends)
            }
        }
        if colorsOn && separateOpacity {
            GridRow {
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                HStack {
                    Slider(value: row.opacity, in: Options.highlightOpacityRange) { model.adjusting = $0 }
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
    func styleButtons(_ title: String, style: Binding<CountStyle>, counted: String) -> some View {
        HStack(spacing: 2) {
            Toggle(isOn: style.bold) { Image(systemName: "bold") }
                .help("Bold the \(counted) \(title.lowercased())")
                .accessibilityLabel("Bold \(counted) \(title.lowercased())")
            Toggle(isOn: style.italic) { Image(systemName: "italic") }
                .help("Italicize the \(counted) \(title.lowercased())")
                .accessibilityLabel("Italic \(counted) \(title.lowercased())")
            Toggle(isOn: style.underline) { Image(systemName: "underline") }
                .help("Underline the \(counted) \(title.lowercased()) (\(counted == "words" ? "double" : "thick"); the single underline marks opening and closing words)")
                .accessibilityLabel("Underline \(counted) \(title.lowercased())")
        }
        .toggleStyle(.button)
        .controlSize(.small)
    }

    func colorControls(_ title: String, isOn: Binding<Bool>, color: WritableKeyPath<Options, NSColor>, counted: String) -> some View {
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
}

/// The Style menu at the top of the Marking tab: the built-in and saved marking styles (the one in use
/// checked), saving the current marking as a style, and deleting saved ones.
struct MarkingStylePicker: View {
    @Bindable var model: AppModel
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        let current = model.currentMarkingStyle
        HStack {
            Label("Style", systemImage: "wand.and.stars")
            Menu(current?.name ?? "Custom") {
                Section("Built in") {
                    ForEach(MarkingStyle.builtIn) { style in item(style, current: current) }
                }
                if !model.markingStyles.isEmpty {
                    Section("Saved") {
                        ForEach(model.markingStyles) { style in item(style, current: current) }
                    }
                }
                Divider()
                Button("Save Current Marking as a Style…") {
                    name = current.map { MarkingStyle.builtIn.contains($0) ? "" : $0.name } ?? ""
                    naming = true
                }
                if !model.markingStyles.isEmpty {
                    Menu("Delete Style") {
                        ForEach(model.markingStyles) { style in
                            Button(style.name) { model.deleteMarkingStyle(style.id) }
                        }
                    }
                }
            }
            .fixedSize()
            .help("Switch between ways of marking the verses at once: colors, styles, count numbers, other verses, and opening and closing words. Edit → Undo goes back.")
        }
        .alert("Save marking style", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Save") { model.saveMarkingStyle(named: name) }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saves the colors, styles, count numbers, other-verse and opening/closing word settings under a name, to use again from this menu. A style with the same name is replaced.")
        }
    }

    private func item(_ style: MarkingStyle, current: MarkingStyle?) -> some View {
        Toggle(style.name, isOn: Binding(get: { current?.id == style.id }, set: { _ in model.applyMarkingStyle(style) }))
    }
}
