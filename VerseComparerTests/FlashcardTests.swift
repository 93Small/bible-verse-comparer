import Testing
import Foundation
import AppKit
import PDFKit
@testable import Bible_Verse_Comparer

struct PhraseFlashcardTests {
    /// "In the beginning" is shared by verses 1 and 2, "the Word" by verses 1 and 3.
    static let verses = [
        Verse(book: "Test", chapter: 1, number: 1, text: "In the beginning was the Word."),
        Verse(book: "Test", chapter: 1, number: 2, text: "In the beginning God created."),
        Verse(book: "Test", chapter: 1, number: 3, text: "The Word was God."),
        Verse(book: "Test", chapter: 1, number: 4, text: "Grace and peace be yours."),
        Verse(book: "Test", chapter: 1, number: 5, text: "Grace and peace from above."),
        Verse(book: "Test", chapter: 1, number: 6, text: "Grace and peace abound."),
    ]

    /// Options with a Shared phrases side using only the given counts.
    static func phraseOptions(front: CardContent = .sharedPhrases, back: CardContent = .verseReference, _ counts: Int...) -> Options {
        var options = Options.classicPhrases
        options.cardFrontContent = front
        options.cardBackContent = back
        var chosen = CardPhraseCounts(2, 3, 4, 5, 6, 7, 8)
        for choice in CardPhraseCounts.choices { chosen[keyPath: choice.path] = counts.contains(choice.count) }
        options.cardPhraseCounts = chosen
        return options
    }

    @Test func phraseOnTheFrontMakesOneCardPerPhrase() {
        let options = Self.phraseOptions(2)
        let documents = Documents(comparison: Comparison(Self.verses, unit: .longestPhrases()), options: options)

        #expect(documents.flashcards.compactMap { $0.focusPhrase?.text } == ["In the beginning", "the Word"])
        #expect(documents.flashcards.map(\.verseIndices) == [[0, 1], [0, 2]])
        #expect(documents.flashcards.map { documents.card(.sharedPhrases, flashcard: $0).map(\.text).joined() } == ["In the beginning", "the Word"])
        #expect(documents.card(.verseReference, flashcard: documents.flashcards[1]).map(\.text).joined() == "Test 1:1\nTest 1:3")
        #expect(documents.card(.sharedPhrases, flashcard: documents.flashcards[0]).first?.background == .phraseTwice)
    }

    @Test func phraseOnTheBackAndOtherCounts() {
        var options = Self.phraseOptions(front: .verseReference, back: .sharedPhrases, 3)
        let comparison = Comparison(Self.verses, unit: .longestPhrases())
        let documents = Documents(comparison: comparison, options: options)

        // "Grace and peace" opens verses 4 to 6.
        #expect(documents.flashcards.compactMap { $0.focusPhrase?.key } == ["grace and peace"])
        #expect(documents.flashcards[0].verseIndices == [3, 4, 5])
        #expect(documents.card(.sharedPhrases, flashcard: documents.flashcards[0]).map(\.text).joined() == "Grace and peace")
        #expect(documents.card(.verseReference, flashcard: documents.flashcards[0]).map(\.text).joined() == "Test 1:4\nTest 1:5\nTest 1:6")

        options.cardPhraseCounts = CardPhraseCounts(4)
        #expect(Documents(comparison: comparison, options: options).flashcards.isEmpty)
        options.cardPhraseCounts = Self.phraseOptions().cardPhraseCounts
        #expect(Documents(comparison: comparison, options: options).flashcards.isEmpty, "no counts chosen, no cards")
    }

