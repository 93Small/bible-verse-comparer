import SwiftUI
import AppKit

/// The middle of the window: a key to the markings, page-fit warnings, the preview, and a status bar.
struct PreviewColumn: View {
    @Bindable var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AppModel.Key.section("markingKeyPreview")) private var markingKeyExpanded = false

    var body: some View {
        VStack(spacing: 0) {
            if !model.readingMode && model.tourStep != nil {
                StudyGuidance(model: model)
                Divider()
            }
            if model.input != model.comparedInput && model.showsComparison {
                ListChangedBar(model: model)
                Divider()
            }
            let key = MarkingKey(options: model.options, content: model.content, unit: model.comparison?.unit ?? .words, format: model.format,
                                 sampleReference: model.sampleReference, comparison: model.comparison,
                                 customize: { model.requestedSetting = $0 })
            if !model.readingMode && model.showsComparison && key.isShown {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        if model.content.showsVerses {
                            ViewThatFits(in: .horizontal) {
                                MarkingSwitches(model: model)
                                Menu("Markings") { MarkingSwitches(model: model) }
                                    .fixedSize()
                            }
                        }
                        Spacer(minLength: 0)
                        Button {
                            markingKeyExpanded.toggle()
                        } label: {
                            HStack(spacing: 4) {
                                Text("Key")
                                Image(systemName: "chevron.down")
                                    .rotationEffect(.degrees(markingKeyExpanded || model.tourStep == .key ? 180 : 0))
                            }
                        }
                        .buttonStyle(.borderless)
                        .disabled(model.tourStep == .key)
                        .accessibilityLabel("Marking key")
                        .accessibilityValue(markingKeyExpanded || model.tourStep == .key ? "Expanded" : "Collapsed")
                        .help("Show or hide the marking key")
                    }
                    if markingKeyExpanded || model.tourStep == .key {
                        key.transition(.opacity)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.bar)
                .tourHighlight(model.tourStep == .key)
                Divider()
            }
            if model.findShown && model.canFind {
                FindBar(model: model)
                Divider()
            }
            if !model.readingMode && model.content == .concordance && model.showsComparison && model.format != .csv {
                IndexBar(model: model)
                Divider()
            }
            if !model.readingMode && model.content == .flashcards && model.showsComparison {
                CardsBar(model: model)
                Divider()
            }
            if let study = model.studiedWord, model.showsComparison {
                StudyBar(model: model, study: study)
                Divider()
            }
            MessagesView(model: model)
            if !model.readingMode && model.needsPhraseGuidance {
                PhraseGuidance(model: model)
                Divider()
            }
            PreviewPane(model: model)
                .tourHighlight(model.tourStep == .preview)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: markingKeyExpanded)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // The usual summary is in the window's subtitle; the bar shows work in progress, errors and notices.
            VStack(spacing: 0) {
                if let notice = model.exportNotice { ExportNotice(model: model, message: notice) }
                if model.showsStatusBar { StatusBar(model: model) }
            }
        }
    }
}

/// Quick switches for each kind of marking, above the preview, so the effect shows as you flip them. The
/// same settings as the Compare and Style tabs, where each one's details are.
struct MarkingSwitches: View {
    @Bindable var model: AppModel

    var body: some View {
        HStack(spacing: 4) {
            Toggle(isOn: $model.options.markWords) { Label("Words", systemImage: "number") }
                .help("Word frequency: color and style words by how often they occur")
            Toggle(isOn: $model.markPhrases) { Label("Phrases", systemImage: "text.quote") }
                .help("Shared phrases: mark the runs of words verses share")
            Toggle(isOn: $model.options.marksUniqueSections) { Label("Unique", systemImage: "text.line.first.and.arrowtriangle.forward") }
                .help("Unique verse sections: mark the opening and closing words that set each verse apart")
            listsMenu
        }
        .toggleStyle(.button)
        .labelStyle(.titleOnly)
        .controlSize(.small)
        .fixedSize()
    }

    /// Each word list's highlighting, in a menu since there can be many.
    private var listsMenu: some View {
        let on = model.options.wordLists.filter(\.enabled).count
        return Menu {
            if model.options.wordLists.isEmpty {
                Text("No word lists yet")
            }
            ForEach($model.options.wordLists) { $list in
                Toggle(list.name, isOn: $list.enabled)
            }
            Divider()
            Button("Word List Settings…") { model.requestedSetting = .wordLists }
        } label: {
            Text(on == 0 ? "Lists" : "Lists (\(on))")
        }
        .menuStyle(.button)
        .fixedSize()
        .help("Word lists: turn each list on or off (its color has its own checkbox on the Style tab)")
    }
}

