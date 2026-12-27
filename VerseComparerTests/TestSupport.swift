import Testing
import Foundation
import AppKit
import PDFKit
@testable import Bible_Verse_Comparer

/// Removes a test's settings and the file they were saved in. Removing the settings alone leaves an
/// empty file behind in the app's Preferences folder, and thousands of test runs add up.
func forgetDefaults(_ name: String) {
    _ = sweptOldTestDefaults
    UserDefaults(suiteName: name)?.removePersistentDomain(forName: name)
    try? FileManager.default.removeItem(at: testPreferences.appendingPathComponent("\(name).plist"))
}

private let testPreferences = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Preferences")

/// Once per test run, removes test settings files more than ten minutes old: a model can save its
/// settings once more as it closes, just after its test cleaned up, so a few would otherwise stay.
/// Newer files may belong to tests still running, so they're left alone.
private let sweptOldTestDefaults: Void = {
    let manager = FileManager.default
    let cutoff = Date().addingTimeInterval(-600)
    let files = (try? manager.contentsOfDirectory(at: testPreferences, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
    for file in files where file.lastPathComponent.hasPrefix("VerseComparerTests-") && file.pathExtension == "plist" {
        let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        if modified < cutoff { try? manager.removeItem(at: file) }
    }
}()

/// The bundled KJV, loaded once and shared (Bible is immutable). Tests run hosted in the app, so Bundle.main is the app bundle.
let bundledBible: Bible = {
    guard let folder = Bundle.main.resourceURL?.appendingPathComponent("Bible Books") else { fatalError("Missing app resources") }
    do { return try Bible(folder: folder) } catch { fatalError("Bundled Bible failed to load: \(error)") }
}()

extension Options {
    /// Default settings with shared phrases' earlier look (colored, plain, unnumbered), for tests of phrase
    /// colors, styles and references that don't depend on the phrase defaults.
    static var classicPhrases: Options {
        var options = Options()
        options.phraseMarking = .legacy
        return options
    }

    /// The earlier phrase-only view: words unmarked, shared phrases in text colors.
    static var phrasesInText: Options {
        var options = Options.classicPhrases
        options.markWords = false
        options.phraseMarking.colorStyle = .text
        return options
    }
}

extension Data {
    /// This JSON object without `key` (for settings saved before that setting existed).
    func withoutKey(_ key: String) -> Data {
        guard var object = (try? JSONSerialization.jsonObject(with: self)) as? [String: Any] else { return self }
        object[key] = nil
        return (try? JSONSerialization.data(withJSONObject: object)) ?? self
    }
}

extension Options {
    /// The settings a fresh app starts with: the defaults, with phrase marking following the app's
    /// "Mark: Shared phrases" checkbox, which starts off.
    static var appDefaults: Options {
        var options = Options()
        options.markPhrases = false
        return options
    }
}
