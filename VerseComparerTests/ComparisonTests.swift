import Testing
import Foundation
import AppKit
import PDFKit
@testable import Bible_Verse_Comparer

@Suite("Word comparison")
struct ComparisonTests {
    /// Results from the original JavaScript version of the app, which the comparison must match.
    static let fixtures: [(verses: [String], prefixes: [Int], suffixes: [Int], counts: [String: Int])] = [
        (["For God loved the world.", "For God sent his Son.", "Herein is love."], [3, 3, 1], [1, 1, 1],
         ["for": 2, "god": 2, "loved": 1, "the": 1, "world": 1, "sent": 1, "his": 1, "son": 1, "herein": 1, "is": 1, "love": 1]),
        (["The same words.", "The same words."], [3, 3], [3, 3], ["the": 2, "same": 2, "words": 2]),
        (["One", "One two"], [1, 2], [1, 1], ["one": 2, "two": 1]),
        (["John’s words, are true.", "John's words remain.", "True words!"], [3, 3, 1], [1, 1, 1],
         ["john's": 2, "words": 3, "are": 1, "true": 2, "remain": 1]),
        (["Blue green red black black.", "Green red black.", "Red black."], [1, 1, 1], [2, 3, 2],
         ["blue": 1, "green": 2, "red": 3, "black": 4]),
        (["", "A word."], [0, 1], [0, 1], ["a": 1, "word": 1]),
    ]

    @Test func matchesBrowserVersionFixtures() {
        for fixture in Self.fixtures {
            let verses = fixture.verses.enumerated().map { i, text in Verse(book: "Test", chapter: 1, number: i + 1, text: text) }
            let comparison = Comparison(verses)
            #expect(comparison.verses.map(\.prefix) == fixture.prefixes, "\(fixture.verses)")
            #expect(comparison.verses.map(\.suffix) == fixture.suffixes, "\(fixture.verses)")
            #expect(comparison.counts == fixture.counts, "\(fixture.verses)")
        }
    }
}

@Suite("Comparing phrases")
struct PhraseComparisonTests {
    /// Verses 1 and 2 share "In the beginning"; verses 1 and 3 share "the Word".
    static let verses = [
        Verse(book: "Test", chapter: 1, number: 1, text: "In the beginning was the Word."),
        Verse(book: "Test", chapter: 1, number: 2, text: "In the beginning God created."),
        Verse(book: "Test", chapter: 1, number: 3, text: "The Word was God."),
    ]

    @Test func wordModeHasNoPhraseMarks() {
        #expect(Comparison(Self.verses).phraseMarks.isEmpty)
    }

    @Test func longestSharedPhrasesNeedNoLength() {
        let comparison = Comparison(Self.verses, unit: .longestPhrases())
        let marks = comparison.phraseMarks[0]
        #expect(marks.map(\.count) == [2, 2, 2, 1, 2, 2])
        #expect(marks[0].others == [1], "“In the beginning” is shared with verse 2")
        #expect(marks[5].others == [2], "“the Word” is shared with verse 3")
        #expect(comparison.phraseMarks[2].map(\.count) == [2, 2, 1, 1])
    }

    /// The longest run wins over a shorter one inside it: "in the beginning" (3 verses share "in the",
    /// but only 2 continue with "beginning").
    @Test func longestRunIsCountedExactly() {
        let comparison = Comparison([
            Verse(book: "Test", chapter: 1, number: 1, text: "In the beginning was light."),
            Verse(book: "Test", chapter: 1, number: 2, text: "In the beginning God."),
            Verse(book: "Test", chapter: 1, number: 3, text: "In the end."),
        ], unit: .longestPhrases())
        #expect(comparison.phraseMarks[0].prefix(3).map(\.count) == [2, 2, 2])
        #expect(comparison.phraseMarks[2].prefix(2).map(\.count) == [3, 3], "verse 3 only shares “in the”, with both others")
        #expect(comparison.phraseMarks[2][0].others == [0, 1])
    }