/// A key to the markings in the preview, matching the current settings, so the colors, underlines,
/// markers and references read without a manual. Its parts wrap onto more lines in a narrow window.
struct MarkingKey: View {
    let options: Options
    let content: ExportContent
    var unit = ComparisonUnit.words
    var format = ExportKind.html
    /// A verse of the compared list, to show what a reference looks like ("Psalm 5:1"); nil before comparing.
    var sampleReference: String? = nil
    var comparison: Comparison?
    var customize: (SettingsDestination) -> Void = { _ in }

    /// Whether the comparison found shared phrases, so they're marked alongside (or instead of) words.
    private var phrases: Bool { unit != .words && options.markPhrases }
    /// Whether a word index lists shared phrases (rather than words).
    private var indexListsPhrases: Bool { unit != .words && options.concordanceOfPhrases && !options.concordanceOfWordLists }
    /// The counts the key explains: for a word index, only the kind it lists, when that kind is marked.
    private var showsWords: Bool { content == .concordance ? !indexListsPhrases && !options.concordanceOfWordLists && options.markWords : options.markWords }
    private var showsPhrases: Bool { content == .concordance ? indexListsPhrases && options.markPhrases : phrases }
    /// Whether there's anything to explain: CSV is plain text, and a word index with its kind unmarked is plain.
    var isShown: Bool { format != .csv && (showsWords || showsPhrases || content.showsVerses) }

    /// One count in the key: its label, number, colors and style, and whether its color is on.
    private struct KeyCount {
        let label: String, number: Int, text: NSColor, highlight: NSColor, opacity: Double, on: Bool, style: CountStyle
    }
    private var wordCounts: [KeyCount] {
        [KeyCount(label: "once", number: 1, text: options.blue, highlight: options.highlightOnce, opacity: options.opacity(separate: options.highlightOnceOpacity), on: options.colorOnce, style: options.styleOnce),
         KeyCount(label: "twice", number: 2, text: options.green, highlight: options.highlightTwice, opacity: options.opacity(separate: options.highlightTwiceOpacity), on: options.colorTwice, style: options.styleTwice),
         KeyCount(label: "three times", number: 3, text: options.red, highlight: options.highlightThreeTimes, opacity: options.opacity(separate: options.highlightThreeTimesOpacity), on: options.colorThreeTimes, style: options.styleThreeTimes)]
            .filter { options.marksWordCount($0.number) }
    }
    private var phraseCounts: [KeyCount] {
        let p = options.phraseMarking
        return [KeyCount(label: "twice", number: 2, text: p.twice, highlight: p.highlightTwice, opacity: p.opacity(separate: p.twiceOpacity), on: p.colorTwice, style: p.styleTwice),
                KeyCount(label: "three times", number: 3, text: p.threeTimes, highlight: p.highlightThreeTimes, opacity: p.opacity(separate: p.threeTimesOpacity), on: p.colorThreeTimes, style: p.styleThreeTimes),
                KeyCount(label: "four times", number: 4, text: p.fourTimes, highlight: p.highlightFourTimes, opacity: p.opacity(separate: p.fourTimesOpacity), on: p.colorFourTimes, style: p.styleFourTimes)]
            .filter { p.marksCount($0.number) }
    }