    /// The counts combine freely: twice and three times together, or all three (the default).
    @Test func phraseCountsCombine() {
        let comparison = Comparison(Self.verses, unit: .longestPhrases())
        let both = Documents(comparison: comparison, options: Self.phraseOptions(2, 3))
        #expect(both.flashcards.compactMap { $0.focusPhrase?.text } == ["In the beginning", "the Word", "Grace and peace"])
        #expect(both.flashcards.compactMap { $0.focusPhrase?.count } == [2, 2, 3])
        #expect(both.card(.sharedPhrases, flashcard: both.flashcards[2]).first?.background == .phraseThreeTimes)
        #expect(both.card(.sharedPhrases, index: 0).map(\.text).joined() == "In the beginning\nthe Word")

        var options = Options.classicPhrases
        options.cardFrontContent = .sharedPhrases
        #expect(options.cardPhraseCounts == CardPhraseCounts(2, 3, 4), "twice to 4 times on by default, 5 to 8 off")
        #expect(Documents(comparison: comparison, options: options).flashcards.count == 3)
        let threeOnly = Documents(comparison: comparison, options: Self.phraseOptions(3, 4))
        #expect(threeOnly.flashcards.compactMap { $0.focusPhrase?.text } == ["Grace and peace"])
    }

    /// With Shared phrases marking off, phrase sides still list the phrases, but plain: no color,
    /// highlight, style or count number.
    @Test func phraseSidesArePlainWithPhraseMarkingOff() {
        var options = Self.phraseOptions(2, 3)
        options.phraseMarking.styleTwice = CountStyle(bold: true, italic: true, underline: true)
        options.phraseMarking.countMarkers = true
        options.markPhrases = false
        let documents = Documents(comparison: Comparison(Self.verses, unit: .longestPhrases()), options: options)
        #expect(documents.flashcards.compactMap { $0.focusPhrase?.text } == ["In the beginning", "the Word", "Grace and peace"])
        for card in documents.flashcards {
            let runs = documents.card(.sharedPhrases, flashcard: card)
            #expect(runs.allSatisfy { $0.color == .black && $0.background == nil && !$0.bold && !$0.italic && !$0.thickUnderline && !$0.superscripted })
        }
        #expect(documents.card(.sharedPhrases, index: 0).allSatisfy { $0.background == nil && !$0.bold }, "a verse's phrase list too")

        options.markPhrases = true
        let marked = Documents(comparison: Comparison(Self.verses, unit: .longestPhrases()), options: options)
        let first = marked.card(.sharedPhrases, flashcard: marked.flashcards[0])
        #expect(first.first?.background == .phraseTwice && first.first?.bold == true && first.contains { $0.superscripted }, "on, they're styled")
    }

    @Test func phraseCardsNeedAPhraseComparison() {
        #expect(Documents(comparison: Comparison(Self.verses), options: Self.phraseOptions(2)).flashcards.isEmpty)
    }

    @Test func phraseSideOnAVerseCardListsThatVersesPhrases() {
        let options = Self.phraseOptions(front: .verseText, back: .verseText, 2)
        let documents = Documents(comparison: Comparison(Self.verses, unit: .longestPhrases()), options: options)
        #expect(documents.card(.sharedPhrases, index: 0).map(\.text).joined() == "In the beginning\nthe Word")
    }

    @Test func phraseCardsExportToPDFAndSave() throws {
        var options = Self.phraseOptions(back: .verseText, 2)
        options.flashcards = true
        let documents = Documents(comparison: Comparison(Self.verses, unit: .longestPhrases()), options: options)
        #expect(PDFDocument(data: try documents.pdf().data)?.pageCount == 4)
        let saved = Options.decodingWithDefaults(from: try JSONEncoder().encode(options))
        #expect(saved?.cardFrontContent == .sharedPhrases)
        #expect(saved?.cardPhraseCounts == CardPhraseCounts(2))
    }

