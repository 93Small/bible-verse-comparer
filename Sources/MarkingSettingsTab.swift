import SwiftUI
import AppKit

/// The Compare tab (how words are matched, and what's compared and marked: counts, phrases, unique
/// sections, word lists, other verses) and the Style tab (how every mark looks).
extension SettingsInspector {
    /// What counts as the same word, and what the comparison marks in the verses: each kind of marking on
    /// or off, which of its counts, and whether the other verses are listed; and the word lists.
    @ViewBuilder var compareTab: some View {
        if !verses {
            Label("For a word index, what it lists is chosen on the Output tab. These choose what's marked in it.", systemImage: "info.circle")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
        }
        wordMatchingSection
            .frame(maxWidth: .infinity, alignment: .leading)
            .settingsCard()
            .settingsAnchor(.sameWord, highlighted: highlighted)
        Divider()
        SwitchSection("Word frequency", symbol: "number", isOn: $model.options.markWords,
                      help: "Mark each word by how many times it occurs in the list.") {
            countChoices(counted: "words", counts: [(1, "Once"), (2, "Twice"), (3, "3 times")],
                         marks: { model.options.marksWordCount($0) }, set: { model.options.setMarksWordCount($0, $1) },
                         references: $model.options.showWordReferences, onlyColored: $model.options.referencesOnlyForColoredWords)
        }
        .settingsAnchor(.rareWords, highlighted: highlighted)
        Divider()
        SwitchSection("Shared phrases", symbol: "text.quote", isOn: $model.markPhrases,
                      help: "Find the longest runs of words each verse shares with others, and mark them, alongside or instead of words.") {
            VStack(alignment: .leading, spacing: 6) {
                countChoices(counted: "phrases", counts: [(2, "Twice"), (3, "3 times"), (4, "4 times")],
                             marks: { model.options.phraseMarking.marksCount($0) }, set: { model.options.phraseMarking.setMarksCount($0, $1) },
                             references: $model.options.phraseMarking.showReferences, onlyColored: $model.options.phraseMarking.referencesOnlyForColored)
                if verses {
                    Toggle(isOn: $model.options.phraseMarking.showsOverlaps) { Label("Show overlapping phrases", systemImage: "square.on.square") }
                        .help("Give every shared phrase a word belongs to its own bookends and occurrence number, including phrases that overlap or sit inside longer ones. Off, only each word's longest phrase gets them. Colors always follow the longest phrase.")
                }
                shortestPhraseControl
            }
        }
        .settingsAnchor(.phrases, highlighted: highlighted)
        if verses {
            Divider()
            SwitchSection("Unique verse sections", symbol: "text.line.first.and.arrowtriangle.forward", isOn: $model.options.marksUniqueSections,
                          help: "Mark each verse's opening and closing words that no other compared verse shares.") {
                VStack(alignment: .leading, spacing: 6) {
                    UniqueMarkingControls(title: "beginnings", name: "Opening words", marking: $model.options.uniqueBeginning, markerPlacement: "after")
                    UniqueMarkingControls(title: "endings", name: "Closing words", marking: $model.options.uniqueEnding, markerPlacement: "before")
                }
            }
            .settingsAnchor(.uniqueWords, highlighted: highlighted)
        }
        Divider()
        SettingsSection("Word lists", summary: String(localized: "\(model.options.wordLists.filter(\.enabled).count) enabled"), symbol: "list.bullet.rectangle", isExpanded: $wordListsOpen) { WordListsSection(model: model) }
            .settingsAnchor(.wordLists, highlighted: highlighted)
    }

