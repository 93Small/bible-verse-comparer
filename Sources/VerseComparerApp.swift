import SwiftUI
import AppKit

@main struct VerseComparerApp: App {
    /// Whether the app was launched by xcodebuild or Xcode to host the test suite.
    private static let hostingTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || ProcessInfo.processInfo.environment["XCTestSessionIdentifier"] != nil

    var body: some Scene {
        // One window: each window would hold its own copy of the settings, all saved to the same place,
        // so a second window could silently undo changes made in the first.
        Window("Bible Verse Comparer", id: "main") {
            // The tests run hosted in the app and don't use its window, so it stays empty for them.
            // That keeps a test run from depending on the screen it runs on (CI runners have small ones).
            if Self.hostingTests { EmptyView() } else { ContentView() }
        }
            .defaultSize(width: 1200, height: 800)
            .commands {
                AppMenuCommands()
                NavigationCommands()
                // View → Show/Hide Sidebar (the verse list) and Show/Hide Settings.
                SidebarCommands()
                SettingsPanelCommands()
                HelpCommands()
            }
        Window("Bible Verse Comparer Help", id: "help") { HelpView() }
            .defaultSize(width: 820, height: 600)
    }
}

/// The model of the frontmost window, published by ContentView for menu-bar commands.
private struct AppModelFocusedKey: FocusedValueKey { typealias Value = AppModel }
extension FocusedValues {
    var appModel: AppModel? {
        get { self[AppModelFocusedKey.self] }
        set { self[AppModelFocusedKey.self] = newValue }
    }
}

/// Adds Restore Default Settings… to the app menu, where macOS apps keep their settings commands, and
/// the verse list and Bible folder commands to the File menu, where opening and saving things belongs.
private struct AppMenuCommands: Commands {
    @FocusedValue(\.appModel) private var model

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Open Study or Verse List…", systemImage: "folder") { model?.openList() }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(model == nil)
            Menu("Open Recent", systemImage: "clock.arrow.circlepath") {
                ForEach(model?.recentLists ?? []) { list in
                    Button(list.name) { model?.openRecentList(list) }
                }
                if !(model?.recentLists.isEmpty ?? true) {
                    Divider()
                    Button("Clear Menu") { model?.clearRecentLists() }
                }
            }
            .disabled(model?.recentLists.isEmpty ?? true)
            Divider()
            Button("Save Study", systemImage: "square.and.arrow.down") { model?.saveStudy() }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(model?.bibleFolder == nil)
            Button("Save Study As…") { model?.saveStudy(asCopy: true) }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(model?.bibleFolder == nil)
            Button("Save Verse List") { model?.saveList() }
                .disabled(model == nil)
            Button("Save Verse List As…") { model?.saveListAs() }
                .disabled(model == nil)
            Divider()
            Button("Show Last Export in Finder", systemImage: "folder") { model?.revealLastExport() }
                .disabled(model?.lastExportURL == nil)
            Divider()
            Button("Choose Bible Folder…", systemImage: "books.vertical") { model?.chooseBible() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(model == nil || model?.busy == true)
        }
        // File → Print… prints what's shown, laid out as its PDF.
        CommandGroup(replacing: .printItem) {
            Button("Print…", systemImage: "printer") { model?.print() }
                .keyboardShortcut("p", modifiers: .command)
                .disabled(model?.ready != true || model?.busy == true)
        }
        CommandGroup(after: .appSettings) {
            Button("Reset All Settings…") {
                guard let model else { return }
                let alert = NSAlert()
                alert.messageText = "Reset all settings?"
                alert.informativeText = "This resets all export, flash-card, page-design, marking and cross-reference options, the export format and file name, what's marked (words, shared phrases), the verse limit, automatic comparing, which panels are shown, and which settings sections are open. Your verse list and word lists are kept. The marking and export options can be put back with Edit → Undo."
                alert.addButton(withTitle: "Reset Settings")
                alert.addButton(withTitle: "Cancel")
                if alert.runModal() == .alertFirstButtonReturn { model.restoreDefaults() }
            }
            .disabled(model == nil)
        }
        // Every toolbar action is also a menu command, with its keyboard shortcut.
        CommandMenu("Verses") {
            Button("Compare Verses", systemImage: "arrow.left.arrow.right") { model?.compare() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(model == nil || model?.busy == true)
            Button("Restore Compared List") { model?.restoreComparedList() }
                .disabled(model?.canRestoreComparedList != true)
            // Which Bible the verses come from, with the verse commands rather than the file ones.
            Menu("Translation", systemImage: "character.book.closed") {
                ForEach(Translation.allCases) { translation in
                    Toggle(translation.menuTitle, isOn: Binding(get: { model?.translation == translation }, set: { if $0 { model?.use(translation) } }))
                }
            }
            .disabled(model == nil || model?.busy == true)
            Divider()
            Button("Study a Word…", systemImage: "character.magnify") { model?.showingWordStudy = true }
                .keyboardShortcut("w", modifiers: [.control, .command])
                .disabled(model?.showsComparison != true || model?.busy == true)
            Button("Search the Bible…", systemImage: "text.magnifyingglass") { model?.showingBibleSearch = true }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .disabled(model == nil)
            Button("Related Verses…", systemImage: "point.3.connected.trianglepath.dotted") { model?.showingRelatedVerses = true }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(model == nil || model?.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false)
            Button("Verse Notes…", systemImage: "note.text") { model?.showingNotes = true }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(model == nil || model?.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false)
            Toggle("Compare Automatically", isOn: Binding(get: { model?.autoCompare ?? false }, set: { model?.autoCompare = $0 }))
                .disabled(model == nil)
            Menu("Whole Books", systemImage: "books.vertical") {
                ForEach(AppModel.wholeTexts, id: \.title) { whole in
                    Button(whole.title) { model?.useWholeText(whole.list) }
                }
            }
            .disabled(model == nil || model?.busy == true)
            Menu("Examples", systemImage: "sparkles") {
                ForEach(AppModel.examples, id: \.title) { example in
                    Button(example.title) { model?.useExample(example.list) }
                }
            }
            .disabled(model == nil || model?.busy == true)
            Divider()
            Button("Export \(model?.format.rawValue ?? "")…", systemImage: "square.and.arrow.up") { model?.export() }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(model?.ready != true)
        }
    }
}

