import Testing
import Foundation
@testable import Bible_Verse_Comparer

@Suite("Search the Bible")
struct BibleSearchTests {
    static let search = BibleSearch(bundledBible)

    private func references(_ result: BibleSearch.Result) -> [String] { result.hits.map(\.verse.reference) }

    @Test func queriesAreKeyedLikeVerses() {
        #expect(BibleSearch.terms("God’s, love!") == [.word("god's"), .word("love")])
        #expect(BibleSearch.terms("lov* water") == [.prefix("lov"), .word("water")])
        #expect(BibleSearch.terms("  ").isEmpty)
    }

    @Test func allWordsNeedsEveryWord() {
        let result = Self.search.search("Jesus wept", match: .allWords, scope: .wholeBible)
        #expect(references(result).contains("John 11:35"))
        #expect(result.hits.allSatisfy { hit in
            let words = Set(Comparison.words(in: hit.verse.text).map(\.key))
            return words.contains("jesus") && words.contains("wept")
        })
        let any = Self.search.search("Jesus wept", match: .anyWord, scope: .wholeBible)
        #expect(any.total > result.total)
    }

    @Test func phraseNeedsTheWordsInOrder() {
        let result = Self.search.search("in the beginning", match: .phrase, scope: .wholeBible)
        #expect(references(result).first == "Genesis 1:1")
        #expect(references(result).contains("John 1:1"))
        // "the beginning in" is the same words out of order.
        let shuffled = Self.search.search("beginning the in", match: .phrase, scope: .wholeBible)
        #expect(!references(shuffled).contains("Genesis 1:1"))
    }

    @Test func scopeLimitsTheBooks() {
        let old = references(Self.search.search("in the beginning", match: .phrase, scope: .oldTestament))
        let new = references(Self.search.search("in the beginning", match: .phrase, scope: .newTestament))
        let john = references(Self.search.search("in the beginning", match: .phrase, scope: .book("john")))
        #expect(old.contains("Genesis 1:1") && !old.contains("John 1:1"))
        #expect(new.contains("John 1:1") && !new.contains("Genesis 1:1"))
        #expect(!john.isEmpty && john.allSatisfy { $0.hasPrefix("John ") })
    }

    @Test func resultsAreInBibleOrder() {
        let result = Self.search.search("faith", match: .allWords, scope: .wholeBible)
        let positions = result.hits.map { Canon.position(ofBook: bookKey($0.verse.book)) ?? -1 }
        #expect(!positions.contains(-1))
        #expect(positions == positions.sorted())
        #expect(Self.search.books.first?.name == "Genesis" && Self.search.books.last?.name == "Revelation")
    }

    @Test func prefixMatchesWordBeginnings() throws {
        let result = Self.search.search("lov*", match: .allWords, scope: .book("john"))
        let verse = try #require(result.hits.first { $0.verse.reference == "John 3:16" })
        let text = verse.verse.text as NSString
        #expect(verse.matched.map { text.substring(with: $0) } == ["loved"])
    }

    @Test func manyResultsAreCountedBeyondTheLimit() {
        let result = Self.search.search("the", match: .allWords, scope: .wholeBible, limit: 10)
        #expect(result.hits.count == 10)
        #expect(result.total > 20_000)
    }

    @Test func consecutiveVersesBecomeRanges() {
        let verses = bundledBible.select("John 3:16-18\nJohn 3:20\nGenesis 1:1\nJohn 4:1").verses
        #expect(BibleSearch.referenceLines(verses) == ["John 3:16–18", "John 3:20", "Genesis 1:1", "John 4:1"])
        // A range written this way reads back as the same verses.
        #expect(bundledBible.select(BibleSearch.referenceLines(verses).joined(separator: "\n")).verses.map(\.reference) == verses.map(\.reference))
    }

    @MainActor @Test func addingSkipsListedVersesAndUndoes() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.undoManager = undo
        model.input = "John 3:16"
        let found = bundledBible.select("John 3:16-18\nGenesis 1:1").verses
        undo.beginUndoGrouping()
        #expect(model.addToList(found) == 3)
        undo.endUndoGrouping()
        #expect(model.input == "John 3:16\nJohn 3:17–18\nGenesis 1:1")
        #expect(model.addToList(found) == 0)
        undo.undo()
        #expect(model.input == "John 3:16")
        let index = await model.bibleSearch()
        #expect(index != nil)
        await model.finishPendingWork()
    }
}