    @Test func sharedRunsAreColoredWithOneReferenceAndMarker() {
        var options = Options.phrasesInText
        options.phraseMarking.countMarkers = true
        let documents = Documents(comparison: Comparison(Self.verses, unit: .longestPhrases()), options: options)
        let runs = documents.verse(0)
        let words = runs.filter { !$0.subscripted && !$0.superscripted && $0.text.rangeOfCharacter(from: .letters) != nil }
        #expect(words.map(\.color) == [.phraseTwice, .phraseTwice, .phraseTwice, .black, .phraseTwice, .phraseTwice], "unshared words aren't colored")
        #expect(runs.compactMap(\.target) == [1, 2], "one reference after each run")
        #expect(runs.filter(\.superscripted).map(\.text) == ["2", "2"], "one marker after each run; unshared text is unmarked")
        #expect(documents.legend().first?.text == "Shared phrases: ")
        #expect(!documents.legend().contains { $0.text == "once" }, "no color for unshared phrases")
    }
}

extension PhraseComparisonTests {
    /// "Alpha beta" in `count` verses, each followed by a word of its own.
    static func repeated(_ count: Int) -> Comparison {
        Comparison((1...count).map { Verse(book: "Test", chapter: 1, number: $0, text: "Alpha beta own\($0).") }, unit: .longestPhrases())
    }

    @Test func phrasesUsedFourTimesAreColoredWithReferences() {
        var options = Options.phrasesInText
        options.phraseMarking.countMarkers = true
        let documents = Documents(comparison: Self.repeated(4), options: options)
        let runs = documents.verse(0)
        #expect(runs.first { $0.text == "Alpha" }?.color == .phraseFourTimes)
        #expect(runs.filter(\.superscripted).map(\.text) == ["4"])
        #expect(runs.compactMap(\.target) == [1, 2, 3])
        #expect(documents.legend().contains { $0.text == "four times" })
    }

    @Test func phraseColoringStopsAtFive() {
        var options = Options.phrasesInText
        options.phraseMarking.countMarkers = true
        let runs = Documents(comparison: Self.repeated(5), options: options).verse(0)
        #expect(runs.first { $0.text == "Alpha" }?.color == .black)
        #expect(!runs.contains { $0.superscripted })
        #expect(runs.compactMap(\.target).isEmpty)
    }

    /// Word comparisons still stop at four.
    @Test func wordsUsedFourTimesStayBlack() {
        let comparison = Comparison((1...4).map { Verse(book: "Test", chapter: 1, number: $0, text: "Alpha own\($0).") })
        #expect(Documents(comparison: comparison, options: Options()).verse(0).first { $0.text == "Alpha" }?.color == .black)
    }
}

@Suite("Minimum length for longest shared phrases")
struct LongestPhraseMinimumTests {
    @Test func shorterSharedRunsAreIgnored() {
        let verses = PhraseColorFallbackTests.longest.verses.map(\.verse)
        // "And the LORD said" (4 words, twice) and "the LORD" (2 words, three times).
        let atLeastTwo = Comparison(verses, unit: .longestPhrases(minimum: 2))
        #expect(atLeastTwo.phraseMarks[2].map(\.count) == [1, 3, 3], "“the LORD” counts with the default minimum")
        let atLeastThree = Comparison(verses, unit: .longestPhrases(minimum: 3))
        #expect(atLeastThree.phraseMarks[0].map(\.count) == [2, 2, 2, 2], "the four-word phrase still counts")
        #expect(atLeastThree.phraseMarks[2].allSatisfy { $0 == .unshared }, "“the LORD” is too short to count")
        // With "the LORD" ignored there's no shorter phrase to fall back on.
        var options = Options.phrasesInText
        options.phraseMarking.colorTwice = false
        #expect(Documents(comparison: atLeastThree, options: options).verse(0).filter { $0.text == "LORD" }.allSatisfy { $0.color == .black })
        let atLeastFive = Comparison(verses, unit: .longestPhrases(minimum: 5))
        #expect(atLeastFive.phraseMarks.allSatisfy { $0.allSatisfy { $0 == .unshared } })
    }

    @Test func theConcordanceUsesTheMinimumToo() {
        let concordance = Concordance(Comparison(PhraseConcordanceTests.verses, unit: .longestPhrases(minimum: 3)))
        #expect(concordance.entries.map(\.word) == ["in the beginning"], "“God created” is only two words")
    }
}