    var body: some View {
        // Each group (a label and its samples) is one part, so a narrow window wraps between groups, never
        // inside one. The disclosure label above already shows the key's symbol.
        FlowLayout(horizontalSpacing: 18, verticalSpacing: 4) {
            if showsWords, let group = keyGroup("Word frequency:", wordCounts, colored: options.useColors, highlight: options.colorStyle == .highlight,
                                                markers: options.countMarkers, phrase: false) {
                Button { customize(.wordLook) } label: { group }
                    .buttonStyle(.plain)
                    .help("See how often words occur across the comparison. Click to customize word frequency.")
            }
            if showsPhrases, let group = keyGroup("Shared phrases:", phraseCounts, colored: options.useColors, highlight: options.phraseMarking.colorStyle == .highlight,
                                                  markers: options.phraseMarking.countMarkers, phrase: true) {
                Button { customize(.phraseLook) } label: { group }
                    .buttonStyle(.plain)
                    .help("Repeated groups of words. Click to customize shared phrases.")
            }
            if content.showsVerses {
                if options.uniqueBeginning.enabled || options.uniqueEnding.enabled {
                    Button { customize(.uniqueLook) } label: {
                        HStack(spacing: 8) {
                            Text("Unique:").foregroundStyle(.secondary)
                            if options.uniqueBeginning.enabled {
                                uniqueSample("opening words", options.uniqueBeginning, markerFirst: false)
                                    .help("The opening words that set a verse apart from the others.")
                            }
                            if options.uniqueEnding.enabled {
                                uniqueSample("closing words", options.effectiveUniqueEnding, markerFirst: true)
                                    .help("The closing words that set a verse apart from the others.")
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Customize unique opening and closing words")
                }
                // With every count's color box unchecked, references are hidden too unless the user keeps them.
                let anyWordColor = options.colorOnce || options.colorTwice || options.colorThreeTimes
                let p = options.phraseMarking, anyPhraseColor = p.colorTwice || p.colorThreeTimes || p.colorFourTimes
                let wordReferences = options.markWords && options.showWordReferences && (anyWordColor || !options.referencesOnlyForColoredWords)
                let phraseReferences = phrases && p.showReferences && (anyPhraseColor || !p.referencesOnlyForColored)
                if wordReferences || phraseReferences {
                    let reference = sampleReference ?? "John 3:16"
                    Button { customize(wordReferences ? .rareWords : .phrases) } label: {
                        HStack(spacing: 3) {
                            Text("Other verses:").foregroundStyle(.secondary).padding(.trailing, 5)
                            if options.referencePlacement == .endOfVerse {
                                Text("verse.")
                                Text("[word: \(reference)]").font(.caption2).foregroundStyle(.secondary).baselineOffset(-3)
                            } else {
                                Text("word")
                                Text("[\(reference)]").font(.caption2).foregroundStyle(.secondary).baselineOffset(-3)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .help(options.referencePlacement == .endOfVerse
                          ? "The other verses each counted word or shared phrase appears in are listed after the verse."
                          : "Counted words and shared phrases list the other verses they appear in.")
                }
                // Lists sharing a color are shown together: "Place Names + Names of People".
                ForEach(listGroups, id: \.index) { group in
                    // Colored text is shown on white, as it is on the page.
                    Button { customize(.listLook) } label: {
                        let list = options.wordLists[group.index]
                        HStack(spacing: 1) {
                            if list.bookends.enabled { Text(list.bookends.opening) }
                            let colored = options.useColors && list.colored
                            Text(group.names)
                                .bold(list.style.bold)
                                .italic(list.style.italic)
                                .underline(list.style.underline, pattern: .dot)
                                .foregroundStyle(!colored ? Color.primary : group.text ? Color(nsColor: group.color) : .black)
                                .padding(.horizontal, 3)
                                .background(!colored ? Color.clear : group.text ? .white : Color(nsColor: group.color), in: RoundedRectangle(cornerRadius: 3))
                            if list.bookends.enabled { Text(list.bookends.closing) }
                            if let upper = list.superscriptText { Text(upper).font(.caption2).baselineOffset(5) }
                            if let lower = list.subscriptText { Text(lower).font(.caption2).baselineOffset(-3) }
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Customize words from \(group.names)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .font(.callout)
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Key to the preview's markings")
    }

    /// Keep shared colors together only when their annotations also match.
    private var listGroups: [(index: Int, names: String, color: NSColor, text: Bool)] {
        struct GroupKey: Hashable {
            let leader: UUID
            let upper: String?
            let lower: String?
            let bookends: WordList.Bookends?
            let colored: Bool
            let style: WordList.Style
        }
        var groups = [(index: Int, names: String, color: NSColor, text: Bool)]()
        var positions = [GroupKey: Int]()
        for (index, list) in options.wordLists.enumerated() where list.enabled && !list.entries.isEmpty {
            guard list.marksWords(useColors: options.useColors) else { continue }
            let key = GroupKey(leader: list.sharesColorWith ?? list.id, upper: list.superscriptText, lower: list.subscriptText,
                               bookends: list.bookends.enabled ? list.bookends : nil, colored: list.colored, style: list.style)
            if let position = positions[key] {
                groups[position].names += " + " + list.name
                continue
            }
            positions[key] = groups.count
            let (color, opacity) = options.highlightColor(ofList: index)
            let text = options.colorsText(ofList: index)
            groups.append((index, list.name, text ? options.textColor(ofList: index) : color.withAlphaComponent(opacity), text))
        }
        return groups
    }

    /// A count whose color is switched off is shown plain when it still has a marker, and left out otherwise.
    /// A unique beginning or ending as it's marked: its styles and color, with its marker.
    private func uniqueSample(_ label: String, _ marking: UniqueMarking, markerFirst: Bool) -> some View {
        let colored = marking.colored && options.useColors
        let highlight = colored && marking.colorStyle == .highlight
        let text: Color = colored && !highlight ? Color(nsColor: marking.color) : highlight ? .black : .primary
        let words = Text(label).bold(marking.bold).italic(marking.italic).underline(marking.underline)
        let shown = marking.shownMarker.map { markerFirst ? "\($0) " : " \($0)" } ?? ""
        return Text(markerFirst ? "\(shown)\(words)" : "\(words)\(shown)")
            .foregroundStyle(text)
            .padding(.horizontal, highlight ? 3 : 0)
            .background(highlight ? Color(nsColor: marking.color) : .clear, in: RoundedRectangle(cornerRadius: 3))
    }

    /// The counts of words or of phrases, each shown in its color (text or highlight) and style, with its
    /// marker; a count whose color is off is shown plain when it still has a marker or a style. Nil when no
    /// count is marked at all, so a bare label doesn't seem to name whatever follows it.
    private func keyGroup(_ title: String, _ counts: [KeyCount], colored: Bool, highlight: Bool, markers: Bool, phrase: Bool) -> AnyView? {
        let mode = phrase ? options.phraseMarking.markerStyle : options.markerStyle
        let shown = counts.filter { (colored && $0.on) || markers || $0.style.displayed != .plain }
        guard !shown.isEmpty else { return nil }
        return AnyView(HStack(spacing: 8) {
            Text(title).foregroundStyle(.secondary)
            ForEach(shown, id: \.number) { count in
                let example = comparison?.markingExample(count: count.number, phrase: phrase)
                VStack(spacing: 1) {
                    sample(count, example: example, markerStyle: mode, position: phrase ? options.phraseMarking.markerPosition : options.markerPosition, color: colored && count.on ? count : nil, highlight: highlight, markers: markers)
                    if example != nil { Text(count.label).font(.caption).foregroundStyle(.secondary) }
                }
                .help("Occurs \(count.label) in the comparison. Click to customize.")
            }
        })
    }

    private func sample(_ count: KeyCount, example: String?, markerStyle: OccurrenceMarker, position: MarkerPosition, color: KeyCount?, highlight: Bool, markers: Bool) -> some View {
        // Highlights are shown as black text on the color, like the preview, whatever the window's appearance.
        let range = Options.highlightOpacityRange
        let swatch = color.map { highlight ? $0.highlight.withAlphaComponent(CGFloat(min(max($0.opacity, range.lowerBound), range.upperBound))) : $0.text }
        let isHighlight = highlight && swatch != nil
        let text: Color = isHighlight ? .black : swatch.map { Color(nsColor: $0) } ?? .primary
        let custom = count.style.displayed.markers
        return HStack(spacing: 1) {
            if custom.bookends.enabled { Text(custom.bookends.opening) }
            Text(example ?? count.label).foregroundStyle(text)
                .bold(count.style.bold).italic(count.style.italic).underline(count.style.underline)
            if custom.bookends.enabled { Text(custom.bookends.closing) }
            if let upper = custom.superscriptText { Text(upper).font(.caption2).baselineOffset(5) }
            if let lower = custom.subscriptText { Text(lower).font(.caption2).baselineOffset(-3) }
            if markers {
                Text(markerStyle.text(for: count.number)).font(.caption2).baselineOffset(position == .superscript ? 5 : -3).foregroundStyle(text)
            }
        }
        .padding(.horizontal, isHighlight ? 3 : 0)
        .background(isHighlight ? swatch.map { Color(nsColor: $0) } ?? .clear : .clear, in: RoundedRectangle(cornerRadius: 3))
    }
}

/// Lays its parts out in rows like words in a paragraph, starting a new row when the next part doesn't fit.
/// Each part keeps its own size; one wider than the row gets a row to itself.
struct FlowLayout: Layout {
    var horizontalSpacing: CGFloat = 8
    var verticalSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + verticalSpacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width.map { min($0, width) } ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for (index, size) in row.items {
                // Parts in a row share a vertical center, as text on one line would.
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + horizontalSpacing
            }
            y += row.height + verticalSpacing
        }
    }

    private struct Row { var items: [(index: Int, size: CGSize)] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    /// Splits the parts into rows no wider than `width`.
    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows = [Row()]
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].items.isEmpty ? size.width : rows[rows.count - 1].width + horizontalSpacing + size.width
            if needed > width && !rows[rows.count - 1].items.isEmpty {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width += (row.items.isEmpty ? 0 : horizontalSpacing) + size.width
            row.height = max(row.height, size.height)
            row.items.append((index, size))
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.items.isEmpty }
    }
}

/// Remains available until dismissed, including when a comparison refreshes the status bar.
private struct ExportNotice: View {
    let model: AppModel
    let message: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .accessibilityHidden(true)
            Text(message)
                .lineLimit(2)
                .truncationMode(.middle)
                .help(message)
            Spacer(minLength: 0)
            Button("Show in Finder", action: model.revealLastExport)
                .fixedSize()
            Button("Dismiss export notification", systemImage: "xmark.circle.fill", action: model.dismissExportNotice)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Dismiss export notification")
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Divider() }
    }
}

/// The app's status along the bottom of the window, where Mac apps report what they're doing.
struct StatusBar: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            if model.busy {
                ProgressView().controlSize(.small)
            } else if !model.error.isEmpty {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            } else if model.status.hasPrefix("Saved ") {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else if model.ready {
                Image(systemName: "checkmark.circle")
                    .foregroundStyle(.secondary)
            }
            Text(model.status).lineLimit(1).truncationMode(.tail).textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

struct MessagesView: View {
    let model: AppModel
    @AppStorage(AppModel.Key.versesShown) private var versesShown = AppDefaults.versesShown

    var body: some View {
        // Errors (such as a verse that doesn't fit on a page) show under the verse list; with the sidebar
        // hidden they show here instead, so they aren't missed.
        if (!versesShown || model.readingMode) && !model.error.isEmpty {
            Label(model.error, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red).textSelection(.enabled).padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.08))
        }
        if let note = model.previewNote {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(note)
            }
            .font(.callout).foregroundStyle(.secondary).padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.06))
        }
        if !model.warnings.isEmpty {
            Label("These verses take more than one page: " + model.warnings.joined(separator: ", ") + ". Spanning pages is allowed, so export is available.", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange).textSelection(.enabled).padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.08))
        }
    }
}

