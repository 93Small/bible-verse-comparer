import Testing
import Foundation
@testable import Bible_Verse_Comparer

@Suite("Built-in translations")
struct TranslationTests {
    /// Each translation loaded once (Bible is immutable).
    static let bibles: [Translation: Bible] = Dictionary(uniqueKeysWithValues: Translation.allCases.map { translation in
        guard let folder = translation.folder() else { fatalError("No folder for \(translation)") }
        do { return (translation, try Bible(folder: folder)) } catch { fatalError("\(translation) failed to load: \(error)") }
    })

    @Test(arguments: Translation.allCases)
    func loadsEveryBook(_ translation: Translation) throws {
        let bible = try #require(Self.bibles[translation])
        #expect(bible.books.count == 66)
        // The ASV and BSB leave out 16 verses the KJV has (see ABOUT THESE TRANSLATIONS).
        #expect(bible.verses.count == ([.asv, .bsb].contains(translation) ? 31_086 : 31_102))
        // Book names are the KJV's, so references and completion work the same in every translation.
        #expect(Set(bible.verses.map(\.book)) == Set(bundledBible.verses.map(\.book)))
        #expect(bible.select("1 Sam 3:10\nRev 22:21\nJohn 3:16").errors.isEmpty)
        #expect(bible.verses.allSatisfy { !$0.text.isEmpty })
        // The converted translations' markup is gone. (The KJV is as it ships; Exodus 32:32 has "sin--;".)
        if translation != .kjv {
            #expect(bible.verses.allSatisfy { !$0.text.contains("`") && !$0.text.contains("--") && !$0.text.contains("[") })
        }
        #expect(Translation.at(translation.folder()) == translation)
    }

    @Test func translationsDiffer() throws {
        let texts = try Translation.allCases.map { try #require(Self.bibles[$0]?.select("John 3:16").verses.first?.text) }
        #expect(Set(texts).count == Translation.allCases.count)
        #expect(texts[Translation.allCases.firstIndex(of: .ylt)!].contains("age-during"))
    }

    @Test func aRangeAroundALeftOutVerseStillWorks() throws {
        let asv = try #require(Self.bibles[.asv])
        #expect(asv.select("Matthew 17:20-22").verses.map(\.reference) == ["Matthew 17:20", "Matthew 17:22"])
        #expect(!asv.select("Matthew 17:21").errors.isEmpty)
    }

    @MainActor @Test func choiceIsRememberedAndReset() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        #expect(model.translation == .kjv)
        model.input = "John 3:16"
        model.compare()
        await model.finishPendingWork()

        model.use(.ylt)
        await model.finishPendingWork()
        #expect(model.translation == .ylt)
        #expect(model.bibleFolderLabel == "YLT (built in)")
        // The list is compared again in the new translation.
        #expect(model.comparison?.verses.first?.verse.text.contains("age-during") == true)

        let relaunched = AppModel(defaults: defaults)
        await relaunched.finishPendingWork()
        #expect(relaunched.translation == .ylt)

        relaunched.restoreDefaults()
        await relaunched.finishPendingWork()
        #expect(relaunched.translation == .kjv)
        #expect(defaults.string(forKey: AppModel.Key.translation) == nil)
    }
}
