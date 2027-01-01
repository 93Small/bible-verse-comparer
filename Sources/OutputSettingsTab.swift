import SwiftUI
import AppKit

/// The Output tab: the file's format, verse numbers, flash cards and page design.
extension SettingsInspector {
    /// The file: its format, page and font, and the flash cards' sides.
    @ViewBuilder var outputTab: some View {
        // What's being made, with one-click starting points for common jobs.
        ExportConfigurationSummary(model: model)
        // Making cards, their sides come first: they're what you came to this tab for.
        if makingCards {
            Divider()
            SettingsSection("Flash cards", summary: flashcardSummary, isExpanded: $flashcardsOpen) {
                FlashcardSettingsView(model: model, phrases: phrases)
            }
            .settingsAnchor(.flashcards, highlighted: highlighted)
        }
        Divider()
        SettingsSection(formatTitle, summary: formatSummary, isExpanded: $formatOpen) { formatSection }
            .settingsAnchor(.format, highlighted: highlighted)
        Divider()
        SettingsSection("References & Numbering", summary: referenceSummary, isExpanded: $verseLabelsOpen) { verseLabelsSection }
            .settingsAnchor(.verseLabels, highlighted: highlighted)
        if model.format.isPaged {
            Divider()
            SettingsSection("Page design", summary: pageDesignSummary, isExpanded: $pageDesignOpen) {
                VStack(alignment: .leading, spacing: 7) {
                    if model.format == .pdf {
                        backgroundControls
                    } else {
                        let hasBackground = model.format == .png ? $model.options.pngBackground : $model.options.svgBackground
                        Picker("Background", selection: hasBackground) {
                            Text("Transparent").tag(false)
                            Text("Image").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .fixedSize()
                        .help("Transparent leaves nothing behind the text, to place it over your own picture. Image puts a background image behind it, the same one the PDF and the other page format use\(model.format == .svg ? " (a PDF image is embedded as a 300 pixels per inch picture; SVG images stay sharp)" : "").")
                        if hasBackground.wrappedValue {
                            backgroundControls
                        } else {
                            Label("Nothing behind the text.", systemImage: "checkerboard.rectangle")
                                .font(.caption).foregroundStyle(.secondary)
                                .help("Place the text over whatever you like. A text outline (an advanced setting) keeps it readable on busy pictures.")
                        }
                    }
                    // Advanced, but kept in view while an outline is on.
                    if showsAdvanced || model.options.textOutline || model.options.backTextOutline {
                        textOutlineControls
                    }
                }
            }
            .settingsAnchor(.pageDesign, highlighted: highlighted)
        }
    }

    /// "PDF format", "PDF flash card format", "HTML concordance format"…
    var formatTitle: String {
        switch model.content {
        case .verses: "\(model.format.rawValue) format"
        case .flashcards: "\(model.format.rawValue) flash card format"
        case .concordance: "\(model.format.rawValue) word index format"
        }
    }

    private var pageDesignSummary: String {
        let usesImage = model.format == .pdf || model.options.pageImagesHaveBackground(model.format)
        if usesImage && model.options.backgroundImage != nil { return String(localized: "Background image") }
        return model.format == .pdf ? String(localized: "Plain page") : String(localized: "Transparent")
    }

    private var referenceSummary: String {
        var labels = [String(localized: model.options.bookNameDisplay.displayName)]
        if verses && model.options.numberVerses { labels.append(String(localized: "Numbered")) }
        if model.options.includeNotes { labels.append(String(localized: "Notes")) }
        return labels.joined(separator: " · ")
    }

    var formatSummary: String {
        var parts = model.format == .anki ? [model.filename, model.format.rawValue] : [model.format.rawValue]
        if model.format.isPaged { parts.append(model.options.usesCustomPage ? "Custom page" : "Letter") }
        if model.format.isPageImages { parts.append(model.options.pageImagesHaveBackground(model.format) ? "background" : "transparent") }
        return parts.joined(separator: " · ")
    }

    var flashcardSummary: String {
        "Front: \(model.options.cardFrontContent.rawValue) · Back: \(model.options.cardBackContent.rawValue)"
    }

    /// What a CSV word index holds, for what the index lists.
    private var csvCaption: String {
        switch model.options.indexEntries {
        case .words: "A spreadsheet of every word, its count and its verses, for Excel or Numbers."
        case .phrases: "A spreadsheet of the phrases, their counts and their verses, for Excel or Numbers."
        case .wordLists: "A spreadsheet of the word list's words, their counts and their verses, for Excel or Numbers."
        }
    }

    @ViewBuilder var formatSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            switch model.format {
            case .html: sizeControl("Text size", value: $model.options.htmlSize)
            case .csv: Text(csvCaption)
                .font(.caption).foregroundStyle(.secondary)
            case .pdf, .png, .svg:
                if model.format == .png {
                    Text("A folder of 300 ppi PNG images, one per \(makingCards ? "card side" : "page"), laid out like the PDF.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .help("For GIMP, Photoshop, Canva and other image tools. Transparent, or with a background image (Page design → Background).")
                } else if model.format == .svg {
                    Text("A folder of SVG drawings, one per \(makingCards ? "card side" : "page"), laid out like the PDF.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .help("For GIMP, Photoshop, Canva, Illustrator and browsers. The letters are drawn as shapes, so they stay sharp at any size and need no fonts, but can't be edited as text. Transparent, or with a background image (Page design → Background).")
                }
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
                // What the index lists. Choosing phrases finds them for the index even when the Compare tab
                // doesn't mark them, as flash-card phrase sides do.
                Picker("Index entries", selection: $model.options.indexEntries) {
                    Text("Words").tag(Options.IndexEntries.words)
                    Text("Shared phrases").tag(Options.IndexEntries.phrases)
                    Text("Word lists").tag(Options.IndexEntries.wordLists)
                }
                .pickerStyle(.menu)
                .fixedSize()
                .help("Words: every word with its count and verses. Shared phrases: each verse's longest shared runs, with their counts and verses. Word lists: the words of the lists that are on (Compare tab, except Style Only ones) found in the verses, as one index, with their counts and verses.")
                if model.options.concordanceOfWordLists {
                    // Which lists the index lists is chosen with the lists themselves, on the Compare tab.
                    ListUseSummary(label: "Word lists", names: model.options.usedLists.map(\.name), empty: "none chosen") {
                        model.requestedSetting = .wordLists
                    }
                }
                // What counts as one entry: a spelling, every form of a word, or a Strong's number. The same
                // setting as the Compare tab → Compare:.
                VStack(alignment: .leading, spacing: 2) {
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            Text("Compare:").fixedSize()
                            wordMatchingPicker.fixedSize()
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Compare:")
                            wordMatchingPicker
                        }
                    }
                    wordMatchingCaption
                }
                if model.options.concordanceOfPhrases {
                    // The same setting as Compare → Shared phrases.
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Shortest phrase: \(model.longestPhraseMinimum) words").monospacedDigit()
                        Slider(value: Binding(get: { Double(model.longestPhraseMinimum) }, set: { model.longestPhraseMinimum = Int($0.rounded()) }),
                               in: Double(ComparisonUnit.phraseLengths.lowerBound)...Double(ComparisonUnit.phraseLengths.upperBound))
                            .accessibilityLabel("Shortest phrase")
                            .accessibilityValue("\(model.longestPhraseMinimum) words")
                    }
                    .help("The shortest shared phrase the index lists. The same setting as Compare → Shared phrases.")
                }
            }
            if verses {
                Toggle(isOn: $model.options.titlePage) {
                    Label(makingCards ? "Title card with a key" : "Title page with a key", systemImage: "list.bullet.below.rectangle")
                }
                    .help(makingCards
                          ? "Adds a first card: the title and the verses covered on the front, and a key to the colors, underlines and references on the back."
                          : "Starts with a page of its own: the title, the verses covered, and a key to the colors, underlines and references. The verses begin on the next page.")
                if model.options.titlePage {
                    TextField("Title", text: $model.options.title, prompt: Text(Options.defaultTitle))
                        .padding(.leading, 20)
                        .help("The title at the top of the \(makingCards ? "title card" : "title page").")
                }
            }
            if model.format.isPaged {
                PDFFontPicker(font: $model.options.pdfFont, loaded: Array(Set(model.loadedFonts.flatMap(\.families))).sorted())
                Text(model.sampleReference ?? "John 3:16")
                    .font(.custom(model.options.pdfFont, fixedSize: min(32, max(10, makingCards ? model.options.pdfFrontSize : model.options.pdfSize))))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                if model.options.pdfFont != Options.defaultPDFFont {
                    Button("Reset Font") { model.options.pdfFont = Options.defaultPDFFont }
                        .controlSize(.small)
                }
                // On a row of their own, so the sidebar's width never cuts them short.
                HStack {
                    Button("Load Font…") { model.chooseFonts() }
                        .help("Use a font file (.ttf, .otf or .ttc) that isn't installed on this Mac. It's copied into the app and works only here, for PDF, PNG and SVG pages.")
                    if !model.loadedFonts.isEmpty {
                        Menu("Remove") {
                            ForEach(model.loadedFonts) { font in
                                Button("\(font.fileName) (\(font.families.joined(separator: ", ")))") { model.removeFont(font) }
                            }
                        }
                        .fixedSize()
                        .help("Deletes a loaded font file from the app. Pages using it go back to Times New Roman.")
                    }
                }
                .controlSize(.small)
                .padding(.leading, 36)
                Picker("Page size", selection: customPageBinding) {
                    Text("Letter").tag(false)
                    Text("Custom").tag(true)
                }
                .fixedSize()
                if model.options.usesCustomPage {
                    HStack {
                        TextField("Width", value: $model.options.width, format: .number).frame(width: 55)
                        Text("×")
                        TextField("Height", value: $model.options.height, format: .number).frame(width: 55)
                        Text("inches")
                    }
                }
                // A concordance is always one running list; flash cards are always one card per page.
                if model.content == .verses && showsAdvanced {
                    Toggle("Let long verses continue onto the next page", isOn: $model.options.allowBreaks)
                }
            }
        }
    }

    private var customPageBinding: Binding<Bool> {
        makingCards ? $model.options.flashcardCustomPage : $model.options.customPage
    }

    /// Verse numbering and how Psalms are named.
    @ViewBuilder var verseLabelsSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            if verses {
                Toggle("Number verses and cards (1. 2. 3.)", isOn: $model.options.numberVerses)
                    .help("Puts 1., 2., 3. before each verse in the order of your list, and before each flash card's front.")
                if model.options.numberVerses && (showsAdvanced || model.options.boldNumbers) {
                    Toggle("Bold numbers", isOn: $model.options.boldNumbers).padding(.leading, 20)
                }
            }
            HStack(spacing: 6) {
                Toggle("Show verse notes", isOn: $model.options.includeNotes)
                    .help("Shows your notes in gray under their verses, and on the backs of their flash cards.")
                Button("Edit…") { model.showingNotes = true }
                    .controlSize(.small)
                    .disabled(model.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if showsAdvanced {
            Toggle("Use singular “Psalm” in references", isOn: $model.options.singularPsalm)
                .help("Uses the singular “Psalm” in verse references and cross-references.")
            Picker("Book name style", selection: $model.options.bookNameDisplay) {
                ForEach(BookNameDisplay.allCases) { Text($0.displayName).tag($0) }
            }
            .help("Controls book names in verse references and cross-references throughout every export format.")
            if model.options.bookNameDisplay == .maximum {
                LabeledContent("Maximum letters per book name") {
                    HStack(spacing: 6) {
                        TextField("Maximum letters per book name", value: $model.options.bookNameMaxLetters, format: .number)
                            .frame(width: 46)
                            .multilineTextAlignment(.trailing)
                        Stepper("Maximum letters per book name", value: $model.options.bookNameMaxLetters, in: 1...30)
                            .labelsHidden()
                    }
                }
                .help("Limits letters in the book name. A leading number, as in “1 Corinthians,” is preserved.")
            }
            }
            Button("Reset References & Numbering") {
                let defaults = Options()
                var options = model.options
                if verses {
                    options.numberVerses = defaults.numberVerses
                    options.boldNumbers = defaults.boldNumbers
                }
                options.includeNotes = defaults.includeNotes
                options.singularPsalm = defaults.singularPsalm
                options.bookNameDisplay = defaults.bookNameDisplay
                options.bookNameMaxLetters = defaults.bookNameMaxLetters
                model.options = options
            }
            .controlSize(.small)
        }
    }

    /// PDF background images: one for every page, or with flash cards optionally a separate image for
    /// the backs, plus how the images are sized (shared by both sides).
    @ViewBuilder var backgroundControls: some View {
        let flashcards = model.content == .flashcards
        backgroundRow(flashcards ? (model.options.sameBackgroundBothSides ? "Background (both sides)" : "Front background") : "Background image", back: false)
        if flashcards {
            Toggle("Same background image on both sides", isOn: $model.options.sameBackgroundBothSides)
            if !model.options.sameBackgroundBothSides {
                backgroundRow("Back background", back: true)
            }
        }
        if model.options.backgroundImage != nil || (flashcards && !model.options.sameBackgroundBothSides && model.options.backBackgroundImage != nil) {
            Picker("Background image sizing", selection: $model.options.backgroundFit) {
                ForEach(BackgroundFit.allCases) { Text($0.rawValue).tag($0) }
            }
            .fixedSize()
            .help("Actual size: the image's real size. Scale to fit: as large as possible while showing the whole image. Fit width / Fit height: the page's width or height. Always centered.")
            Text(Self.fitDescription(model.options.backgroundFit))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        // PDF, PNG and SVG pages share one choice of image; PNG and SVG can each still leave it out.
        Label("Shared by PDF, PNG and SVG.", systemImage: "doc.on.doc")
            .font(.caption).foregroundStyle(.secondary)
            .help("One background image for all page formats: the PDF always uses it, and PNG and SVG do with Background set to Image.")
    }

    /// The settings of one side's outline, by key path, so the front's and the back's share their controls.
    struct OutlineKeys: Sendable {
        let enabled: WritableKeyPath<Options, Bool> & Sendable
        let transparency: WritableKeyPath<Options, Double> & Sendable, thickness: WritableKeyPath<Options, Double> & Sendable
        let softness: WritableKeyPath<Options, Double> & Sendable, resolution: WritableKeyPath<Options, Double> & Sendable
        let colorMode: WritableKeyPath<Options, OutlineColorMode> & Sendable, color: WritableKeyPath<Options, NSColor> & Sendable
        static let front = OutlineKeys(enabled: \.textOutline, transparency: \.outlineTransparency, thickness: \.outlineThickness,
                                       softness: \.outlineSoftness, resolution: \.outlineSoftnessResolution, colorMode: \.outlineColorMode, color: \.outlineColor)
        static let back = OutlineKeys(enabled: \.backTextOutline, transparency: \.backOutlineTransparency, thickness: \.backOutlineThickness,
                                      softness: \.backOutlineSoftness, resolution: \.backOutlineSoftnessResolution, colorMode: \.backOutlineColorMode, color: \.backOutlineColor)
    }

    /// An outline of color around the PDF text, to keep it readable over background images. Flash cards
    /// can give their backs a different outline, or none.
    @ViewBuilder var textOutlineControls: some View {
        let cards = model.options.flashcards
        if cards && !model.options.sameOutlineBothSides {
            outlineControls(.front, title: "Outline front text", side: "front")
            outlineControls(.back, title: "Outline back text", side: "back")
        } else {
            outlineControls(.front, title: cards ? "Outline text (both sides)" : "Outline text", side: nil)
        }
        if cards {
            Toggle("Same outline on both sides", isOn: Binding(
                get: { model.options.sameOutlineBothSides },
                set: { same in
                    // The back's own outline starts as the front's, so nothing changes until it's edited.
                    if same { model.options.sameOutlineBothSides = true } else { model.options.separateBackOutline() }
                }))
                .help("Off: the backs of the cards get their own outline settings, or none at all.")
        }
    }

    /// One side's outline: its switch and, when on, its color, transparency, thickness and softness.
    @ViewBuilder func outlineControls(_ keys: OutlineKeys, title: String, side: String?) -> some View {
        let options = $model.options
        Toggle(title, isOn: options[dynamicMember: keys.enabled])
        if model.options[keyPath: keys.enabled] {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Picker("Outline color", selection: options[dynamicMember: keys.colorMode]) {
                        ForEach(OutlineColorMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .fixedSize()
                    .help("Custom color: one color for every outline. Contrast with text: black or white, whichever stands out most against each text color, so dark text gets a light outline and light text a dark one.")
                    if model.options[keyPath: keys.colorMode] == .custom {
                        ColorPicker("Outline color", selection: model.colorBinding(keys.color), supportsOpacity: false)
                            .labelsHidden()
                            .help("The outline's color, around each letter. Use Transparency to make it fainter.")
                    }
                }
                let transparency = model.options[keyPath: keys.transparency]
                let thickness = model.options[keyPath: keys.thickness], softness = model.options[keyPath: keys.softness]
                outlineSlider("Transparency", value: options[dynamicMember: keys.transparency], in: 0...1,
                              label: "\(Int((transparency * 100).rounded()))%",
                              help: "0% is a solid outline; 100% makes it invisible.", side: side)
                outlineSlider("Thickness", value: options[dynamicMember: keys.thickness], in: Options.outlineThicknessRange,
                              label: thickness == 0 ? "Thin" : String(format: "+%.1f pt", thickness),
                              help: "How thick the outline around each letter is. At 0 it's thin; raise it to put more of the color behind the text.", side: side)
                outlineSlider("Softness", value: options[dynamicMember: keys.softness], in: Options.outlineSoftnessRange,
                              label: softness == 0 ? "Sharp" : String(format: "%.1f pt", softness),
                              help: "How soft the outline's outer edge is: 0 is a crisp edge; higher values blur it into the background.", side: side)
                if softness > 0 {
                    let rings = SoftnessRings.count(CGFloat(softness), resolution: CGFloat(model.options[keyPath: keys.resolution]))
                    outlineSlider("Softness resolution", value: options[dynamicMember: keys.resolution], in: Options.outlineSoftnessResolutionRange,
                                  label: "\(rings) rings",
                                  help: "How many rings of fading color make up the soft edge (they follow each letter's shape). More is smoother up close but slower to make; fewer is quicker, and faint ring edges may show. The ring count grows with Softness, up to \(SoftnessRings.maximum).", side: side)
                }
            }
            .padding(.leading, side == nil ? 0 : 20)
        }
    }

    func outlineSlider(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, label: String, help: String, side: String? = nil) -> some View {
        HStack {
            Text(title).frame(width: 90, alignment: .leading)
            // The preview is redrawn once the slider is let go, not at every step.
            Slider(value: value, in: range) { model.adjusting = $0 }.frame(minWidth: 80, maxWidth: 180)
            Text(label).monospacedDigit().foregroundStyle(.secondary).frame(width: 60, alignment: .leading)
        }
        .help(help)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(side.map { "\($0.capitalized) outline \(title.lowercased())" } ?? "Outline \(title.lowercased())")
        .accessibilityValue(label)
    }

    static func fitDescription(_ fit: BackgroundFit) -> String {
        switch fit {
        case .actualSize: "Centered at its real size; a large image is cropped by the page edges."
        case .scaleToFit: "As large as possible with the whole image showing; proportions kept."
        case .fitWidth: "Spans the page's width; proportions kept, so the top and bottom may be cropped."
        case .fitHeight: "Spans the page's height; proportions kept, so the sides may be cropped."
        }
    }

    func backgroundRow(_ title: String, back: Bool) -> some View {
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

    func sizeControl(_ title: String, value: Binding<Double>) -> some View {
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

/// One-click starting points for common jobs, inside the summary card at the top of the Output tab. The one the settings
/// currently match is shown selected; changing any setting afterwards is fine.
struct QuickSetupView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Start from").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(0..<2, id: \.self) { row in
                    GridRow {
                        ForEach(QuickSetup.all[(row * 2)..<(row * 2 + 2)]) { setup in button(setup) }
                    }
                }
            }
        }
    }

    private func button(_ setup: QuickSetup) -> some View {
        let selected = model.matches(setup)
        return Button { model.applyQuickSetup(setup) } label: {
            Label(setup.name, systemImage: setup.symbol)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(selected ? .accentColor : nil)
        .controlSize(.regular)
        .help("\(setup.detail) Uses the “\(setup.style.name)” preset.")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ExportConfigurationSummary: View {
    @Bindable var model: AppModel

    private var detail: String {
        switch model.content {
        case .verses:
            return "Marked verses as \(model.format.rawValue)"
        case .flashcards:
            return "Front: \(model.options.cardFrontContent.rawValue) · Back: \(model.options.cardBackContent.rawValue)"
        case .concordance:
            switch model.options.indexEntries {
            case .words: return "Word index as \(model.format.rawValue)"
            case .phrases: return "Shared-phrase index as \(model.format.rawValue)"
            case .wordLists: return "\(model.options.usedListsName ?? "Word list") index as \(model.format.rawValue)"
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "doc.text")
                    .foregroundStyle(.tint)
                    .font(.title3)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Making \(model.content.shortName)").font(.headline)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(model.format.rawValue)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
            }
            .accessibilityElement(children: .combine)
            // The Quick setup buttons, inside the card: each sets up a whole job, contents and format included.
            QuickSetupView(model: model)
        }
        .padding(12)
        .background(Color.accentColor.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.accentColor.opacity(0.16), lineWidth: 1)
        }
    }
}
