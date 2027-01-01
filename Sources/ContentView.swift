import SwiftUI
import AppKit

/// The window: the verse list in a sidebar on the left, the preview in the middle, and the settings
/// in an inspector on the right. Both side panels are shown and hidden with the toolbar buttons or the
/// View menu, like other Mac apps.
struct ContentView: View {
    @State private var model = AppModel(preloadsWordLists: true, comparesAtLaunch: true)
    /// The window's undo manager, which settings changes are recorded with (Edit → Undo).
    @Environment(\.undoManager) private var undoManager
    @AppStorage(AppModel.Key.versesShown) private var versesShown = AppDefaults.versesShown
    @AppStorage(AppModel.Key.settingsShown) private var settingsShown = AppDefaults.settingsShown
    /// Whether the preview is too narrow for the toolbar's labels, so Export shows only its icon.
    @State private var compactToolbar = false
    @State private var previewWidth: CGFloat = 0
    @State private var previousPanels: (verses: Bool, settings: Bool)?
    /// Panels hidden because the preview got too narrow, the latest last. They come back, latest first,
    /// once the window is wide enough again; showing or hiding a panel yourself takes it off this list.
    @State private var autoHidden = [Panel]()
    /// Set while a panel is hidden or shown automatically, so that isn't mistaken for the user's choice.
    @State private var changingAutomatically = false
    /// Set once the preview has been wide enough; until then its width is the window still being laid out
    /// (briefly about 100 points at launch), which mustn't hide anything.
    @State private var laidOut = false
    /// The pending check of whether the panels fit, after the preview's width stops changing.
    @State private var autoHideTask: Task<Void, Never>?
    private enum Panel { case settings, verses }
    /// The narrowest the preview gets before a side panel makes way for it.
    private static let narrowestPreview: CGFloat = 420

    var body: some View {
        NavigationSplitView(columnVisibility: columnVisibility) {
            VerseListPane(model: model)
                // The split view measures at very narrow widths. Wrapped status text must
                // not force all three columns taller than the window after comparison.
                .frame(minHeight: 0, maxHeight: .infinity)
                .tourHighlight(model.tourStep == .references)
                .navigationSplitViewColumnWidth(min: 240, ideal: 280, max: 400)
        } detail: {
            PreviewColumn(model: model)
                // The column's height doesn't depend on what's in it. Its banners wrap to more lines when
                // narrow, so measured at its narrowest it asked for more height than a small screen has;
                // the split view then laid it out again wider, and back, until the window gave up (a
                // crash at launch on a 1024×768 screen).
                .frame(minHeight: 0, maxHeight: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { previewWidthChanged($0) }
                .toolbar { MainToolbar(model: model, settingsShown: $settingsShown, compact: compactToolbar) }
                .inspector(isPresented: $settingsShown) {
                    SettingsInspector(model: model)
                        .tourHighlight(model.tourStep == .settings)
                        .inspectorColumnWidth(min: 320, ideal: 360, max: 520)
                }
        }
        .navigationTitle("Bible Verse Comparer")
        // With the verse list showing its own counts, the subtitle leaves them out, and an unnamed list
        // leaves the toolbar without the app's name, which only crowded the toolbar's controls.
        .navigationSubtitle(versesShown ? model.windowSubtitleBesideList : model.windowSubtitle)
        .modifier(ToolbarTitleRemoved(removed: versesShown && model.windowSubtitleBesideList.isEmpty))
        .frame(minWidth: 900, minHeight: 600)
        .focusedSceneValue(\.appModel, model)
        .onOpenURL { url in
            if url.isFileURL && url.pathExtension.lowercased() == "vstudy" {
                model.openStudy(at: url)
            }
        }
        .sheet(isPresented: $model.showingGoToVerse) { GoToVerseSheet(model: model) }
        .sheet(isPresented: $model.showingBibleSearch) { BibleSearchSheet(model: model) }
        .sheet(isPresented: $model.showingRelatedVerses) { RelatedVersesSheet(model: model) }
        .sheet(isPresented: $model.showingNotes) { NotesSheet(model: model) }
        .onAppear { model.undoManager = undoManager }
        .onChange(of: model.requestedSetting) { _, destination in
            guard destination != nil, !settingsShown else { return }
            if versesShown && previewWidth < Self.narrowestPreview + 360 {
                setShown(.verses, false)
            }
            settingsShown = true
        }
        .onChange(of: model.tourStep) { _, step in
            if let step {
                if previousPanels == nil { previousPanels = (versesShown, settingsShown) }
                if step == .references { settingsShown = false; versesShown = true }
                if step == .settings { versesShown = false; settingsShown = true }
            } else if let previousPanels {
                versesShown = previousPanels.verses
                settingsShown = previousPanels.settings
                self.previousPanels = nil
            }
        }
        .onChange(of: undoManager) { model.undoManager = undoManager }
        .onChange(of: settingsShown) { panelChanged(.settings) }
        .onChange(of: versesShown) { panelChanged(.verses) }
    }

    /// Keeps the preview usable in a narrow window: the settings, then the verse list, make way for it,
    /// and come back when there's room for them again.
    private func previewWidthChanged(_ width: CGFloat) {
        previewWidth = width
        compactToolbar = width < 620
        guard model.tourStep == nil else { return }
        if !laidOut {
            laidOut = width >= Self.narrowestPreview
            return
        }
        // Acts on a width that has held for a moment, not on each one passed through while the window
        // is laid out or resized: hiding a panel changes the layout, and reacting to every passing width
        // could hide both panels at launch on a small screen and keep the window from settling.
        autoHideTask?.cancel()
        autoHideTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, model.tourStep == nil else { return }
            panelsFit(previewWidth)
        }
    }