    /// Which counts of a kind are marked (a checkbox each), and whether each marked one lists the other
    /// verses it's in; the ⋯ button holds the reference choices.
    func countChoices(counted: String, counts: [(Int, String)], marks: @escaping (Int) -> Bool, set: @escaping (Int, Bool) -> Void,
                      references: Binding<Bool>, onlyColored: Binding<Bool>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Mark \(counted) used").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                ForEach(counts, id: \.0) { count, title in
                    Toggle(title, isOn: Binding(get: { marks(count) }, set: { set(count, $0) }))
                        .help("Mark \(counted) used \(title.lowercased()). Unchecked, they're left plain: no color, style, markers or cross-references.")
                }
            }
            if verses {
                HStack(spacing: 6) {
                    Toggle(isOn: references) { Label("Show cross-references", systemImage: "textformat.subscript") }
                        .help("After each marked \(counted.dropLast()), list the other compared verses that contain it, like [John 3:16].")
                    if showsAdvanced {
                        ReferenceOptionsButton(model: model, counted: counted, onlyColored: onlyColored)
                            .disabled(!references.wrappedValue)
                    }
                }
            }
        }
    }

    /// How every marking looks: the style and colors, then each kind of marking that's on, the word lists
    /// that are on, and the priority.
    @ViewBuilder var styleTab: some View {
        if !verses {
            Label("Sets how the index's words and phrases look.", systemImage: "info.circle")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .help("For a word index, this tab only sets how the listed words and phrases look. What the index lists is chosen on the Output tab.")
            Divider()
        }
        // The tab-wide choices share one card: the style, and colors on or off.
        VStack(alignment: .leading, spacing: 8) {
            MarkingStylePicker(model: model)
                .padding(.leading, 24)   // lines its symbol up with the section symbols under it
                .settingsAnchor(.markingStyles, highlighted: highlighted)
            Divider()
            useColorsSection
            let key = MarkingKey(options: model.options, content: model.content, unit: model.activeUnit,
                                 format: model.format, sampleReference: model.sampleReference,
                                 customize: { model.requestedSetting = $0 })
            if key.isShown {
                Divider()
                key.font(.caption)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(.white, in: RoundedRectangle(cornerRadius: 6))
                    .environment(\.colorScheme, .light)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .settingsCard()
        Divider()
        LookSection("Word frequency", symbol: "number", isOn: model.options.markWords) { wordsSection }
            .settingsAnchor(.wordLook, highlighted: highlighted)
        Divider()
        LookSection("Shared phrases", symbol: "text.quote", isOn: model.markPhrases) { phrasesSection }
            .settingsAnchor(.phraseLook, highlighted: highlighted)
        if verses {
            Divider()
            LookSection("Unique verse sections", symbol: "text.line.first.and.arrowtriangle.forward", isOn: model.options.marksUniqueSections) {
                VStack(alignment: .leading, spacing: 10) {
                    UniqueMarkingControls(title: "beginnings", name: "Opening words", marking: $model.options.uniqueBeginning, markerPlacement: "after",
                                          colorsOn: model.options.useColors, styleOnly: true)
                    UniqueMarkingControls(title: "endings", name: "Closing words", marking: $model.options.uniqueEnding, markerPlacement: "before",
                                          matchesBeginnings: $model.options.uniqueEndingMatchesBeginning, colorsOn: model.options.useColors, styleOnly: true)
                }
            }
            .settingsAnchor(.uniqueLook, highlighted: highlighted)
        }
        Divider()
        LookSection("Word lists", symbol: "list.bullet.rectangle", isOn: true) { WordListStylesSection(model: model) }
            .settingsAnchor(.listLook, highlighted: highlighted)
        if verses && showsAdvanced {
            Divider()
            SettingsSection("Marking priority", summary: prioritySummary, symbol: "list.number", isExpanded: $prioritiesOpen) {
                PriorityOrderEditor(options: $model.options)
            }
            .settingsAnchor(.priorities, highlighted: highlighted)
        }
    }

    /// The shortest run of words that counts as a shared phrase.
    var shortestPhraseControl: some View {
        // The label and value sit above the slider, so the narrow panel never cuts them off.
        VStack(alignment: .leading, spacing: 2) {
            Text("Shortest shared phrase: \(model.longestPhraseMinimum) words").monospacedDigit()
            Slider(value: Binding(get: { Double(model.longestPhraseMinimum) }, set: { model.longestPhraseMinimum = Int($0.rounded()) }),
                   in: Double(ComparisonUnit.phraseLengths.lowerBound)...Double(ComparisonUnit.phraseLengths.upperBound))
                .accessibilityLabel("Shortest phrase")
                .accessibilityValue("\(model.longestPhraseMinimum) words")
        }
        .help("The shortest shared phrase that counts. Raise it to see only longer passages the verses have in common.")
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
                Text("Colors off. Your color choices are kept.")
                    .font(.caption).foregroundStyle(.secondary)
                    .help("Bold, italics, underlines and count numbers still show; the color settings below come back when this is on.")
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
                SectionTitle(title: "Compare:", symbol: "equal.circle").fixedSize()
                Spacer(minLength: 8)
                wordMatchingPicker.frame(maxWidth: 180)
            }
            wordMatchingCaption.padding(.leading, 24)
            if model.options.wordMatching != Options().wordMatching {
                Button("Reset Word Matching") { model.options.wordMatching = Options().wordMatching }
                    .controlSize(.small)
                    .padding(.leading, 24)
            }
        }
    }

    /// The Compare: choice (what counts as the same word). One setting, shown on the Compare tab, and for a word index on the Output tab
    /// too (by Index entries), where it decides what the index lists.
    var wordMatchingPicker: some View {
        Picker("Compare:", selection: $model.options.wordMatching) {
            ForEach(model.wordMatchingChoices) { Text($0.title).tag($0) }
        }
        .labelsHidden()
        .help("What counts as the same word when counting, marking, listing other verses and making the word index. Changing it compares the list again.")
    }

    /// What the chosen Compare: setting means, or why Strong's numbers aren't used with this Bible.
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
                // Only the counts marked on the Compare tab.
                rows: zip([1, 2, 3], [
                    CountRow(title: "Used once", isOn: $model.options.colorOnce, text: \.blue, highlight: \.highlightOnce, style: $model.options.styleOnce, opacity: $model.options.highlightOnceOpacity),
                    CountRow(title: "Used twice", isOn: $model.options.colorTwice, text: \.green, highlight: \.highlightTwice, style: $model.options.styleTwice, opacity: $model.options.highlightTwiceOpacity),
                    CountRow(title: "Used 3 times", isOn: $model.options.colorThreeTimes, text: \.red, highlight: \.highlightThreeTimes, style: $model.options.styleThreeTimes, opacity: $model.options.highlightThreeTimesOpacity),
                ]).filter { model.options.marksWordCount($0.0) }.map(\.1),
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
            countMarkingGroup(
                counted: "phrases",
                colorStyle: $model.options.phraseMarking.colorStyle, opacity: $model.options.phraseMarking.opacity, separate: $model.options.phraseMarking.separateOpacities,
                rows: zip([2, 3, 4], [
                    CountRow(title: "Used twice", isOn: $model.options.phraseMarking.colorTwice, text: \.phraseMarking.twice, highlight: \.phraseMarking.highlightTwice, style: $model.options.phraseMarking.styleTwice, opacity: $model.options.phraseMarking.twiceOpacity),
                    CountRow(title: "Used 3 times", isOn: $model.options.phraseMarking.colorThreeTimes, text: \.phraseMarking.threeTimes, highlight: \.phraseMarking.highlightThreeTimes, style: $model.options.phraseMarking.styleThreeTimes, opacity: $model.options.phraseMarking.threeTimesOpacity),
                    CountRow(title: "Used 4 times", isOn: $model.options.phraseMarking.colorFourTimes, text: \.phraseMarking.fourTimes, highlight: \.phraseMarking.highlightFourTimes, style: $model.options.phraseMarking.styleFourTimes, opacity: $model.options.phraseMarking.fourTimesOpacity),
                ]).filter { model.options.phraseMarking.marksCount($0.0) }.map(\.1),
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
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                Picker("Marker position for \(counted)", selection: markerPosition) {
                    Text("Superscript").tag(MarkerPosition.superscript)
                    Text("Subscript").tag(MarkerPosition.subscript)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                if markerStyle.wrappedValue == .letters {
                    Text("A = 1 · B = 2 · C = 3 · D = 4").font(.caption).foregroundStyle(.secondary)
                }
                // Phrases span several words, so their number can mark where each one starts too.
                if counted == "phrases" {
                    Toggle("Number both ends of each phrase", isOn: $model.options.phraseMarking.markersOnBothEnds)
                        .help("Put the occurrence number before each phrase (and its opening bookend) as well as after it, like ²[God so loved the world]², so the two ends of overlapping phrases can be matched up.")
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
                .lineLimit(1)
                .fixedSize()
                .accessibilityHidden(true)
            if colorsOn {
                colorControls(row.title, isOn: row.isOn, color: highlight ? row.highlight : row.text, counted: counted)
            }
            HStack(spacing: 4) {
                if styles {
                    styleButtons(row.title, style: row.style, counted: counted)
                }
                CountMarkersButton(described: "\(counted) \(row.title.lowercased())", style: row.style)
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

/// The Preset menu at the top of the Style tab: the built-in and saved presets (the one in use
/// checked), saving the current marking as a preset, and deleting saved ones. (In code a preset is a
/// MarkingStyle; only the names people read say preset.)
struct MarkingStylePicker: View {
    @Bindable var model: AppModel
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        let current = model.currentMarkingStyle
        let fullName = current?.name ?? "Custom"
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Label("Preset", systemImage: "wand.and.stars")
                Menu {
                    Section("Built in") {
                        ForEach(MarkingStyle.builtIn) { style in item(style, current: current) }
                    }
                    if !model.markingStyles.isEmpty {
                        Section("Saved") {
                            ForEach(model.markingStyles) { style in item(style, current: current) }
                        }
                    }
                    Divider()
                    Button("Save Current Marking as a Preset…") {
                        name = current.map { MarkingStyle.builtIn.contains($0) ? "" : $0.name } ?? ""
                        naming = true
                    }
                    if !model.markingStyles.isEmpty {
                        Menu("Delete Preset") {
                            ForEach(model.markingStyles) { style in
                                Button(style.name) { model.deleteMarkingStyle(style.id) }
                            }
                        }
                    }
                } label: {
                    // A long name is shortened here, so it can't widen the panel; the menu lists it in full.
                    Text(Self.shortened(fullName))
                }
                .fixedSize()
                .help("\(fullName == Self.shortened(fullName) ? "" : "\(fullName). ")Switch between ways of marking the verses at once: colors, styles, count numbers, other verses, and opening and closing words. Edit → Undo goes back.")
                .accessibilityValue(fullName)
            }
            // A changed marking says what it's changed from, so there's a way back.
            if let nearest = model.nearestMarkingStyle {
                Text("\(nearest.style.name), with changed \(nearest.changes.formatted(.list(type: .and))).")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .help("Choose \(nearest.style.name) in the menu to go back to it, or save this marking as a preset of your own.")
            }
        }
        .alert("Save preset", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Save") { model.saveMarkingStyle(named: name) }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saves the colors, styles, count numbers, other-verse and opening/closing word settings under a name, to use again from this menu. A preset with the same name is replaced.")
        }
    }

    /// The most characters of a preset's name shown on the menu's button.
    static let shownLength = 20

    /// The name as the button shows it: cut to `shownLength` characters, ending in "…", when longer.
    static func shortened(_ name: String) -> String {
        guard name.count > shownLength else { return name }
        return name.prefix(shownLength - 1).trimmingCharacters(in: .whitespaces) + "…"
    }

    private func item(_ style: MarkingStyle, current: MarkingStyle?) -> some View {
        Toggle(style.name, isOn: Binding(get: { current?.id == style.id }, set: { _ in model.applyMarkingStyle(style) }))
    }
}