/// Shown above the preview when the verse list has been edited since it was compared (with automatic
/// comparing off): the preview still shows the last comparison until the list is compared again.
struct ListChangedBar: View {
    @Bindable var model: AppModel
    @AppStorage(AppModel.Key.versesShown) private var versesShown = AppDefaults.versesShown

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.arrow.circlepath").foregroundStyle(.orange)
            Text("Preview shows the last comparison.")
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if !versesShown || model.readingMode {
                Button("Restore", action: model.restoreComparedList)
                    .disabled(!model.canRestoreComparedList)
                    .help("Discard edits and restore the last compared list")
                Button("Compare Now", action: model.compare)
                    .disabled(model.busy)
            }
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.08))
        .help("Compare the list (⌘↩) to update the preview. Turn on “Compare Automatically” in Verse Options to update it as you type.")
    }
}

struct PreviewPane: View {
    @Bindable var model: AppModel
    @AppStorage(AppModel.Key.previewZoom) private var zoom = AppDefaults.previewZoom

    var body: some View {
        if model.comparison == nil && model.busy {
            // Loading the Bible, or the first compare (such as the saved list at launch).
            ProgressView(model.status.isEmpty ? "Loading…" : model.status)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.comparison == nil || model.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || (!model.showsComparison && !model.error.isEmpty && !model.busy) {
            StartComparison(model: model)
        } else if model.needsCardGuidance {
            EmptyCards(model: model)
        } else if model.input != model.comparedInput && !model.showsComparison {
            // Comparing the edited list automatically (otherwise the last comparison stays on screen).
            ProgressView("Comparing the updated verse list…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // Each preview carries out Go to Verse, Back and Find, and reports how a search went.
            let request = model.previewRequest
            let report: (String) -> Void = { [model] status in Task { @MainActor in model.findStatus = status } }
            // Clicking a word shows how often the list uses it and where.
            let study: (String, Int?) -> Void = { [model] word, verse in model.study(word, inVerse: verse) }
            // In a word index, a clicked reference opens its verse among the verses.
            let openVerse: ((Int) -> Void)? = model.content == .concordance ? { [model] index in model.openVerseFromIndex(index) } : nil
            switch model.format {
            // PNG and SVG images are drawn from the same pages, so they're previewed as them.
            case .pdf, .png, .svg: PDFPreview(data: model.pdfData, content: model.content.rawValue, zoom: zoom, cardGrid: model.content == .flashcards, anchors: model.pdfAnchors, request: request, report: report, study: study)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The CSV concordance is previewed as its text.
            case .rtf, .csv: RichPreview(text: model.richText, zoom: zoom, request: request, report: report, study: study, openVerse: openVerse)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .anki: CardPreview(model: model)
            // HTML is shown as styled text with the page's words, colors and size (exported files are the
            // HTML itself). The app has no network permission, which WebKit needs to draw in the sandbox.
            case .html: RichPreview(text: model.htmlStyled, zoom: zoom, request: request, report: report, study: study, openVerse: openVerse)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

struct WordStudySheet: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var word = ""
    @State private var reference = ""
    @State private var error: String?
    @FocusState private var focused: Bool
    @AccessibilityFocusState private var errorFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Study a Word").font(.headline)
            Form {
                TextField("Word", text: $word).focused($focused)
                TextField("Verse (optional)", text: $reference, prompt: Text("John 3:16"))
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .accessibilityFocused($errorFocused)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Study") {
                    error = model.studyEnteredWord(word, reference: reference)
                    if error == nil { dismiss() }
                    else { errorFocused = true }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(word.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 390)
        .onAppear { focused = true }
    }
}

/// A word in the preview: how many times the list uses it and the verses it's in, each a link
/// to that verse, with a button to find it through the preview. Esc or the close button hides it.
struct StudyBar: View {
    @AccessibilityFocusState private var summaryFocused: Bool
    @Bindable var model: AppModel
    let study: WordStudy
    /// More verses than this are summarized, so a common word doesn't fill the window.
    private static let listed = 30

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "character.magnify").foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(subject) is used \(times(study.count)) in \(verses(study.verses.count)) of the \(model.comparison?.verses.count ?? 0) compared")
                    .fontWeight(.medium)
                    .textSelection(.enabled)
                    .accessibilityFocused($summaryFocused)
                    .onChange(of: study.id, initial: true) { _, _ in summaryFocused = true }
                if let meaning {
                    Text(meaning)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .textSelection(.enabled)
                        .help(meaning)
                }
                FlowLayout(horizontalSpacing: 10, verticalSpacing: 2) {
                    ForEach(study.verses.prefix(Self.listed), id: \.index) { verse in
                        if verse.index == study.clickedIn {
                            Text(verse.reference).foregroundStyle(.secondary)
                                .help("The verse you clicked in")
                        } else if model.canGoToVerse && (model.comparison?.shown.contains(verse.index) ?? false) {
                            Button(verse.reference) { model.goToVerse(verse.index) }
                                .buttonStyle(.link)
                                .help("Go to \(verse.reference) in the preview")
                        } else {
                            Text(verse.reference)
                        }
                    }
                    if study.verses.count > Self.listed {
                        Text("and \(study.verses.count - Self.listed) more").foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing) {
                Button("Show Occurrences") { model.findStudiedWord() }
                    .disabled(!model.canFind)
                    .help("Step through occurrences in the preview (⌘G for the next)")
                Button("Search Bible") { model.searchBible(for: study.word) }
                // Word lists, verse by verse: where the context changes what a word means, unmark a list's
                // word here, or mark a word as a list's here only.
                if let listed = model.listWord(in: study) {
                    switch listed.state {
                    case .listed(let list):
                        Button("Unmark in This Verse") { model.setExcludedFromLists(listed, true) }
                            .help("“\(study.word)” here isn’t what the \(list) list means: leave it unmarked by the word lists in \(listed.reference) (and out of the word index and Word lists cards there)")
                    case .added(let list):
                        Button("Unmark in This Verse") { model.setAddedToList(listed, nil) }
                            .help("“\(study.word)” is marked as the \(list) list’s in \(listed.reference) by hand. Drop that mark.")
                    case .excluded:
                        Button("Mark in This Verse") { model.setExcludedFromLists(listed, false) }
                            .help("“\(study.word)” is left unmarked by the word lists in \(listed.reference). Mark it there again.")
                    case .unmarked:
                        Menu("Mark as List Word Here") {
                            ForEach(model.markableLists) { list in
                                Button(list.name) { model.setAddedToList(listed, list.id) }
                            }
                        }
                        .fixedSize()
                        .help("Mark “\(study.word)” as a word list’s in \(listed.reference) only, where the context makes it one (and count it there in the word index and Word lists cards)")
                    }
                }
            }
            Button { model.studiedWord = nil } label: { Label("Close", systemImage: "xmark.circle.fill") }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close word study")
                .help("Close (Esc)")
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.accentColor.opacity(0.06))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("About the word \(study.word)")
    }

    /// The word, saying what's counted when it's more than this spelling.
    private var subject: String {
        if StrongsIndex.isNumber(study.key) { return "“\(study.word)” (Strong’s \(StrongsIndex.display(study.key)), in any English word for it)" }
        if model.comparison?.matching == .forms { return "“\(study.word)” (in any of its forms)" }
        return "“\(study.word)”"
    }

    /// For a Strong's number, what Strong's dictionary says it means: "ἀγάπη (agápē): love, i.e. …".
    private var meaning: String? {
        guard StrongsIndex.isNumber(study.key), let lexicon = StrongsLexicon.shared else { return nil }
        let entries = lexicon.entries(forKey: study.key)
        guard !entries.isEmpty else { return nil }
        return entries.map { entry in
            let word = entry.transliteration.isEmpty ? entry.lemma : "\(entry.lemma) (\(entry.transliteration))"
            return entry.definition.isEmpty ? word : "\(word): \(entry.definition)"
        }.joined(separator: " · ")
    }

    private func times(_ count: Int) -> String { count == 1 ? "once" : count == 2 ? "twice" : "\(count) times" }
    private func verses(_ count: Int) -> String { count == 1 ? "1 verse" : "\(count) verses" }
}

/// Above the word index: a filter that narrows it (the export too) and the letters, to jump to each
/// section. In the HTML and RTF previews a reference opens its verse.
struct IndexBar: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField(model.options.indexEntries == .phrases ? "Show phrases containing…" : "Show words containing…", text: $model.options.concordanceFilter)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 260)
                    .help("Lists only the entries containing this, in the preview and in what you export or print. Clear it to list them all.")
                if !model.options.concordanceFilter.isEmpty {
                    Button("Clear") { model.options.concordanceFilter = "" }
                }
                Spacer(minLength: 8)
            }
            // The letters with entries; each scrolls the index to its section.
            if model.indexIsClickable && model.indexSections.count > 1 {
                FlowLayout(horizontalSpacing: 2, verticalSpacing: 2) {
                    ForEach(Array(model.indexSections.enumerated()), id: \.offset) { number, title in
                        Button(title) { model.goToIndexSection(number) }
                            .buttonStyle(.borderless)
                            .font(.callout.monospaced())
                            .frame(minWidth: 16)
                            .help("Go to \(title)")
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Index letters")
            }
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

/// Above the flash card preview: what's on each side and which words or phrases get cards, so the card
/// setup shows where the cards are. Clicking it opens the Flash cards settings (Output tab).
struct CardsBar: View {
    @Bindable var model: AppModel

    var body: some View {
        Button { model.requestedSetting = .flashcards } label: {
            HStack(spacing: 8) {
                Image(systemName: "rectangle.on.rectangle.angled").foregroundStyle(.secondary)
                // Dropped part by part, rather than cut off, when the window is narrow.
                ViewThatFits(in: .horizontal) {
                    Text(model.options.cardsSummary(full: true)).fixedSize()
                    Text(model.options.cardsSummary(full: false)).fixedSize()
                    Text("Flash cards").fixedSize()
                }
                Spacer(minLength: 8)
                Text("Card Settings…").foregroundStyle(Color.accentColor).fixedSize()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .help("The cards' sides and which words or phrases get cards. Click to change them in the Flash cards settings.")
        .accessibilityLabel("Flash card settings: \(model.options.cardsSummary(full: true))")
    }
}

/// Searches the preview's text: Return (or ⌘G) finds the next match, ⇧⌘G the previous, Esc closes.
struct FindBar: View {
    @Bindable var model: AppModel
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Find in preview", text: $model.findText)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit { model.findNext() }
                .onChange(of: model.findText) { model.findStatus = "" }
                .frame(maxWidth: 280)
            Button { model.findNext(backwards: true) } label: { Label("Previous match", systemImage: "chevron.left") }
                .labelStyle(.iconOnly)
                .help("Previous match (⇧⌘G)")
            Button { model.findNext() } label: { Label("Next match", systemImage: "chevron.right") }
                .labelStyle(.iconOnly)
                .help("Next match (⌘G)")
            Text(model.findStatus).foregroundStyle(.secondary).monospacedDigit()
            Spacer(minLength: 0)
            Button("Done") { model.findShown = false }
                .keyboardShortcut(.cancelAction)
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .onAppear { focused = true }
        .onChange(of: model.findFocusRequests) { focused = true }
    }
}

/// Go to Verse (⌘L): the compared verses, filtered as you type; Return or a double-click jumps to one.
struct GoToVerseSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var filter = ""
    @State private var selection: Int?

    private var verses: [(index: Int, reference: String)] { model.shownVerses(matching: filter) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Go to Verse").font(.headline)
            TextField("Filter, e.g. John 3", text: $filter)
                .textFieldStyle(.roundedBorder)
                .onSubmit { go(selection ?? verses.first?.index) }
            List(verses, id: \.index, selection: $selection) { verse in
                Text(verse.reference)
            }
            .contextMenu(forSelectionType: Int.self, menu: { _ in }, primaryAction: { go($0.first) })
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Go") { go(selection ?? verses.first?.index) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(verses.isEmpty)
            }
        }
        .padding()
        .frame(width: 340, height: 420)
    }

    private func go(_ index: Int?) {
        guard let index else { return }
        dismiss()
        model.goToVerse(index)
    }
}

struct CardPreview: View {
    @Bindable var model: AppModel
    @State private var shownSides = ShownSides.both

