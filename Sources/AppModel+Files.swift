import AppKit
import Observation
import os
import PDFKit
import UniformTypeIdentifiers

/// Verse list files, recent lists, and choosing word lists, background images and Bible folders.
extension AppModel {
    /// Open either a complete study or a plain-text list of references.
    func openList() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.verseStudy, .plainText]
        panel.message = "Choose a Bible study or a text file of verse references."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openList(at: url)
    }

    func openList(at url: URL) {
        if url.pathExtension.lowercased() == "vstudy" {
            openStudy(at: url)
            return
        }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let text = Self.verseListText(fromFiles: [url]) else {
            error = "“\(url.lastPathComponent)” isn't a text file of verse references."
            return
        }
        error = ""
        leaveStudy()
        input = text
        listFile = url
        remember(url)
        if bible != nil { compare() }
    }

    /// File → Open Recent List: a list opened or saved before. One that's gone is taken off the menu.
    func openRecentList(_ list: RecentList) {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: list.bookmark, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale),
              FileManager.default.fileExists(atPath: url.path) else {
            recentLists.removeAll { $0 == list }
            saveRecentLists()
            error = "“\(list.name)” can no longer be found, so it was removed from Open Recent List."
            return
        }
        openList(at: url)
    }

    func clearRecentLists() {
        recentLists = []
        saveRecentLists()
    }

    /// File → Save Verse List: writes the verse list to the file it came from, or asks where the first time.
    func saveList() {
        if let listFile { saveList(to: listFile) } else { saveListAs() }
    }

    /// File → Save Verse List As…: writes the verse list to a new text file.
    func saveListAs() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.message = "Save only the references as plain text. Use Save Study to keep notes and settings."
        panel.nameFieldStringValue = listFile?.lastPathComponent ?? "Verse List.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        saveList(to: url)
    }

    func saveList(to url: URL) {
        guard url.pathExtension.lowercased() != "vstudy" else {
            error = "Choose a .txt file for the verse list."
            return
        }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            try Data((input.trimmingCharacters(in: .whitespacesAndNewlines) + "\n").utf8).write(to: url, options: .atomic)
            if studyFile == nil { listFile = url }
            remember(url)
            status = "Saved \(url.lastPathComponent)"
        } catch {
            self.error = "Couldn't save “\(url.lastPathComponent)”: \(error.localizedDescription)"
        }
    }

    /// Puts a list file at the top of Open Recent List (once), keeping the latest few.
    func remember(_ url: URL) {
        guard let bookmark = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) else { return }
        let path = url.standardizedFileURL.path
        recentLists.removeAll { $0.path == path }
        recentLists.insert(RecentList(name: url.lastPathComponent, path: path, bookmark: bookmark), at: 0)
        if recentLists.count > Self.recentListLimit { recentLists.removeLast(recentLists.count - Self.recentListLimit) }
        saveRecentLists()
    }

    private func saveRecentLists() {
        if let data = try? JSONEncoder().encode(recentLists) { defaults.set(data, forKey: Key.recentLists) }
    }

    /// Lets the user pick a PDF background image (photo, PDF or SVG) for every page, or, with
    /// `back`, for flash-card backs only. The file is checked and copied into the app's storage.
    func chooseBackground(back: Bool = false) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = BackgroundStore.supportedTypes
        panel.message = back ? "Choose a background image for the backs of the flash cards." : "Choose a background image for the PDF pages."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setBackground(from: url, back: back)
    }

    /// Lets the user pick font files (TrueType, OpenType or collections) for the pages. Several can be
    /// chosen at once, such as a family's regular, bold and italic files.
    func chooseFonts() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = FontStore.supportedTypes
        panel.message = "Choose font files (.ttf, .otf or .ttc) for PDF, PNG and SVG pages. Choose a family's bold and italic files too, for bold and italic text."
        guard panel.runModal() == .OK else { return }
        loadFonts(from: panel.urls)
    }

    /// Copies the font files into the app's storage, makes them available, and uses the first one's family.
    func loadFonts(from urls: [URL]) {
        var chosen: String?
        var failures = [String]()
        for url in urls {
            do {
                let families = try fontStore.importFont(from: url)
                chosen = chosen ?? families.first
            } catch {
                failures.append(error.localizedDescription)
            }
        }
        loadedFonts = fontStore.fonts
        if let chosen { options.pdfFont = chosen }
        if !failures.isEmpty { error = failures.joined(separator: " ") }
    }

    /// Deletes a loaded font file; the pages go back to the default font if they were using it.
    func removeFont(_ font: FontStore.LoadedFont) {
        fontStore.remove(font)
        loadedFonts = fontStore.fonts
        if !InstalledFontCatalog.familySet.contains(options.pdfFont) { options.pdfFont = Options.defaultPDFFont }
    }

    /// Loads one or more text files as word lists, optionally all in one color.
    func chooseWordLists() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.plainText, .commaSeparatedText, .tabSeparatedText]
        panel.message = "Choose word lists: text files with one word or phrase per line (or separated by commas)."
        let oneColor = NSButton(checkboxWithTitle: "Highlight all chosen lists in one color", target: nil, action: nil)
        panel.accessoryView = oneColor
        panel.isAccessoryViewDisclosed = true
        guard panel.runModal() == .OK else { return }
        addWordLists(from: panel.urls, sharingOneColor: oneColor.state == .on)
    }

    /// Adds each file as a list; with `sharingOneColor`, every list after the first shares the first's color.
    func addWordLists(from urls: [URL], sharingOneColor: Bool) {
        var leader: UUID?
        for url in urls {
            guard addWordList(from: url) else { continue }
            if sharingOneColor, let leader { shareColor(of: options.wordLists[options.wordLists.count - 1].id, with: leader) }
            leader = leader ?? options.wordLists.last?.id
        }
    }

    /// Adds the built-in lists (switched off), skipping any already present.
    func addBuiltInWordLists() {
        let present = Set(options.wordLists.compactMap(\.builtIn))
        let colors = WordList.defaultColors
        for name in WordList.builtInNames where !present.contains(name) {
            if let list = WordList.builtInList(name, color: colors[options.wordLists.count % colors.count]) { options.wordLists.append(list) }
        }
    }
    /// Adds (switched off) each built-in list the app hasn't offered before: all of them at first launch,
    /// then any added in a later version, such as Animals. A list once offered and then removed stays
    /// removed; Restore Built-in Lists brings it back.
    func offerNewBuiltInWordLists() {
        var offered: Set<String>
        if let saved = defaults.stringArray(forKey: Key.builtInWordListsOffered) {
            offered = Set(saved)
        } else if defaults.bool(forKey: Key.builtInWordListsAdded) {
            // Before this was kept: the lists were added once, at first launch. Those that came with 1.0
            // were offered then; later ones were only offered if they're here now.
            offered = Set(WordList.firstBuiltInNames).union(options.wordLists.compactMap(\.builtIn))
        } else {
            offered = []
        }
        let new = WordList.builtInNames.filter { !offered.contains($0) }
        if !new.isEmpty {
            let present = Set(options.wordLists.compactMap(\.builtIn))
            let colors = WordList.defaultColors
            for name in new where !present.contains(name) {
                if let list = WordList.builtInList(name, color: colors[options.wordLists.count % colors.count]) { options.wordLists.append(list) }
            }
            offered.formUnion(new)
        }
        defaults.set(offered.sorted(), forKey: Key.builtInWordListsOffered)
        defaults.set(true, forKey: Key.builtInWordListsAdded)
    }

    var missingBuiltInWordLists: Bool {
        Set(WordList.builtInNames).isSubset(of: Set(options.wordLists.compactMap(\.builtIn))) == false
    }

    /// Makes list `id` highlight in `leader`'s color. Lists already sharing `id`'s color follow along, so
    /// there's never a chain of links.
    func shareColor(of id: WordList.ID, with leader: WordList.ID) {
        guard id != leader, let leaderIndex = options.wordLists.firstIndex(where: { $0.id == leader }) else { return }
        let root = options.wordLists[leaderIndex].sharesColorWith ?? leader
        for index in options.wordLists.indices where options.wordLists[index].id == id || options.wordLists[index].sharesColorWith == id {
            options.wordLists[index].sharesColorWith = options.wordLists[index].id == root ? nil : root
        }
    }

    /// Gives list `id` its own color again, starting from the shared one.
    func useOwnColor(_ id: WordList.ID) {
        guard let index = options.wordLists.firstIndex(where: { $0.id == id }) else { return }
        let (color, opacity) = options.highlightColor(ofList: index)
        options.wordLists[index].color = color
        options.wordLists[index].opacity = opacity
        options.wordLists[index].sharesColorWith = nil
    }

    /// Adds the words in the text file at `url` as a new list named after the file; false if it couldn't.
    @discardableResult
    func addWordList(from url: URL) -> Bool {
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= WordList.maximumFileSize else { throw AppFailure("“\(url.lastPathComponent)” is larger than 5 MB, too big for a word list.") }
            let data = try Data(contentsOf: url)
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { throw AppFailure("“\(url.lastPathComponent)” isn't a text file.") }
            let entries = WordList.entries(from: text)
            guard !entries.isEmpty else { throw AppFailure("“\(url.lastPathComponent)” has no words in it.") }
            addWordList(named: url.deletingPathExtension().lastPathComponent, entries: entries)
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    /// Adds a list, in the next standard highlighter color.
    func addWordList(named name: String, entries: [String] = []) {
        let colors = WordList.defaultColors
        options.wordLists.append(WordList(name: name, entries: entries, color: colors[options.wordLists.count % colors.count]))
    }

    /// Removes a list; lists that shared its color keep that color as their own.
    func removeWordList(_ id: WordList.ID) {
        guard let index = options.wordLists.firstIndex(where: { $0.id == id }) else { return }
        let removed = options.wordLists[index]
        for follower in options.wordLists.indices where options.wordLists[follower].sharesColorWith == id {
            options.wordLists[follower].color = removed.color
            options.wordLists[follower].opacity = removed.opacity
            options.wordLists[follower].sharesColorWith = nil
        }
        options.wordLists.remove(at: index)
    }

    /// Imports `url` as a background (the testable part of chooseBackground).
    func setBackground(from url: URL, back: Bool = false) {
        do {
            let name = try backgroundStore.importImage(from: url)
            if back { options.backBackgroundImage = name } else { options.backgroundImage = name }
            backgroundStore.removeUnused(keeping: [options.backgroundImage, options.backBackgroundImage])
        } catch {
            self.error = error.localizedDescription
        }
    }

    func removeBackground(back: Bool = false) {
        if back { options.backBackgroundImage = nil } else { options.backgroundImage = nil }
        backgroundStore.removeUnused(keeping: [options.backgroundImage, options.backBackgroundImage])
    }

    /// The chosen image's original file name, for display.
    func backgroundName(back: Bool = false) -> String? {
        (back ? options.backBackgroundImage : options.backgroundImage).map { ($0 as NSString).lastPathComponent }
    }

    func chooseBible() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Choose the folder containing separate Bible-book JSON files."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // Loading clears the comparison; compare the list again with the new Bible so the preview returns.
        comparesAfterLoading = comparison != nil
        load(url, source: .chosen)
    }

    /// Whether the Bible in use is the KJV that ships with the app.
    var usingBundledBible: Bool { bibleFolder != nil && bibleFolder?.standardizedFileURL == bundledFolder?.standardizedFileURL }

    /// Goes back to the bundled KJV from a chosen folder, which is then no longer remembered.
    func useBundledBible() { use(.kjv) }

    /// Switches to a built-in translation, remembered for the next launch; a chosen folder is then no
    /// longer remembered. The list is compared again in the new translation.
    func use(_ translation: Translation) {
        guard self.translation != translation, let folder = translation.folder() else { return }
        defaults.removeObject(forKey: Key.bibleBookmark)
        if translation == .kjv { defaults.removeObject(forKey: Key.translation) } else { defaults.set(translation.rawValue, forKey: Key.translation) }
        comparesAfterLoading = comparison != nil
        load(folder, source: .bundled)
    }
}