    /// Phrases used five to eight times get cards when chosen, listing every verse they're in, though
    /// they aren't colored; more than eight times is never offered.
    @Test func phrasesUsedFiveToEightTimes() {
        // "Grace and peace" in verses 1 to 6, "the Lord" in all 8 (a verse each), "be with" in 5 of them.
        let texts = ["Grace and peace be with the Lord.", "Grace and peace be with the Lord.", "Grace and peace be with the Lord.",
                     "Grace and peace be with the Lord.", "Grace and peace be with the Lord.", "Grace and peace, the Lord.",
                     "Praise the Lord.", "Bless the Lord."]
        let verses = texts.enumerated().map { Verse(book: "Test", chapter: 2, number: $0.offset + 1, text: $0.element) }
        let comparison = Comparison(verses, unit: .longestPhrases())
        let six = Documents(comparison: comparison, options: Self.phraseOptions(6))
        #expect(six.flashcards.compactMap { $0.focusPhrase?.text } == ["Grace and peace"])
        #expect(six.flashcards.first?.verseIndices == [0, 1, 2, 3, 4, 5], "every verse with the phrase, not just the first")
        #expect(six.card(.sharedPhrases, flashcard: six.flashcards[0]).allSatisfy { $0.background == nil && $0.color == .black }, "not colored")
        let eight = Documents(comparison: comparison, options: Self.phraseOptions(8))
        #expect(eight.flashcards.compactMap { $0.focusPhrase?.text } == ["the Lord"])
        #expect(eight.flashcards.first?.verseIndices == Array(0..<8))
        #expect(Documents(comparison: comparison, options: Self.phraseOptions(2, 3, 4)).flashcards.isEmpty, "the default counts skip them")
        #expect(CardPhraseCounts.choices.map(\.count) == Array(2...8))
    }

    /// The Verses output heads each verse with its reference, whatever the flash cards' front is set to:
    /// a phrase or whole-verse front once put phrase lists, or the verse twice, before every verse.
    @Test func verseHeadingsIgnoreTheCardFront() throws {
        let comparison = Comparison(Self.verses, unit: .longestPhrases())
        for front in [CardContent.sharedPhrases, .wholeVerse, .uniqueBeginning, .verseReference] {
            var options = Options.classicPhrases
            options.cardFrontContent = front
            let documents = Documents(comparison: comparison, options: options)
            let text = documents.full(0).map(\.text).joined()
            #expect(text.hasPrefix("Test 1:1 In"), "\(front.rawValue): \(text)")
            #expect(text.components(separatedBy: "beginning").count == 2, "the verse appears once: \(text)")
            let rtf = String(decoding: documents.rtf(), as: UTF8.self)
            #expect(rtf.contains("Test 1:1"), "\(front.rawValue): the first verse reference is present")
            #expect(rtf.components(separatedBy: "beginning").count == 3, "verses 1 and 2, each once")
        }
    }
}

struct WholeVerseCardTests {
    @Test func verseTextAndWholeVerse() throws {
        let comparison = Comparison([
            Verse(book: "Test", chapter: 1, number: 1, text: "Alpha beta."),
            Verse(book: "Test", chapter: 1, number: 2, text: "Gamma beta."),
        ])
        let documents = Documents(comparison: comparison, options: Options())
        #expect(CardContent.verseText.rawValue == "Verse text" && CardContent.wholeVerse.rawValue == "Verse with reference")
        // The verse is marked as usual (underline markers, cross-references); the whole verse adds its reference first.
        let text = documents.card(.verseText, index: 0).map(\.text).joined()
        #expect(text.contains("Alpha") && !text.contains("Test 1:1"))
        let whole = documents.card(.wholeVerse, index: 0)
        #expect(whole.first?.text == "Test 1:1" && whole.first?.bold == true)
        #expect(whole.map(\.text).joined() == "Test 1:1 " + text)
    }

    @Test func savedUnderTheirNames() throws {
        var options = Options()
        #expect(options.cardBackContent == .verseText)
        options.cardFrontContent = .wholeVerse
        let saved = try #require(Options.decodingWithDefaults(from: try JSONEncoder().encode(options)))
        #expect(saved.cardFrontContent == .wholeVerse && saved.cardBackContent == .verseText)
        #expect(Options.decodingWithDefaults(from: Data(#"{"cardBackContent": "Verse text"}"#.utf8))?.cardBackContent == .verseText)
    }
}

struct FlashcardVerseColoringTests {
    /// "In the beginning" is shared; "with" occurs once, "Word" three times.
    static let comparison = Comparison([
        Verse(book: "Genesis", chapter: 1, number: 1, text: "In the beginning God created the heaven and the earth."),
        Verse(book: "John", chapter: 1, number: 1, text: "In the beginning was the Word, and the Word was with God, and the Word was God."),
    ], unit: .longestPhrases())

