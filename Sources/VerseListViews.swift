import SwiftUI
import AppKit

/// The sidebar: the verse list, how many of its verses to use, comparing, and the Bible in use.
struct VerseListPane: View {
    @Bindable var model: AppModel
    @State private var showingHelp = false
    @AppStorage(AppModel.Key.section("verseOptions")) private var optionsOpen = false

    /// The pane's visible height, so the controls fill it when they fit.
    @State private var paneHeight: CGFloat = 0

    var body: some View {
        // The verse box takes the pane's free height, so a long list shows without scrolling. A window
        // too short for a six-line box and everything below it scrolls the pane instead, so the controls
        // can't be pushed out of view. This is one layout rather than a choice between two: switching
        // between a filling and a scrolling layout changed the sidebar's minimum size, which on a small
        // screen could keep the window's constraints from ever settling and crash at launch. The height
        // measured is the scroll view's, which doesn't depend on what's in it, so it can't chase itself.
        ScrollView(.vertical) {
            content
                .frame(minHeight: paneHeight, alignment: .top)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { paneHeight = $0 }
    }

    /// What the folded Options hold when they're not the defaults: "First 10 verses · Automatic".
    private var optionsSummary: String? {
        var parts = [String]()
        if model.limitVerses { parts.append("First \(model.verseLimit) \(model.verseLimit == 1 ? "verse" : "verses")") }
        if model.autoCompare { parts.append("Compares automatically") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The height of a line in the verse box's font.
    private static let lineHeight: CGFloat = {
        NSLayoutManager().defaultLineHeight(for: NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular))
    }()
    /// Six lines: the verse box's smallest height.
    private static let minimumEditorHeight = 6 * lineHeight + 10
    /// The list's lines and a few more to type into, so a short list doesn't leave an empty box with the
    /// controls pushed to the bottom; a long one gets all the room there is.
    private var fittedEditorHeight: CGFloat {
        let lines = model.input.reduce(1) { $1.isNewline ? $0 + 1 : $0 }
        return max(Self.minimumEditorHeight, CGFloat(lines + 3) * Self.lineHeight + 10)
    }

    private var comparisonIsCurrent: Bool {
        model.comparison != nil && model.input == model.comparedInput
    }

    private var compareLabel: (title: String, symbol: String) {
        if model.busy { return ("Comparing…", "arrow.triangle.2.circlepath") }
        if model.comparison != nil { return ("Compare Again", "arrow.clockwise") }
        return ("Compare Verses", "arrow.left.arrow.right")
    }

    /// Compare (blue, as there's something to compare, or busy while comparing) and, after edits to a
    /// compared list, Restore Compared List.
    private var compareButtons: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(action: model.compare) {
                Label(compareLabel.title, systemImage: compareLabel.symbol).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .help("Compare the verse list (⌘↩)")
            .disabled(model.busy || comparisonIsCurrent)
            if model.comparison != nil && model.input != model.comparedInput {
                Button(action: model.restoreComparedList) {
                    Label("Restore Compared List", systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity)
                }
                .disabled(!model.canRestoreComparedList)
                .help("Put back the verse list as it was last compared, discarding your edits since.")
            }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Verses").font(.title2.bold())
                Spacer()
                Button { model.showingBibleSearch = true } label: { Image(systemName: "text.magnifyingglass") }
                    .buttonStyle(.borderless)
                    .help("Search the Bible for verses to add to the list (⇧⌘F)")
                    .accessibilityLabel("Search the Bible")
                Button { model.showingRelatedVerses = true } label: { Image(systemName: "point.3.connected.trianglepath.dotted") }
                    .buttonStyle(.borderless)
                    .help("Related verses: cross-references for the verses in the list, from the Treasury of Scripture Knowledge (⇧⌘R)")
                    .accessibilityLabel("Related verses")
                    .disabled(model.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button { model.showingNotes = true } label: { Image(systemName: "note.text") }
                    .buttonStyle(.borderless)
                    .help("Notes for the verses in the list, shown under them in exports (⌥⌘N)")
                    .accessibilityLabel("Verse notes")
                    .disabled(model.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button { showingHelp.toggle() } label: { Image(systemName: "questionmark.circle") }
                    .buttonStyle(.borderless)
                    .help("How to write references")
                    .accessibilityLabel("How to write references")
                    .popover(isPresented: $showingHelp, arrowEdge: .trailing) { ReferenceHelp() }
            }
            Text("One reference or range per line. Your order is kept.").font(.caption).foregroundStyle(.secondary)
            VerseListEditor(text: $model.input, bookCompletions: model.bookCompletions,
                                lineNotes: model.listCheck.flatMap { $0.source == model.input ? $0.lines : nil } ?? [:])
                .frame(minHeight: Self.minimumEditorHeight, maxHeight: fittedEditorHeight)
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
            if comparisonIsCurrent, !model.busy, model.error.isEmpty, let check = model.listCheck, check.errors.isEmpty {
                // Nothing to do: one quiet status in place of the counts and a greyed-out Compare button.
                // What the comparison found ("longest shared phrases of 3+ words") lines up under it.
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(check.references > 0 ? "Up to date · \(ListCheckView.summary(check))" : "Up to date")
                        if !model.comparedNotes.isEmpty { Text(model.comparedNotes) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .help("The preview shows this list. Edit it to compare again (⌘↩).")
                .accessibilityElement(children: .combine)
            } else {
                ListCheckView(model: model)
                compareButtons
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
                    Label("Options", systemImage: "slider.horizontal.3")
                    if !optionsOpen, let summary = optionsSummary {
                        Text(summary).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            // Rarely changed, so a small menu rather than a button; also File → Translation and
            // File → Choose Bible Folder… (⇧⌘O).
            Menu {
                TranslationMenuItems(model: model)
            } label: {
                Label("Bible: \(model.bibleFolderLabel)", systemImage: "book.closed")
                    .lineLimit(1)
                    .truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .font(.caption)
            .foregroundStyle(.secondary)
            .disabled(model.busy)
            .help(model.translation.map { "\($0.name). Click to choose another translation or a Bible folder." }
                  ?? model.bibleFolder.map { "Click to choose a translation or a different Bible folder. Current: \($0.path)" }
                  ?? "Choose a translation or a folder of Bible-book JSON files.")
            .accessibilityLabel("Bible translation")
            .accessibilityValue(model.bibleFolderLabel)
        }
        .padding()
        // The controls follow the list; any room left is below them.
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// The built-in translations, the one in use checked, and choosing a folder of your own.
struct TranslationMenuItems: View {
    let model: AppModel?

    var body: some View {
        ForEach(Translation.allCases) { translation in
            Toggle(translation.menuTitle, isOn: Binding(get: { model?.translation == translation }, set: { if $0 { model?.use(translation) } }))
        }
        Divider()
        Button("Choose Bible Folder…") { model?.chooseBible() }
    }
}

/// The reference forms the verse list understands.
struct ReferenceHelp: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Writing references").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                row("John 3:16", "one verse")
                row("John 3:16–18", "a range of verses")
                row("John 3:16–4:2", "a range across chapters")
                row("Ps 23", "a whole chapter")
                row("Genesis", "a whole book")
                row("Matthew–John", "whole books, in Bible order")
                row("Isaiah 40–Malachi 4", "a range across books")
                row("Bible, OT, NT", "the whole Bible, or a testament")
                row("Jn, 1 Cor, II Kings", "abbreviations and Roman numerals")
                row("Jo ⇥", "Tab completes a book name, or lists the books it could be")
                row("Rom 5:8; Rom 8:1", "several on one line, with “;”")
            }
            Text("Each line is compared in the order written; repeated verses are counted once.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("More in Bible Verse Comparer Help…") { openWindow(id: "help") }
                .buttonStyle(.link)
                .font(.caption)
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
                    Toggle("Use first", isOn: $model.limitVerses)
                    TextField("Verses", value: $model.verseLimit, format: .number)
                        .frame(width: 60)
                        .accessibilityLabel("Number of verses")
                    Text(model.verseLimit == 1 ? "verse" : "verses")
                }
                Slider(value: sliderValue, in: 1...Double(sliderMaximum), step: 1)
                    .accessibilityLabel("Number of verses")
                    .accessibilityValue("\(model.verseLimit)")
                    .padding(.leading, 20)
                Toggle("Compare all verses but export only the first \(model.verseLimit)", isOn: $model.limitComparesWholeList)
                    .padding(.leading, 20)
                    .help("On: every verse in the list is compared, so word colors and cross-references count all of them, but only the first verses are shown and exported. References to verses past the limit appear without links. Off: only the first verses are compared.")
            } else {
                Toggle("Limit number of verses", isOn: $model.limitVerses)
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
            Label(Self.summary(check), systemImage: "checkmark.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// "3 references · 12 verses · 1 duplicate"
    static func summary(_ check: AppModel.ListCheck) -> String {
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
    /// The book names a partly typed name could become, for Tab completion (none until the Bible loads).
    var bookCompletions: (String) -> [String] = { _ in [] }
    /// Each line's result, drawn at the line's end (empty while the check is out of date).
    var lineNotes = [Int: AppModel.LineNote]()

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        var bookCompletions: (String) -> [String] = { _ in [] }
        init(text: Binding<String>) { self.text = text }
        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            text.wrappedValue = view.string
        }

        /// Tab after a partly typed book name completes it: at once when only one book fits, otherwise
        /// from a list of the books that do. Elsewhere Tab works as usual.
        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertTab(_:)), textView.selectedRange().length == 0,
                  let range = (textView as? TextView)?.bookNameRange() else { return false }
            let names = bookCompletions((textView.string as NSString).substring(with: range))
            if names.count == 1 {
                let completed = names[0] + " "
                if textView.shouldChangeText(in: range, replacementString: completed) {
                    textView.replaceCharacters(in: range, with: completed)
                    textView.didChangeText()
                }
                return true
            }
            if names.count > 1 {
                textView.complete(nil)
                return true
            }
            return false
        }

        /// The choices in the completion list (Tab, or Esc / ⌥Esc, after part of a book name).
        func textView(_ textView: NSTextView, completions words: [String], forPartialWordRange charRange: NSRange, indexOfSelectedItem index: UnsafeMutablePointer<Int>?) -> [String] {
            guard (textView as? TextView)?.bookNameRange() == charRange else { return words }
            index?.pointee = 0
            return bookCompletions((textView.string as NSString).substring(with: charRange))
        }
    }

    final class TextView: NSTextView {
        var lineNotes = [Int: AppModel.LineNote]() {
            didSet { if lineNotes != oldValue { needsDisplay = true } }
        }

        /// Draws each line's note at the right edge of its last line, in small type: gray for a count,
        /// red for a problem. A note that would run into the line's text is left out (the list below has it).
        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            guard !lineNotes.isEmpty, let layout = layoutManager, let container = textContainer else { return }
            let text = string as NSString
            let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            let right = bounds.width - textContainerOrigin.x - container.lineFragmentPadding - 2
            var number = 0
            text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: [.byParagraphs, .substringNotRequired]) { _, range, _, _ in
                defer { number += 1 }
                guard let note = self.lineNotes[number], range.length > 0 else { return }
                let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                guard glyphs.length > 0 else { return }
                var effective = NSRange()
                let used = layout.lineFragmentUsedRect(forGlyphAt: NSMaxRange(glyphs) - 1, effectiveRange: &effective)
                let label = NSAttributedString(string: note.text, attributes: [.font: font, .foregroundColor: note.problem ? NSColor.systemRed : NSColor.tertiaryLabelColor])
                let size = label.size()
                let x = right - size.width
                guard x > used.maxX + self.textContainerOrigin.x + 12 else { return }
                let y = used.minY + self.textContainerOrigin.y + (used.height - size.height) / 2
                guard NSRect(x: x, y: y, width: size.width, height: size.height).intersects(dirtyRect) else { return }
                label.draw(at: NSPoint(x: x, y: y))
            }
        }

        /// The partly typed book name just before the insertion point: from the start of the reference
        /// (its line, or after a ";", past any bullet or numbering) when nothing but a name has been typed,
        /// such as "Jo", "1 Co" or "Song of S". Nil once a chapter number follows, or elsewhere.
        func bookNameRange() -> NSRange? {
            let text = string as NSString, cursor = selectedRange().location
            guard cursor <= text.length else { return nil }
            // Only at the end of a word.
            if cursor < text.length, let next = UnicodeScalar(text.character(at: cursor)), CharacterSet.letters.contains(next) { return nil }
            var start = cursor
            while start > 0 {
                let character = text.character(at: start - 1)
                if character == 10 || character == 13 || character == 59 { break } // newline, return, ";"
                start -= 1
            }
            let segment = text.substring(with: NSRange(location: start, length: cursor - start))
            guard let match = segment.firstMatch(of: /^\s*(?:[-•*]\s+|\d+[.)]\s+)?(?<name>(?:[1-3]\s*)?[A-Za-z][A-Za-z ]*)$/) else { return nil }
            let name = match.output.name
            let offset = segment.utf16.distance(from: segment.startIndex, to: name.startIndex)
            return NSRange(location: start + offset, length: name.utf16.count)
        }

        override var rangeForUserCompletion: NSRange { bookNameRange() ?? super.rangeForUserCompletion }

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
        context.coordinator.bookCompletions = bookCompletions
        (scroll.documentView as? TextView)?.lineNotes = lineNotes
        // Only outside changes (Restore Compared List, a saved list) are written back, so typing keeps its place.
        guard let view = scroll.documentView as? NSTextView, view.string != text else { return }
        view.string = text
    }
}
