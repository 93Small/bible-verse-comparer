import Testing
import Foundation
@testable import Bible_Verse_Comparer

@Suite("Related verses (Treasury of Scripture Knowledge)")
struct RelatedVersesTests {
    private func treasury() throws -> TreasuryOfScripture { try #require(TreasuryOfScripture.shared) }

    @Test func entriesFollowTheVerse() throws {
        let entries = try treasury().entries(for: "Genesis 1:1")
        #expect(entries.first?.word == "beginning")
        #expect(entries.first?.references.contains("John 1:1-3") == true)
        #expect(try treasury().entries(for: "Not 1:1").isEmpty)
    }

    @Test func everyReferenceIsAKJVVerse() throws {
        // The converter leaves out references that don't exist; every one left reads cleanly.
        var references = Set<String>()
        for verse in bundledBible.verses { for entry in try treasury().entries(for: verse.reference) { references.formUnion(entry.references) } }
        #expect(references.count > 45_000)   // 49,773 distinct references
        let failing = references.filter { !bundledBible.select($0).errors.isEmpty }
        #expect(failing.isEmpty, "\(failing.prefix(10))")
    }

    @Test func damagedFileIsRefused() throws {
        let url = try #require(Bundle.main.resourceURL).appendingPathComponent("TSK/TSK.bin")
        let data = try Data(contentsOf: url)
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("TSK-\(UUID().uuidString).bin")
        defer { try? FileManager.default.removeItem(at: copy) }
        for damaged in [data.prefix(data.count / 2), data.dropFirst(4), data + Data([0])] {
            try Data(damaged).write(to: copy)
            #expect(throws: AppFailure.self) { try TreasuryOfScripture(contentsOf: copy) }
        }
    }

    @Test func suggestionsGivenForMoreVersesComeFirst() throws {
        let listed = bundledBible.select("John 3:16\nRomans 5:8").verses
        let suggestions = try treasury().suggestions(for: listed, in: bundledBible)
        #expect(!suggestions.isEmpty)
        // Both verses point to 1 John 4:9-10 ("God… loved"), so it ranks above ones only one gives.
        let shared = try #require(suggestions.first { $0.verses.map(\.reference).contains("1 John 4:10") })
        #expect(shared.sources.count == 2)
        #expect(suggestions.first?.sources.count == 2)
        let counts = suggestions.map(\.sources.count)
        #expect(counts == counts.sorted(by: >))
        // Listed verses are never suggested back.
        #expect(!suggestions.contains { $0.verses.allSatisfy { listed.map(\.reference).contains($0.reference) } })
        #expect(shared.reason.hasPrefix("Linked from “"))
    }

    @MainActor @Test func addingSuggestionsAddsToTheList() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.input = "Genesis 1:1"
        let suggestions = try #require(await model.relatedVerses())
        let first = try #require(suggestions.first)
        #expect(model.addToList(first.verses) == first.verses.count)
        #expect(model.input.hasPrefix("Genesis 1:1\n"))
        #expect(model.input.contains(first.verses[0].reference))
    }
}