    func color(_ word: String, _ runs: [Run]) -> RunColor? { runs.first { $0.text == word }?.color }

    @Test func cardVersesCanBeColoredByWords() {
        var options = Options.classicPhrases
        #expect(options.flashcardVerseColoring == .phrases)
        options.cardBackContent = .wholeVerse
        func background(_ word: String, _ runs: [Run]) -> RunColor? { runs.first { $0.text == word }?.background }
        let byPhrases = Documents(comparison: Self.comparison, options: options).card(.wholeVerse, index: 1)
        #expect(color("with", byPhrases) == .blue, "words are marked too")
        #expect(background("beginning", byPhrases) == .phraseTwice, "and shared phrases, highlighted")

        options.flashcardVerseColoring = .words
        let documents = Documents(comparison: Self.comparison, options: options)
        let byWords = documents.card(.wholeVerse, index: 1)
        #expect(color("with", byWords) == .blue, "used once")
        #expect(color("Word", byWords) == .red, "used three times")
        #expect(byWords.first?.text == "John 1:1", "the reference still leads")
        #expect(background("beginning", byWords) == nil, "without the phrase marking")
        #expect(background("beginning", documents.card(.verseText, index: 1)) == nil, "Verse text too")
        // The verse exports keep their phrase marking.
        #expect(background("beginning", documents.verse(1)) == .phraseTwice)
    }

    @Test func savedWithoutTheSettingMeansPhrases() throws {
        let saved = try #require(Options.decodingWithDefaults(from: Data(#"{"pdfSize": 14}"#.utf8)))
        #expect(saved.flashcardVerseColoring == .phrases)
    }
}

@Suite("Phrase flash cards without marking phrases")
@MainActor
struct PhraseCardsWithoutMarkingTests {
    @Test func phraseSidesFindPhrasesOnTheirOwn() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        #expect(!model.markPhrases)
        model.input = "Gen 1:1\nJn 1:1"
        model.content = .flashcards
        model.compare()
        await model.finishPendingWork()
        #expect(model.comparison?.unit == .words, "verse cards don't need phrases")

        model.options.cardFrontContent = .sharedPhrases
        await model.finishPendingWork()
        #expect(model.comparison?.unit == .longestPhrases(), "a phrase side compares phrases by itself")
        let documents = try #require(model.cardDocuments())
        let phrases = documents.flashcards.compactMap { $0.focusPhrase?.text }
        #expect(phrases.contains("In the beginning"))
        // The verses on the cards still aren't marked with phrases.
        #expect(documents.verse(1).allSatisfy { $0.background == nil })
        #expect(!model.markPhrases)
    }

    /// Overlapping phrases: the marking gives shared words to the longest, but every card shows its
    /// phrase whole, never the single word left over ("all" of "be with you all").
    @Test func overlappingPhrasesMakeWholePhraseCards() {
        let verses = [
            Verse(book: "A", chapter: 1, number: 1, text: "the grace of our Lord Jesus Christ be with you all"),
            Verse(book: "A", chapter: 1, number: 2, text: "grace of our Lord Jesus Christ"),
            Verse(book: "A", chapter: 1, number: 3, text: "be with you all and peace"),
            Verse(book: "A", chapter: 1, number: 4, text: "Christ be with you"),
        ]
        var options = Options.classicPhrases
        options.markPhrases = true
        options.cardFrontContent = .sharedPhrases
        let documents = Documents(comparison: Comparison(verses, unit: .longestPhrases()), options: options)
        let fronts = documents.flashcards.map { documents.card(.sharedPhrases, flashcard: $0).map(\.text).joined() }
        #expect(fronts == ["grace of our Lord Jesus Christ", "Christ be with you", "be with you all"])
        #expect(documents.flashcards.map(\.verseIndices) == [[0, 1], [0, 3], [0, 2]])
        // A verse side listing its phrases lists them whole too.
        #expect(documents.card(.sharedPhrases, index: 0).map(\.text).joined() == fronts.joined(separator: "\n"))
    }
}

