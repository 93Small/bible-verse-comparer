import AppKit
import Observation
import os
import PDFKit
import UniformTypeIdentifiers

/// Exporting and printing the shown output.
extension AppModel {
    func export() {
        guard ready, let comparison else { return }
        guard validOptions() else { return }
        let selected = format, selectedContent = content, options = options, store = backgroundStore, cache = markingCache
        let slot = Slot(content: selectedContent, format: selected)
        let key = RenderKey(comparison: comparisonID, options: options, slot: slot)
        let cached = cachedPreviews[slot]
        // SVG pages are drawn again, since the preview's PDF doesn't hold them.
        let cachedData = cached?.key == key && selected != .svg ? cached?.output.exportData : nil
        let cachedOverflow = cached?.key == key ? cached?.output.overflowing ?? [] : []
        let name = filename.trimmingCharacters(in: .whitespacesAndNewlines)
        let deckName = name.isEmpty ? Self.defaultFilename : name
        let panel = NSSavePanel()
        panel.message = "Export \(selected.summary). Use Save Study (⌘S) to keep editing your study later."
        // A word index is named after its title: "… Word Index" or "… Phrase Index".
        let indexSuffix = options.concordanceOfWordLists ? " \(options.concordanceList?.name ?? "Word List") Index" : comparison.unit != .words && options.concordanceOfPhrases ? " Phrase Index" : " Word Index"
        let baseName = selectedContent == .concordance ? deckName + indexSuffix : deckName
        if selected.isPageImages {
            // A folder of images, one per page (or card side), named after it.
            panel.nameFieldStringValue = baseName
            panel.allowedContentTypes = [.folder]
            let background = options.pageImagesHaveBackground(selected) ? "with their background" : "with a transparent background"
            panel.message = "The pages are saved as \(selected.rawValue) images \(background), in a new folder with this name. Use Save Study (⌘S) to keep editing later."
        } else {
            panel.nameFieldStringValue = baseName + "." + selected.ext
            panel.allowedContentTypes = [UTType(filenameExtension: selected.ext) ?? .data]
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // The name chosen is suggested next time (and names the next Anki deck), without a word index's suffix.
        var chosen = url.deletingPathExtension().lastPathComponent
        if selectedContent == .concordance, chosen.hasSuffix(indexSuffix) { chosen = String(chosen.dropLast(indexSuffix.count)) }
        if !chosen.isEmpty, chosen != filename { filename = chosen }
        busy = true
        error = ""
        status = "Creating \(selected.rawValue)…"
        exportTask = Task {
            defer { exportTask = nil }
            let result = await Task.detached(priority: .userInitiated) {
                PerformanceTrace.measure("Export") { Result { () throws -> (overflow: [String], images: Int) in
                    let data: Data
                    var overflow = [String](), svgPages = [String]()
                    if let cachedData {
                        data = cachedData
                        overflow = cachedOverflow
                    } else {
                        var documents = Documents(comparison: comparison, options: options.forPages(selected))
                        documents.backgroundStore = store
                        documents.recordsSVG = selected == .svg
                        documents.useMarkingCache(cache)
                        if selectedContent == .verses { documents.prepareMarking() }
                        switch (selectedContent, selected) {
                        case (.verses, .html): data = documents.html()
                        case (.verses, .rtf): data = documents.rtf()
                        case (.verses, .pdf), (.flashcards, .pdf), (.verses, .png), (.flashcards, .png), (.verses, .svg), (.flashcards, .svg):
                            let pdf = try documents.pdf(); data = pdf.data; overflow = pdf.overflowing; svgPages = pdf.svgPages
                        case (.flashcards, .anki): data = try Anki.package(documents, deckName: deckName)
                        case (.concordance, .html): data = documents.concordanceHTML()
                        case (.concordance, .rtf): data = try documents.concordanceRTF()
                        case (.concordance, .pdf), (.concordance, .png), (.concordance, .svg):
                            let pages = try documents.concordancePages(); data = pages.data; svgPages = pages.svgPages
                        case (.concordance, .csv): data = documents.concordanceCSV()
                        case (.verses, .csv), (.verses, .anki), (.flashcards, .html), (.flashcards, .rtf), (.flashcards, .csv), (.concordance, .anki): throw AppFailure("\(selectedContent.rawValue) can't be exported as \(selected.rawValue).")
                        }
                    }
                    if selected.isPageImages {
                        // PNG pages are drawn from the transparent PDF; SVG pages were drawn alongside it.
                        let images = selected == .svg ? svgPages.map { Data($0.utf8) } : try PNGPages.images(fromPDF: data)
                        try PNGPages.write(images, named: url.lastPathComponent, flashcards: selectedContent == .flashcards, ext: selected.ext, to: url)
                        return (overflow, images.count)
                    }
                    try data.write(to: url, options: .atomic)
                    return (overflow, 0)
                } }
            }.value
            busy = false
            switch result {
            case .success(let (overflow, images)):
                warnings = overflow
                status = images > 0 ? "Saved \(images == 1 ? "1 \(selected.rawValue) image" : "\(images) \(selected.rawValue) images") in “\(url.lastPathComponent)”" : "Saved \(url.lastPathComponent)"
            case .failure(let error):
                self.error = error.localizedDescription
                status = "Export failed. Adjust settings and retry."
            }
        }
    }

    /// Prints what's shown (the verses, flash cards or word index) as its PDF export would look, with the
    /// system print dialog, whose PDF menu also saves or previews it. Flash cards print one per page.
    func print() {
        guard let comparison, validOptions() else { return }
        let selectedContent = content, options = options, store = backgroundStore, cache = markingCache
        // The PDF made for the preview, when it's current, is printed as it is.
        let key = RenderKey(comparison: comparisonID, options: options, slot: Slot(content: selectedContent, format: .pdf))
        let cached = cachedPreviews[key.slot].flatMap { $0.key == key ? $0.output.exportData : nil }
        busy = true
        error = ""
        status = "Preparing to print…"
        exportTask = Task {
            defer { exportTask = nil }
            let result = await Task.detached(priority: .userInitiated) {
                Result { () throws -> Data in
                    if let cached { return cached }
                    var documents = Documents(comparison: comparison, options: options)
                    documents.backgroundStore = store
                    documents.useMarkingCache(cache)
                    if selectedContent == .verses { documents.prepareMarking() }
                    return selectedContent == .concordance ? try documents.concordancePDF() : try documents.pdf().data
                }
            }.value
            busy = false
            status = ""
            switch result {
            case .success(let data):
                guard let document = PDFDocument(data: data) else { error = "The pages couldn't be prepared for printing."; return }
                let info = NSPrintInfo.shared.copy() as! NSPrintInfo
                info.jobDisposition = .spool
                // The pages are already laid out at their size; printing fits them to the paper.
                guard let operation = document.printOperation(for: info, scalingMode: .pageScaleToFit, autoRotate: true) else { return }
                operation.jobTitle = filename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Self.defaultFilename : filename
                if let window = NSApp.keyWindow ?? NSApp.mainWindow {
                    operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
                } else {
                    operation.run()
                }
            case .failure(let failure):
                error = failure.localizedDescription
            }
        }
    }
}
