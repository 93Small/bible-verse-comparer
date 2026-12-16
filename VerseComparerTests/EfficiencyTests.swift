import Foundation
import Testing
@testable import Bible_Verse_Comparer

/// Checks that keep the memory and work savings from slipping back. Times are measured by
/// Tools/benchmark.sh in an optimized build; these use sizes, which hold in any build.
@Suite("Efficiency")
struct EfficiencyTests {
    @Test func searchIndexStaysSmall() {
        // About 15 MB for the KJV; keeping three strings per word took 135 MB.
        let bytes = BibleSearch(bundledBible).storedBytes
        #expect(bytes > 5_000_000)
        #expect(bytes < 30_000_000, "\(bytes) bytes")
    }

    @Test func treasuryStaysSmall() throws {
        // About 4 MB; reading the references as text took 33 MB.
        let bytes = try #require(TreasuryOfScripture.shared).storedBytes
        #expect(bytes > 1_000_000)
        #expect(bytes < 10_000_000, "\(bytes) bytes")
    }

    /// The phrase index of a list cut short counts only the verses shown, like one of just those verses.
    @Test func phraseIndexOfAShortenedListCountsTheShownVerses() {
        let verses = bundledBible.select("Psalms 136\nPsalms 118").verses
        func entries(_ concordance: Concordance) -> [String] {
            concordance.entries.map { "\($0.word) \($0.count) \($0.verses.map { "\($0.verse)x\($0.times)" })" }.sorted()
        }
        let full = Comparison(verses, unit: .longestPhrases())
        let shortened = Comparison(verses, outputLimit: 26, unit: .longestPhrases())
        let alone = Comparison(Array(verses.prefix(26)), unit: .longestPhrases())
        #expect(entries(Concordance(shortened, phrases: true)) == entries(Concordance(alone, phrases: true)))
        #expect(entries(Concordance(full, phrases: true)) != entries(Concordance(alone, phrases: true)))
        // "for his mercy endureth for ever" ends all 26 verses of Psalm 136.
        #expect(Concordance(alone, phrases: true).entries.contains { $0.word == "for his mercy endureth for ever" && $0.count == 26 })
    }

    @MainActor @Test func memoryPressureFreesTheSearchIndex() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        let first = try #require(await model.bibleSearch())
        #expect(model.searchCache === first)
        AppModel.freeRebuildableMemory()
        #expect(model.searchCache == nil)
        // Built again the next time it's needed.
        let second = try #require(await model.bibleSearch())
        #expect(second.search("jesus wept", match: .phrase, scope: .wholeBible, wordForms: false).total == 1)
    }
}