/// The Words card side: any mix of words used once, twice and three times, plain with word marking off.
struct WordCardTests {
    static let verses = [
        Verse(book: "T", chapter: 1, number: 1, text: "Alpha twice triple."),
        Verse(book: "T", chapter: 1, number: 2, text: "Twice triple beta."),
        Verse(book: "T", chapter: 1, number: 3, text: "Triple gamma."),
    ]

    func cards(_ counts: CardWordCounts, change: (inout Options) -> Void = { _ in }) -> (Documents, [String]) {
        var options = Options.classicPhrases
        options.cardFrontContent = .words
        options.cardWordCounts = counts
        change(&options)
        let documents = Documents(comparison: Comparison(Self.verses), options: options)
        return (documents, documents.flashcards.compactMap { $0.focusWord?.key })
    }

    @Test func countsCombine() {
        #expect(cards(CardWordCounts(1)).1 == ["alpha", "beta", "gamma"])
        #expect(cards(CardWordCounts(2, 3)).1 == ["twice", "triple"])
        #expect(cards(CardWordCounts()).1 == ["alpha", "twice", "triple", "beta", "gamma"], "all three on by default")
        #expect(cards(CardWordCounts(1)).0.flashcards.isEmpty == false)
        var none = CardWordCounts()
        none.once = false; none.twice = false; none.threeTimes = false
        #expect(cards(none).1.isEmpty, "no counts chosen, no cards")
    }

    @Test func plainWithWordMarkingOff() {
        let styled = cards(CardWordCounts(2)) { $0.styleTwice = CountStyle(bold: true); $0.countMarkers = true }.0
        let styledCard = styled.card(.words, flashcard: styled.flashcards[0])
        #expect(styledCard.first?.color == .green && styledCard.first?.bold == true && styledCard.contains { $0.superscripted })
        let plain = cards(CardWordCounts(2)) { $0.styleTwice = CountStyle(bold: true); $0.countMarkers = true; $0.markWords = false }.0
        let plainCard = plain.card(.words, flashcard: plain.flashcards[0])
        #expect(plainCard.allSatisfy { $0.color == .black && $0.background == nil && !$0.bold && !$0.superscripted })
        #expect(plain.card(.words, index: 0).allSatisfy { $0.color == .black && !$0.bold }, "a verse's word list too")
    }
}

struct WordListFlashcardTests {
    static let verses = PhraseFlashcardTests.verses

    /// Options with a Word lists front and reference back, and two lists: Names (turned on) and Gifts (off).
    static func listOptions() -> Options {
        var options = Options()
        options.cardFrontContent = .wordLists
        options.cardBackContent = .verseReference
        options.wordLists = [
            WordList(name: "Names", entries: ["God", "Word", "Moses"], color: .yellow),
            WordList(name: "Gifts", entries: ["grace and peace", "God"], color: .orange),
        ]
        options.wordLists[1].enabled = false
        return options
    }

    @Test func oneCardPerListWordInTheVerses() {
        let documents = Documents(comparison: Comparison(Self.verses), options: Self.listOptions())
        // The lists turned on for marking until chosen: Names. "Moses" isn't in the verses.
        #expect(documents.flashcards.compactMap { $0.focusListWord?.text } == ["Word", "God"], "in the order they first appear")
        #expect(documents.flashcards.map(\.verseIndices) == [[0, 2], [1, 2]])
        let word = documents.card(.wordLists, flashcard: documents.flashcards[0])
        #expect(word.map(\.text).joined() == "Word")
        #expect(word.first?.list == 0, "in its list's color")
        #expect(documents.card(.verseReference, flashcard: documents.flashcards[1]).map(\.text).joined() == "Test 1:2\nTest 1:3")
    }