/// The Output menu (what's made, and in which format) and Find in the Edit menu, each with keyboard shortcuts, so nothing needs the toolbar or the mouse.
private struct NavigationCommands: Commands {
    @FocusedValue(\.appModel) private var model

    var body: some Commands {
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Find in Preview…", systemImage: "magnifyingglass") { model?.showFind() }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(model?.canFind != true)
            Button("Find Next") { model?.findNext() }
                .keyboardShortcut("g", modifiers: .command)
                .disabled(model?.canFind != true)
            Button("Find Previous") { model?.findNext(backwards: true) }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(model?.canFind != true)
        }
        CommandMenu("Output") {
            // Contents ⌥⌘1–3, then the formats of the chosen contents ⌃⌘1–4.
            ForEach(Array(ExportContent.allCases.enumerated()), id: \.element) { number, choice in
                Toggle(isOn: Binding(get: { model?.content == choice }, set: { if $0 { model?.content = choice } })) {
                    Label(choice.rawValue, systemImage: choice.systemImage)
                }
                    .keyboardShortcut(KeyEquivalent(Character("\(number + 1)")), modifiers: [.option, .command])
                    .disabled(model == nil)
            }
            Divider()
            ForEach(Array((model?.content.formats ?? []).enumerated()), id: \.element) { number, choice in
                Toggle(choice.rawValue, isOn: Binding(get: { model?.format == choice }, set: { if $0 { model?.format = choice } }))
                    .keyboardShortcut(KeyEquivalent(Character("\(number + 1)")), modifiers: [.control, .command])
            }
        }
    }
}

/// Help → Bible Verse Comparer Help (⌘?), in place of the standard item that looks for a help book.
private struct HelpCommands: Commands {
    @FocusedValue(\.appModel) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("Take a Tour", systemImage: "map") { model?.startTour() }
                .disabled(model == nil)
            Button("Bible Verse Comparer Help", systemImage: "questionmark.circle") { openWindow(id: "help") }
                .keyboardShortcut("?", modifiers: .command)
        }
    }
}

/// View → Show/Hide Settings (⌃⌘I), naming the right-hand panel as the toolbar button does, in place of
/// the standard "Inspector" command.
private struct SettingsPanelCommands: Commands {
    @FocusedValue(\.appModel) private var model
    @AppStorage(AppModel.Key.settingsShown) private var settingsShown = AppDefaults.settingsShown
    @AppStorage(AppModel.Key.previewZoom) private var previewZoom = AppDefaults.previewZoom
    @AppStorage(AppModel.Key.section("tab")) private var tab = SettingsTab.output

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button(model?.readingMode == true ? "Exit Reading Mode" : "Enter Reading Mode") {
                model?.readingMode.toggle()
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(model?.canEnterReadingMode != true && model?.readingMode != true)
            Button(settingsShown && model?.readingMode != true ? "Hide Settings" : "Show Settings") {
                if model?.readingMode == true {
                    model?.readingMode = false
                    settingsShown = true
                } else {
                    settingsShown.toggle()
                }
            }
                .keyboardShortcut("i", modifiers: [.control, .command])
            // Each settings tab, shown (with the settings panel if it's hidden) by ⌘1, ⌘2, ⌘3.
            ForEach(Array(SettingsTab.allCases.enumerated()), id: \.element) { number, choice in
                Button(choice.settingsMenuLabel) {
                    model?.readingMode = false
                    tab = choice
                    settingsShown = true
                }
                    .keyboardShortcut(KeyEquivalent(Character("\(number + 1)")), modifiers: .command)
            }
            // Zooming the preview only changes how it's shown; exports keep the sizes set in the settings.
            Divider()
            Button("Actual Size", systemImage: "1.magnifyingglass") { previewZoom = 1 }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(previewZoom == 1)
            Button("Zoom In", systemImage: "plus.magnifyingglass") { previewZoom = AppModel.previewZoom(from: previewZoom, larger: true) }
                // ⌘= (the + key without Shift), as in other Mac apps.
                .keyboardShortcut("=", modifiers: .command)
                .disabled(previewZoom >= AppModel.previewZoomSteps.last!)
            Button("Zoom Out", systemImage: "minus.magnifyingglass") { previewZoom = AppModel.previewZoom(from: previewZoom, larger: false) }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(previewZoom <= AppModel.previewZoomSteps.first!)
            // Moving around the preview, with the other ways of viewing it (there's no separate Go menu).
            Divider()
            Button("Go to Verse…", systemImage: "arrow.turn.down.right") { model?.showingGoToVerse = true }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(model?.canGoToVerse != true)
            Button("Back", systemImage: "chevron.backward") { model?.goBack() }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(model?.canGoToVerse != true || model?.format == .anki)
        }
    }
}