    private func panelsFit(_ width: CGFloat) {
        if width < Self.narrowestPreview {
            if settingsShown { setShown(.settings, false) } else if versesShown { setShown(.verses, false) }
        } else if let last = autoHidden.last, width >= Self.narrowestPreview + (last == .settings ? 360 : 280) + 40 {
            setShown(last, true)
        }
    }

    private func setShown(_ panel: Panel, _ shown: Bool) {
        changingAutomatically = true
        if shown { autoHidden.removeAll { $0 == panel } } else { autoHidden.append(panel) }
        switch panel {
        case .settings: settingsShown = shown
        case .verses: versesShown = shown
        }
    }

    private func panelChanged(_ panel: Panel) {
        if changingAutomatically { changingAutomatically = false; return }
        autoHidden.removeAll { $0 == panel }
        // A panel you open where both don't fit (a small screen): the other one makes way, as for
        // Customize, rather than the one just opened closing again to keep the preview usable. The
        // other comes back by itself once the window is wide enough.
        guard model.tourStep == nil else { return }
        let opened = panel == .settings ? settingsShown : versesShown
        let other: Panel = panel == .settings ? .verses : .settings
        let otherShown = other == .settings ? settingsShown : versesShown
        if opened, otherShown, previewWidth < Self.narrowestPreview + (panel == .settings ? 360 : 280) {
            setShown(other, false)
        }
    }

    /// The sidebar's visibility, remembered between launches as "shown or not".
    private var columnVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(get: { versesShown ? .all : .detailOnly }, set: { versesShown = $0 != .detailOnly })
    }
}

/// The main actions, always in view: compare, what to export and in which format, export, and the
/// settings inspector. The sidebar button is added by the split view itself.
struct MainToolbar: ToolbarContent {
    @Bindable var model: AppModel
    @Binding var settingsShown: Bool
    /// In a narrow window Export drops its label, so Contents and Format stay in view.
    var compact = false

    var body: some ToolbarContent {
        // What's being made, in the middle of the toolbar: "Verses · HTML".
        ToolbarItemGroup(placement: .principal) {
            Picker("Export Content", selection: $model.content) {
                ForEach(ExportContent.allCases) { Label($0.shortName, systemImage: $0.systemImage).tag($0) }
            }
            .pickerStyle(.menu)
            // Toolbars show only icons by default; the chosen output keeps its name too.
            .labelStyle(.titleAndIcon)
            .fixedSize()
            .help("Verses: the compared verses, marked. Flash cards: a card per verse (or per word or phrase), as a PDF or an Anki deck. Word index (concordance): every word, or every shared phrase, with its count and where it occurs.")
            // A menu rather than a row of buttons: up to six formats, of which one matters at a time.
            Picker("File Format", selection: $model.format) {
                ForEach(model.content.formats) { Label($0.rawValue, systemImage: $0.systemImage).tag($0) }
            }
            .pickerStyle(.menu)
            .labelStyle(.titleAndIcon)
            .fixedSize()
            .help("The file type to preview and export: \(model.format.summary)")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { model.print() } label: { Label("Print…", systemImage: "printer") }
                .labelStyle(.iconOnly)
                .disabled(!model.ready || model.busy)
                .help(model.ready ? "Print what's shown, laid out as its PDF (⌘P)" : "Compare the verse list first")
            exportButton
                .tourHighlight(model.tourStep == .export)
                .labelStyle(compact ? AnyLabelStyle(.iconOnly) : AnyLabelStyle(.titleAndIcon))
                .disabled(!model.ready)
                .help(model.ready ? "Export \(model.format.summary) (⌘E). Save Study (⌘S) keeps an editable copy." : "Compare the verse list first")
            Button { settingsShown.toggle() } label: { Label("Settings", systemImage: "sidebar.right") }
                .labelStyle(.iconOnly)
                .tint(settingsShown ? Color.accentColor : Color.secondary)
                .help(settingsShown ? "Hide settings" : "Show settings")
        }
    }

    /// The export button stands out once there's something to export.
    @ViewBuilder private var exportButton: some View {
        let button = Button { model.export() } label: { Label("Export \(model.format.rawValue)…", systemImage: "square.and.arrow.up") }
        if model.ready {
            button.buttonStyle(.borderedProminent)
        } else {
            button
        }
    }
}

/// Takes the window's title out of the toolbar (it stays in the Window menu and Mission Control).
private struct ToolbarTitleRemoved: ViewModifier {
    let removed: Bool
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.toolbar(removing: removed ? .title : nil)
        } else {
            content
        }
    }
}

/// Switches a label style at run time (label styles are generic, so they need a common type).
struct AnyLabelStyle: LabelStyle {
    private let make: (Configuration) -> AnyView
    // The style is applied to the label rather than its makeBody called directly: called directly, a
    // built-in style reads its environment (such as the icon size) outside a view and gets the defaults.
    init<S: LabelStyle>(_ style: S) { make = { AnyView(Label($0).labelStyle(style)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}