    @Test func choosingListsChangesTheCards() {
        var options = Self.listOptions()
        options.setUsesList(options.wordLists[1].id, true)
        options.setUsesList(options.wordLists[0].id, false)
        #expect(options.usedListIndices == [1])
        let documents = Documents(comparison: Comparison(Self.verses), options: options)
        #expect(documents.flashcards.compactMap { $0.focusListWord?.text } == ["God", "grace and peace"])
        #expect(documents.flashcards[1].verseIndices == [3, 4, 5], "a listed phrase matches its words in a row")
        // The choice is saved with the settings.
        let decoded = try? PropertyListDecoder().decode(Options.self, from: PropertyListEncoder().encode(options))
        #expect(decoded?.usedListIndices == [1])
        options.setUsesList(options.wordLists[1].id, false)
        #expect(Documents(comparison: Comparison(Self.verses), options: options).flashcards.isEmpty)
    }

    @Test func listsWithTheirColorOffMakePlainCards() {
        var options = Self.listOptions()
        // Gifts makes cards but its color is off, so its words aren't colored.
        options.setUsesList(options.wordLists[1].id, true)
        options.setUsesList(options.wordLists[0].id, false)
        options.wordLists[1].colored = false
        let documents = Documents(comparison: Comparison(Self.verses), options: options)
        let runs = documents.card(.wordLists, flashcard: documents.flashcards[1])
        #expect(runs.map(\.text).joined() == "grace and peace")
        #expect(runs.allSatisfy { $0.list == nil && $0.background == nil })
        // With its color on, it's colored as in the verses.
        options.wordLists[1].colored = true
        let on = Documents(comparison: Comparison(Self.verses), options: options)
        #expect(on.card(.wordLists, flashcard: on.flashcards[1]).contains { $0.list == 1 })
    }

    @Test func cardsBarSaysWhatTheCardsAre() {
        var options = Options()
        options.cardFrontContent = .verseReference
        options.cardBackContent = .verseText
        #expect(options.cardsSummary(full: true) == "Front: Verse reference · Back: Verse text", "verse cards: only the sides")
        options.cardFrontContent = .words
        options.cardWordCounts = CardWordCounts(1, 2)
        #expect(options.cardsFor == "Cards for words used \(["once", "twice"].formatted(.list(type: .or)))")
        #expect(options.cardsSummary(full: false) == "Front: Rare words · Back: Verse text")
        options.cardWordCounts = CardWordCounts()
        options.cardWordCounts.once = false; options.cardWordCounts.twice = false; options.cardWordCounts.threeTimes = false
        #expect(options.cardsFor == "No word counts chosen")
        options = Self.listOptions()
        #expect(options.cardsFor == "Cards for Names")
        options.wordLists[0].enabled = false
        #expect(options.cardsFor == "No word lists on")
    }

    @Test func styleOnlyListsMakeNoCardsButStillMark() {
        var options = Self.listOptions()
        options.wordLists[1].enabled = true
        options.wordLists[1].styleOnly = true
        #expect(options.usedListIndices == [0])
        let documents = Documents(comparison: Comparison(Self.verses), options: options)
        #expect(!documents.flashcards.contains { $0.focusListWord?.text == "grace and peace" }, "Gifts makes no cards")
        let verses = Documents(comparison: Comparison(Self.verses), options: options)
        #expect(verses.verse(3).contains { $0.list == 1 }, "but its words are still marked in the verses")
    }

    @Test func aVerseSideListsItsListWords() {
        var options = Self.listOptions()
        options.cardFrontContent = .verseReference
        options.cardBackContent = .wordLists
        options.setUsesList(options.wordLists[1].id, true)
        let documents = Documents(comparison: Comparison(Self.verses), options: options)
        // The back is the focus, so there's still one card per word; a verse's own words show per verse.
        #expect(documents.flashcards.count == 3)
        #expect(documents.card(.wordLists, index: 2).map(\.text).joined() == "God, Word", "in list order")
    }

    @Test func listCardsFollowSameWord() {
        var options = Self.listOptions()
        options.wordLists[0].entries = ["create"]
        let forms = Documents(comparison: Comparison(Self.verses, matching: .forms), options: options)
        #expect(forms.flashcards.compactMap { $0.focusListWord?.text } == ["create"], "word forms: “create” finds “created”")
        #expect(Documents(comparison: Comparison(Self.verses), options: options).flashcards.isEmpty)
    }
}
