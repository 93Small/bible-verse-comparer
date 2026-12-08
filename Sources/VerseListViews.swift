import SwiftUI
import AppKit

/// The sidebar: the verse list, how many of its verses to use, comparing, and the Bible in use.
struct VerseListPane: View {
    @Bindable var model: AppModel
    @State private var showingHelp = false
    @AppStorage(AppModel.Key.section("verseOptions")) private var optionsOpen = false
    /// The height of everything in the pane besides the verse box, measured, so the box can take the rest.
    @State private var othersHeight: CGFloat = 290

    var body: some View {
        // The pane scrolls when the window is too short for everything, so the controls below the verse
        // list can't be pushed out of view.
        GeometryReader { geometry in
            let editor = editorHeight(available: geometry.size.height)
            ScrollView(.vertical) {
                content(editorHeight: editor)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { othersHeight = max(0, $0 - editor) }
                    .frame(minHeight: geometry.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// What the folded Options hold when they're not the defaults: "First 10 verses · Automatic".
    private var optionsSummary: String? {
        var parts = [String]()
        if model.limitVerses { parts.append("First \(model.verseLimit) \(model.verseLimit == 1 ? "verse" : "verses")") }
        if model.autoCompare { parts.append("Compares automatically") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The verse box takes the pane's free height, so a long list shows without scrolling; it's never
    /// under six lines (in a short window the pane scrolls instead).
    private func editorHeight(available: CGFloat) -> CGFloat {
        let font = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let lineHeight = NSLayoutManager().defaultLineHeight(for: font)
        return max(6 * lineHeight + 10, (available - othersHeight).rounded(.down))
    }

    private func content(editorHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Verses").font(.title2.bold())
                Spacer()
                Button { showingHelp.toggle() } label: { Image(systemName: "questionmark.circle") }
                    .buttonStyle(.borderless)
                    .help("How to write references")
                    .accessibilityLabel("How to write references")
                    .popover(isPresented: $showingHelp, arrowEdge: .trailing) { ReferenceHelp() }
            }
            Text("One reference or range per line. Your order is kept.").font(.caption).foregroundStyle(.secondary)
            VerseListEditor(text: $model.input)
                .frame(height: editorHeight)
                .help("Type references, or drop text files of references here.")
                .overlay(alignment: .topLeading) {
                    // An example in place of the empty list, as a text field's placeholder would show.
                    if model.input.isEmpty {
                        Text("John 3:16–17\nPs 23\n1 Cor 13:4–7")
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
            ListCheckView(model: model)
            VStack(alignment: .leading, spacing: 4) {
                Button(action: model.compare) {
                    Text("Compare Verses").frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .help("Compare the verse list (⌘↩)")
                .disabled(model.busy)
                if model.comparison != nil && model.input != model.comparedInput {
                    Button(action: model.restoreComparedList) {
                        Label("Go Back to Compared List", systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity)
                    }
                    .disabled(!model.canRestoreComparedList)
                    .help("Put back the verse list as it was last compared, discarding your edits since.")
                }
            }
            // The less used choices, folded under one heading that says what's in effect.
            DisclosureGroup(isExpanded: $optionsOpen) {
                VStack(alignment: .leading, spacing: 6) {
                    VerseLimitControls(model: model)
                    Toggle("Compare automatically", isOn: $model.autoCompare)
                        .help("Compare by itself a moment after you stop editing the list, instead of clicking Compare.")
                }
                .padding(.top, 4)
            } label: {
                HStack(spacing: 6) {
                    Text("Options")
                    if !optionsOpen, let summary = optionsSummary {
                        Text(summary).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
            // Rarely changed, so a small link rather than a button; also File → Choose Bible Folder… (⇧⌘O).
            Button(action: model.chooseBible) {
                Label("Bible: \(model.bibleFolderLabel)", systemImage: "book.closed")
                    .lineLimit(1)
                    .truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .foregroundStyle(.secondary)
            .disabled(model.busy)
            .help(model.bibleFolder.map { "Click to choose a different Bible folder (File → Choose Bible Folder…). Current: \($0.path)" } ?? "Choose the folder containing the Bible-book JSON files.")
            .accessibilityLabel("Choose Bible folder")
            .accessibilityValue(model.bibleFolderLabel)
        }
        .padding()
    }
}

/// The reference forms the verse list understands.
struct ReferenceHelp: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Writing references").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                row("John 3:16", "one verse")
                row("John 3:16–18", "a range of verses")
                row("John 3:16–4:2", "a range across chapters")
                row("Ps 23", "a whole chapter")
                row("Jn, 1 Cor, II Kings", "abbreviations and Roman numerals")
                row("Rom 5:8; Rom 8:1", "several on one line, with “;”")
            }
            Text("Each line is compared in the order written; repeated verses are counted once.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(width: 330)
    }

    private func row(_ example: String, _ meaning: String) -> some View {
        GridRow {
            Text(example).font(.system(.body, design: .monospaced))
            Text(meaning).foregroundStyle(.secondary)
        }
    }
}

/// Limits the comparison to the first N verses of the list. The text box and the slider edit the same
/// number; the slider reaches the list's length (at least 20). A larger typed number puts it at the end.
struct VerseLimitControls: View {
    @Bindable var model: AppModel

    var body: some View {
        // The number, slider and whole-list option appear only once the limit is on, like other options.
        VStack(alignment: .leading, spacing: 4) {
            if model.limitVerses {
                HStack {
                    Toggle("Only the first", isOn: $model.limitVerses)
                    TextField("Verses", value: $model.verseLimit, format: .number)
                        .frame(width: 60)
                        .accessibilityLabel("Number of verses")
                    Text(model.verseLimit == 1 ? "verse" : "verses")
                }
                Slider(value: sliderValue, in: 1...Double(sliderMaximum), step: 1)
                    .accessibilityLabel("Number of verses")
                    .accessibilityValue("\(model.verseLimit)")
                    .padding(.leading, 20)
                Toggle("Count all verses, show only the first \(model.verseLimit)", isOn: $model.limitComparesWholeList)
                    .padding(.leading, 20)
                    .help("On: every verse in the list is compared, so word colors and cross-references count all of them, but only the first verses are shown and exported. References to verses past the limit appear without links. Off: only the first verses are compared.")
            } else {
                Toggle("Only use the first verses of the list", isOn: $model.limitVerses)
            }
        }
        .help("Compare only the first verses of the list, in your order, after duplicates are removed. Changing the number re-compares the list.")
    }

    /// Not tied to the current value, so the range doesn't shift under the thumb while dragging.
    /// Up to the list's length: as checked while typing, or else as last compared.
    private var sliderMaximum: Int { max(model.listCheck?.verses ?? model.selectedCount, 20) }

    private var sliderValue: Binding<Double> {
        Binding(get: { Double(min(model.verseLimit, sliderMaximum)) }, set: { model.verseLimit = Int($0.rounded()) })
    }
}


/// Under the verse list: problems found while typing, each with its line number, or when the list reads
/// cleanly, how much it selects. Errors from comparing (or loading the Bible) show here too.
struct ListCheckView: View {
    @Bindable var model: AppModel
    /// Long lists of problems show the first few, so the controls below stay in view.
    private let shownErrors = 4

    var body: some View {
        if let check = model.listCheck, !check.errors.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(check.errors.prefix(shownErrors), id: \.self) { message in
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                }
                if check.errors.count > shownErrors {
                    Text("…and \(check.errors.count - shownErrors) more").padding(.leading, 22)
                }
            }
            .font(.callout)
            .foregroundStyle(.red)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        } else if !model.error.isEmpty {
            Label(model.error, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(.red)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        } else if let check = model.listCheck, check.references > 0 {
            Label(summary(check), systemImage: "checkmark.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// "3 references · 12 verses · 1 duplicate"
    private func summary(_ check: AppModel.ListCheck) -> String {
        var parts = [check.references == 1 ? "1 reference" : "\(check.references) references",
                     check.verses == 1 ? "1 verse" : "\(check.verses) verses"]
        if check.duplicates > 0 { parts.append(check.duplicates == 1 ? "1 duplicate" : "\(check.duplicates) duplicates") }
        return parts.joined(separator: " · ")
    }
}

/// The verse list's text box: a plain-text editor that also takes text files dropped on it, inserting
/// their references where they're dropped (undoable, like typing). Other drops (selected text) work as usual.
struct VerseListEditor: NSViewRepresentable {
    @Binding var text: String

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }
        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            text.wrappedValue = view.string
        }
    }

    final class TextView: NSTextView {
        override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
            let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
            guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL], !urls.isEmpty else {
                return super.performDragOperation(sender)
            }
            guard let dropped = AppModel.verseListText(fromFiles: urls) else { NSSound.beep(); return false }
            // At the drop point, on lines of its own.
            let index = characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil))
            let before = (string as NSString).substring(to: index)
            let after = (string as NSString).substring(from: index)
            let inserted = (before.isEmpty || before.hasSuffix("\n") ? "" : "\n") + dropped + (after.isEmpty || after.hasPrefix("\n") ? "" : "\n")
            let range = NSRange(location: index, length: 0)
            guard shouldChangeText(in: range, replacementString: inserted) else { return false }
            replaceCharacters(in: range, with: inserted)
            didChangeText()
            window?.makeFirstResponder(self)
            return true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        let view = TextView()
        view.delegate = context.coordinator
        view.isRichText = false
        view.allowsUndo = true
        view.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.drawsBackground = true
        view.backgroundColor = .textBackgroundColor
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.string = text
        view.setAccessibilityLabel("Verse list")
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.text = $text
        // Only outside changes (Go Back to Compared List, a saved list) are written back, so typing keeps its place.
        guard let view = scroll.documentView as? NSTextView, view.string != text else { return }
        view.string = text
    }
}
