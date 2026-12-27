import AppKit
import UniformTypeIdentifiers

extension UTType {
    static let verseStudy = UTType(exportedAs: "local.biblequiz.versecomparer.study", conformingTo: .data)
}

/// A single binary property list. Image bytes travel with the study, never sandbox bookmarks.
struct StudyFile: Codable {
    let version: Int
    let created: Date
    let modified: Date
    let references: String
    let translation: String?
    let customFolder: String?
    var options: Options
    let content: String
    let format: String
    let filename: String
    let limitVerses: Bool
    let verseLimit: Int
    let limitComparesWholeList: Bool
    let longestPhraseMinimum: Int
    let backgrounds: [String: Data]

    static func read(_ url: URL) throws -> StudyFile {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        struct Header: Decodable { let version: Int }
        let decoder = PropertyListDecoder()
        guard try decoder.decode(Header.self, from: data).version == 1 else {
            throw AppFailure("This study requires a different version of Bible Verse Comparer.")
        }
        return try decoder.decode(Self.self, from: data)
    }

    func restoredOptions(in store: BackgroundStore) throws -> Options {
        var restored = options
        restored.migrateLegacyMarkers()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        for key in [\Options.backgroundImage, \Options.backBackgroundImage] {
            guard let name = options[keyPath: key] else { continue }
            guard let source = store.url(for: name), let data = backgrounds[name],
                  data.count <= BackgroundStore.maxFileSize else {
                throw AppFailure("The study contains an invalid background image.")
            }
            if (try? Data(contentsOf: source)) == data { continue }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let temp = folder.appendingPathComponent(source.lastPathComponent)
            try data.write(to: temp, options: .atomic)
            restored[keyPath: key] = try store.importImage(from: temp)
        }
        return restored
    }
}

extension AppModel {
    func saveStudy(asCopy: Bool = false) {
        if !asCopy, let studyFile {
            saveStudy(to: studyFile)
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.verseStudy]
        panel.nameFieldStringValue = ((studyFile ?? listFile)?.deletingPathExtension().lastPathComponent ?? "Bible Study") + ".vstudy"
        panel.message = "Save an editable study with references, settings, notes for the listed verses, all current word lists, and backgrounds. Use Export to share a finished copy."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        saveStudy(to: url)
    }

    func saveStudy(to url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            guard let bibleFolder, bible != nil else { throw AppFailure("Load a Bible before saving a study.") }
            var snapshot = options
            let references = Set(listVerses().map(\.reference))
            snapshot.verseNotes = options.verseNotes.filter { references.contains($0.key) }
            snapshot.listExclusions = options.listExclusions.filter { references.contains($0.key) }
            snapshot.listAdditions = options.listAdditions.filter { references.contains($0.key) }
            snapshot.markPhrases = markPhrases
            var images = [String: Data]()
            for name in [options.backgroundImage, options.backBackgroundImage].compactMap({ $0 }) {
                guard let image = backgroundStore.url(for: name) else { throw AppFailure("Invalid background image.") }
                images[name] = try Data(contentsOf: image)
            }
            let now = Date()
            let study = StudyFile(version: 1, created: studyCreated ?? now, modified: now,
                                  references: input, translation: translation?.rawValue,
                                  customFolder: translation == nil ? bibleFolder.lastPathComponent : nil,
                                  options: snapshot, content: content.rawValue, format: format.rawValue,
                                  filename: filename, limitVerses: limitVerses, verseLimit: verseLimit,
                                  limitComparesWholeList: limitComparesWholeList,
                                  longestPhraseMinimum: longestPhraseMinimum, backgrounds: images)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            try encoder.encode(study).write(to: url, options: .atomic)
            studyFile = url
            studyCreated = study.created
            listFile = nil
            remember(url)
            error = ""
            status = "Saved \(url.lastPathComponent)"
        } catch {
            self.error = "Couldn’t save \(url.lastPathComponent). \(error.localizedDescription)"
        }
    }

    func openStudy(at url: URL) {
        guard exportTask == nil else {
            error = "Finish exporting or printing before opening a study."
            return
        }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let study = try StudyFile.read(url)
            guard let content = ExportContent(rawValue: study.content),
                  let format = ExportKind(rawValue: study.format), content.formats.contains(format),
                  (1...Self.maximumVerseLimit).contains(study.verseLimit),
                  ComparisonUnit.phraseLengths.contains(study.longestPhraseMinimum),
                  Set(study.options.wordLists.map(\.id)).count == study.options.wordLists.count else {
                throw AppFailure("Invalid study settings.")
            }
            let builtIn = study.translation.flatMap(Translation.init(rawValue:))
            if let raw = study.translation {
                guard let folder = builtIn?.folder(), FileManager.default.fileExists(atPath: folder.path) else {
                    throw AppFailure("The \(raw) translation is unavailable.")
                }
            } else {
                guard let name = study.customFolder, translation == nil, bible != nil,
                      bibleFolder?.lastPathComponent == name else {
                    throw AppFailure("Choose the custom Bible folder “\(study.customFolder ?? "")” first, then reopen the study.")
                }
            }
            var restored = try study.restoredOptions(in: backgroundStore)
            restored.wordLists = WordList.removingStrayEntries(restored.wordLists)
            restored.adoptSavedListChoice()
            beginStudy()
            studyFile = url
            studyCreated = study.created
            listFile = nil
            input = study.references
            options = restored
            self.content = content
            self.format = format
            filename = study.filename
            markPhrases = restored.markPhrases
            longestPhraseMinimum = study.longestPhraseMinimum
            verseLimit = study.verseLimit
            limitComparesWholeList = study.limitComparesWholeList
            limitVerses = study.limitVerses
            undoManager?.removeAllActions()
            remember(url)
            error = ""
            if let builtIn, translation != builtIn {
                use(builtIn)
                comparesAfterLoading = true
            } else {
                compare()
            }
        } catch {
            self.error = "Couldn’t open \(url.lastPathComponent). \(error.localizedDescription)"
        }
    }
}
