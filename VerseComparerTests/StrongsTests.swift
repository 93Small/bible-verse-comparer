import Testing
import Foundation
@testable import Bible_Verse_Comparer

@Suite("Strong's numbers")
struct StrongsTests {
    private func strongs() throws -> StrongsIndex { try #require(StrongsIndex.shared) }

    @Test func everyVerseOfTheKJVHasNumbersForItsWords() throws {
        let index = try strongs()
        var covered = 0
        for verse in bundledBible.verses {
            let words = Comparison.words(in: verse.text)
            if index.numbers(for: verse, wordCount: words.count) != nil { covered += 1 }
        }
        #expect(covered == bundledBible.verses.count)
    }

    @Test func numbersFollowTheOriginalWord() throws {
        // John 21:15 asks "lovest thou me" with agapaō (G25); 21:17 with phileō (G5368).
        let verses = bundledBible.select("John 21:15\nJohn 21:17").verses
        let comparison = Comparison(verses, matching: .strongs, strongs: try strongs())
        let first = try #require(comparison.verses[0].words.first { $0.form == "lovest" })
        let third = try #require(comparison.verses[1].words.first { $0.form == "lovest" })
        #expect(first.key == "G25" && third.key == "G5368")
        #expect(comparison.key(of: "lovest", inVerse: 0) == "G25")
        #expect(comparison.key(of: "lovest", inVerse: 1) == "G5368")
        // By spelling they're one word (21:17 asks twice).
        #expect(Comparison(verses).counts["lovest"] == 3)
        // Peter's answer "I love thee" is phileō each time: once in 21:15, then 21:17's two questions and answer.
        #expect(comparison.counts["G25"] == 1 && comparison.counts["G5368"] == 4)
    }

    @Test func differentEnglishWordsForOneGreekWordAreOneWord() throws {
        // "Charity" in 1 Corinthians 13:4 and "love" in 1 John 4:8 both translate agapē (G26).
        let verses = bundledBible.select("1 Corinthians 13:4\n1 John 4:8").verses
        let comparison = Comparison(verses, matching: .strongs, strongs: try strongs())
        #expect(comparison.verses[0].words.first { $0.form == "charity" }?.key == "G26")
        #expect(comparison.verses[1].words.last { $0.form == "love" }?.key == "G26")
        let entry = try #require(Concordance(comparison).entries.first { $0.word.contains("(G26 ") })
        #expect(entry.word == "love, charity (G26 ἀγάπη agápē)")
        #expect(entry.verses.count == 2)
    }

    @Test func theDictionaryHasEveryNumberTheKJVUses() throws {
        let lexicon = try #require(StrongsLexicon.shared)
        #expect(lexicon.count > 14_000)
        let index = try strongs()
        var missing = Set<String>()
        for verse in bundledBible.verses {
            let count = Comparison.words(in: verse.text).count
            for key in index.numbers(for: verse, wordCount: count) ?? [] {
                guard let key else { continue }
                for number in key.split(separator: "+") where lexicon.entry(String(number)) == nil { missing.insert(String(number)) }
            }
        }
        #expect(missing.isEmpty, "No dictionary entry for \(missing.sorted().prefix(10))")
    }

    @Test func theDictionaryGivesTheOriginalWordAndMeaning() throws {
        let lexicon = try #require(StrongsLexicon.shared)
        let love = try #require(lexicon.entry("G26"))
        #expect(love.lemma == "ἀγάπη" && love.transliteration == "agápē")
        #expect(love.definition.hasPrefix("love, i.e. affection"))
        #expect(lexicon.entry("H7225")?.lemma == "רֵאשִׁית")
        // G2316's definition starts in the source's derivation field; it's put back together.
        #expect(lexicon.entry("G2316")?.definition.hasPrefix("a deity") == true)
        #expect(lexicon.entries(forKey: "G3588+G2316").map(\.lemma) == ["ὁ", "θεός"])
        #expect(StrongsIndex.display("G3588+G2316", lexicon: lexicon) == "G3588 ὁ ho, G2316 θεός theós")
        #expect(StrongsIndex.display("G25", lexicon: nil) == "G25")
        #expect(lexicon.entry("G99999") == nil)
    }

    @Test func phrasesMatchByTheOriginalWords() throws {
        // "faith and love" and "faith and charity" translate the same Greek words (G4102, G26).
        let verses = bundledBible.select("1 Thessalonians 5:8\n1 Timothy 2:15").verses
        func phrases(_ matching: WordMatching) -> [String] {
            let comparison = Comparison(verses, unit: .longestPhrases(minimum: 2), matching: matching, strongs: StrongsIndex.shared)
            return comparison.sharedRuns(in: 1).map { comparison.verses[1].words[$0.words].map(\.text).joined(separator: " ") }
        }
        #expect(phrases(.exact) == ["faith and"])
        #expect(phrases(.strongs) == ["faith and charity and"])
    }

    @Test func untaggedWordsKeepTheirSpelling() throws {
        let comparison = Comparison(bundledBible.select("Genesis 1:1").verses, matching: .strongs, strongs: try strongs())
        let words = comparison.verses[0].words
        #expect(words.first { $0.form == "the" }?.key == "the")
        #expect(words.first { $0.form == "beginning" }?.key == "H7225")
        #expect(StrongsIndex.isNumber("H7225") && StrongsIndex.isNumber("G3588+G2316") && !StrongsIndex.isNumber("god"))
    }

    @Test func otherTextsAreMatchedBySpelling() throws {
        // A verse whose words don't line up with the numbers (another Bible's text) is left by spelling.
        let changed = Verse(book: "John", chapter: 3, number: 16, text: "For God so loved the world")
        let comparison = Comparison([changed], matching: .strongs, strongs: try strongs())
        #expect(comparison.verses[0].words.allSatisfy { $0.key == $0.form })
    }

    @MainActor @Test func onlyTheKJVHasThem() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.input = "John 21:15-17"
        model.options.wordMatching = .strongs
        model.compare()
        await model.finishPendingWork()
        #expect(model.activeMatching == .strongs)
        #expect(model.comparison?.counts["G5368"] != nil)
        model.use(.asv)
        await model.finishPendingWork()
        #expect(!model.strongsAvailable && model.activeMatching == .exact)
        #expect(model.comparison?.matching == .exact)
        model.use(.kjv)
        await model.finishPendingWork()
    }
}
