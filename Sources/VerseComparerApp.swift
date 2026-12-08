import SwiftUI
import AppKit

@main struct VerseComparerApp: App {
    var body: some Scene {
        // One window: each window would hold its own copy of the settings, all saved to the same place,
        // so a second window could silently undo changes made in the first.
        Window("Bible Verse Comparer", id: "main") { ContentView() }
            .defaultSize(width: 1200, height: 800)
            .commands {
                AppMenuCommands()
                NavigationCommands()
                // View → Show/Hide Sidebar (the verse list) and Show/Hide Settings.
                SidebarCommands()
                SettingsPanelCommands()
            }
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
            Button("Open List…") { model?.openList() }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(model == nil)
            Menu("Open Recent List") {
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
            Button("Save List") { model?.saveList() }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(model == nil)
            Button("Save List As…") { model?.saveListAs() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(model == nil)
            Divider()
            Button("Choose Bible Folder…") { model?.chooseBible() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(model == nil || model?.busy == true)
            Button("Use Built-in KJV") { model?.useBundledBible() }
                .disabled(model == nil || model?.busy == true || model?.usingBundledBible == true)
        }
        CommandGroup(after: .appSettings) {
            Button("Restore Default Settings…") {
                guard let model else { return }
                let alert = NSAlert()
                alert.messageText = "Restore default settings?"
                alert.informativeText = "This resets all export, flash-card, page-design, marking and cross-reference options, the export format and file name, what's marked (words, shared phrases), the verse limit, automatic comparing, which panels are shown, and which settings sections are open. Your verse list and word lists are kept."
                alert.addButton(withTitle: "Restore Defaults")
                alert.addButton(withTitle: "Cancel")
                if alert.runModal() == .alertFirstButtonReturn { model.restoreDefaults() }
            }
            .disabled(model == nil)
        }
        // Every toolbar action is also a menu command, with its keyboard shortcut.
        CommandMenu("Verses") {
            Button("Compare Verses") { model?.compare() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(model == nil || model?.busy == true)
            Button("Go Back to Compared List") { model?.restoreComparedList() }
                .disabled(model?.canRestoreComparedList != true)
            Toggle("Compare Automatically", isOn: Binding(get: { model?.autoCompare ?? false }, set: { model?.autoCompare = $0 }))
                .disabled(model == nil)
            Divider()
            Button("Export \(model?.format.rawValue ?? "")…") { model?.export() }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(model?.ready != true)
        }
    }
}

/// The Output menu (what's made, and in which format), the Go menu (moving around the preview) and
/// Find in the Edit menu, each with keyboard shortcuts, so nothing needs the toolbar or the mouse.
private struct NavigationCommands: Commands {
    @FocusedValue(\.appModel) private var model

    var body: some Commands {
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Find in Preview…") { model?.showFind() }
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
                Toggle(choice.rawValue, isOn: Binding(get: { model?.content == choice }, set: { if $0 { model?.content = choice } }))
                    .keyboardShortcut(KeyEquivalent(Character("\(number + 1)")), modifiers: [.option, .command])
                    .disabled(model == nil)
            }
            Divider()
            ForEach(Array((model?.content.formats ?? []).enumerated()), id: \.element) { number, choice in
                Toggle(choice.rawValue, isOn: Binding(get: { model?.format == choice }, set: { if $0 { model?.format = choice } }))
                    .keyboardShortcut(KeyEquivalent(Character("\(number + 1)")), modifiers: [.control, .command])
            }
        }
        CommandMenu("Go") {
            Button("Go to Verse…") { model?.showingGoToVerse = true }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(model?.canGoToVerse != true)
            Button("Back") { model?.goBack() }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(model?.canGoToVerse != true || model?.format == .anki)
        }
    }
}

/// View → Show/Hide Settings (⌃⌘I), naming the right-hand panel as the toolbar button does, in place of
/// the standard "Inspector" command.
private struct SettingsPanelCommands: Commands {
    @AppStorage(AppModel.Key.settingsShown) private var settingsShown = true
    @AppStorage(AppModel.Key.previewZoom) private var previewZoom = 1.0
    @AppStorage(AppModel.Key.section("tab")) private var tab = SettingsTab.output

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button(settingsShown ? "Hide Settings" : "Show Settings") { settingsShown.toggle() }
                .keyboardShortcut("i", modifiers: [.control, .command])
            // Each settings tab, shown (with the settings panel if it's hidden) by ⌘1, ⌘2, ⌘3.
            ForEach(Array(SettingsTab.allCases.enumerated()), id: \.element) { number, choice in
                Button("\(choice.rawValue) Settings") { tab = choice; settingsShown = true }
                    .keyboardShortcut(KeyEquivalent(Character("\(number + 1)")), modifiers: .command)
            }
            // Zooming the preview only changes how it's shown; exports keep the sizes set in the settings.
            Divider()
            Button("Actual Size") { previewZoom = 1 }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(previewZoom == 1)
            Button("Zoom In") { previewZoom = AppModel.previewZoom(from: previewZoom, larger: true) }
                // ⌘= (the + key without Shift), as in other Mac apps.
                .keyboardShortcut("=", modifiers: .command)
                .disabled(previewZoom >= AppModel.previewZoomSteps.last!)
            Button("Zoom Out") { previewZoom = AppModel.previewZoom(from: previewZoom, larger: false) }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(previewZoom <= AppModel.previewZoomSteps.first!)
        }
    }
}