    private enum ShownSides: String, CaseIterable, Identifiable {
        case front = "Front"
        case back = "Back"
        case both = "Both"

        var id: Self { self }
    }

    var body: some View {
        if let docs = model.cardDocuments(), !docs.comparison.verses.isEmpty {
            if docs.flashcards.isEmpty {
                if model.ready {
                    EmptyCards(model: model)
                } else {
                    ProgressView("Preparing flash cards…")
                }
            } else {
                // Every card at once, a card to a row with its front and back side by side (like the PDF
                // cards' preview), so a deck is looked through by scrolling. Rows are made as they scroll
                // into view, so long decks stay quick.
                let cards = docs.flashcards
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text(cards.count == 1 ? "1 card" : "\(cards.count) cards")
                                    .font(.headline)
                                Spacer()
                                Picker("Previewed sides", selection: $shownSides) {
                                    ForEach(ShownSides.allCases) { Text($0.rawValue).tag($0) }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .fixedSize()
                            }
                            LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                                ForEach(cards.indices, id: \.self) { number in
                                    cell(docs, cards[number], number: number)
                                        .id(number)
                                }
                            }
                        }
                        .padding(16)
                    }
                    .onAppear { if model.cardIndex > 0 { proxy.scrollTo(min(model.cardIndex, cards.count - 1), anchor: .top) } }
                    // Go to Verse picks the verse's card.
                    .onChange(of: model.cardIndex) { _, card in
                        withAnimation { proxy.scrollTo(min(card, cards.count - 1), anchor: .top) }
                    }
                }
            }
        }
    }

    /// Both sides: a card to a row. One side: as many cards to a row as fit.
    private var columns: [GridItem] {
        shownSides == .both ? [GridItem(.flexible(), alignment: .top)] : [GridItem(.adaptive(minimum: 240), spacing: 12, alignment: .top)]
    }

    /// One card: its number, and the sides shown.
    @ViewBuilder private func cell(_ docs: Documents, _ flashcard: Documents.Flashcard, number: Int) -> some View {
        let front = { docs.attributed(docs.card(model.options.cardFrontContent, flashcard: flashcard, numbered: true), size: model.options.ankiFrontSize) }
        let back = { docs.attributed(docs.cardBack(flashcard), size: model.options.ankiBackSize) }
        let title = "Card \(number + 1)"
        switch shownSides {
        case .front: CardSidePreview(title: "\(title) · Front", text: front(), height: 150)
        case .back: CardSidePreview(title: "\(title) · Back", text: back(), height: 150)
        case .both:
            HStack(alignment: .top, spacing: 12) {
                CardSidePreview(title: "\(title) · Front", text: front(), height: 150)
                CardSidePreview(title: "Back", text: back(), height: 150)
            }
        }
    }
}

struct CardSidePreview: View {
    let title: String
    let text: NSAttributedString
    /// A fixed height (in the grid of cards, where long sides scroll inside); nil grows to fit at least 190.
    var height: CGFloat? = nil
    @AppStorage(AppModel.Key.previewZoom) private var zoom = AppDefaults.previewZoom

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(.regularMaterial, in: UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 8))
            RichPreview(text: text, zoom: zoom)
                .frame(minWidth: 220, minHeight: height ?? 190, maxHeight: height)
        }
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(.separator.opacity(0.75), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.09), radius: 5, y: 2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Options {
    /// "Front: Rare words · Back: Verse reference · Cards for words used once or twice"; without `full`, only
    /// the sides.
    func cardsSummary(full: Bool) -> String {
        let sides = "Front: \(cardFrontContent.rawValue) · Back: \(cardBackContent.rawValue)"
        guard full, let which = cardsFor else { return sides }
        return "\(sides) · \(which)"
    }

    /// Which words or phrases get cards, when a side makes one card per word or phrase; nil for verse cards.
    var cardsFor: String? {
        let focus = cardFocus
        if focus.showsWords {
            let counts = CardWordCounts.choices.filter { cardWordCounts.contains($0.count) }.map(\.label)
            return counts.isEmpty ? "No word counts chosen" : "Cards for words used \(counts.formatted(.list(type: .or)))"
        }
        if focus.showsPhrases {
            let counts = CardPhraseCounts.choices.filter { cardPhraseCounts.contains($0.count) }.map(\.label)
            return counts.isEmpty ? "No phrase counts chosen" : "Cards for phrases used \(counts.formatted(.list(type: .or)))"
        }
        if focus.showsListWords {
            return usedListsName.map { "Cards for \($0)" } ?? "No word lists on"
        }
        return nil
    }
}
