import Testing
import Foundation
import AppKit
import PDFKit
@testable import Bible_Verse_Comparer

@Suite("Document exports")
struct DocumentTests {
    static let pair = Comparison([
        Verse(book: "John", chapter: 1, number: 1, text: "Shared words, here."),
        Verse(book: "John", chapter: 1, number: 2, text: "Shared words, there."),
    ])
    static let longVerse = Comparison([Verse(book: "Acts", chapter: 9, number: 1, text: String(repeating: "A long verse, with punctuation! ", count: 100))])
    static var linkedOptions: Options {
        var options = Options()
        options.htmlLinks = true; options.pdfLinks = true; options.rtfLinks = true
        options.numberVerses = true; options.boldNumbers = false; options.directions = true
        return options
    }

    @Test func htmlHasLinkDestinations() {
        let html = String(decoding: Documents(comparison: Self.pair, options: Self.linkedOptions).html(), as: UTF8.self)
        #expect(html.contains("href=\"#verse-1\""))
        #expect(html.contains("id=\"verse-1\""))
    }

    @Test func htmlEscapesVerseText() {
        let comparison = Comparison([Verse(book: "Test", chapter: 1, number: 1, text: "<script>alert(1)</script> & \"quotes\"")])
        let html = String(decoding: Documents(comparison: comparison, options: Options()).html(), as: UTF8.self)
        #expect(!html.contains("<script>"))
        #expect(html.contains("&lt;"))
    }

    @Test func bookNamesCanUseShortestAbbreviations() {
        var options = Options()
        options.bookNameDisplay = .shortest

        #expect(options.reference(for: Verse(book: "John", chapter: 3, number: 16, text: "")) == "Jn 3:16")
        #expect(options.reference(for: Verse(book: "1 Corinthians", chapter: 13, number: 4, text: "")) == "1 Cor 13:4")
        #expect(options.reference(for: Verse(book: "Psalms", chapter: 23, number: 1, text: "")) == "Ps 23:1")
    }

    @Test func bookNamesCanUseAFixedMaximumLetterCount() {
        var options = Options()
        options.bookNameDisplay = .maximum
        options.bookNameMaxLetters = 4

        #expect(options.reference(for: Verse(book: "Philippians", chapter: 4, number: 13, text: "")) == "Phil 4:13")
        #expect(options.reference(for: Verse(book: "1 Corinthians", chapter: 13, number: 4, text: "")) == "1 Cori 13:4")
        #expect(options.reference(for: Verse(book: "Psalms", chapter: 23, number: 1, text: "")) == "Psal 23:1")
    }

    @Test func rtfHasLinks() {
        let rtf = String(decoding: Documents(comparison: Self.pair, options: Self.linkedOptions).rtf(), as: UTF8.self)
        #expect(rtf.contains("HYPERLINK"))
        #expect(rtf.contains("bkmkstart verse1"))
    }

    @Test func pdfFitsOnOnePage() throws {
        let pdf = try Documents(comparison: Self.pair, options: Self.linkedOptions).pdf()
        #expect(PDFDocument(data: pdf.data)?.pageCount == 1)
    }

    @Test func flashcardsDefaultToCustomCardSizeWhileVersesDefaultToLetter() {
        var options = Options()
        #expect(options.pageSize == CGSize(width: 612, height: 792))

        options.flashcards = true
        #expect(options.usesCustomPage)
        #expect(options.pageSize == CGSize(width: 360, height: 216))
    }

    @Test func flashcardsHaveTwoPagesPerVerse() throws {
        var options = Self.linkedOptions
        options.flashcards = true; options.customPage = true; options.width = 5; options.height = 3
        let pdf = try Documents(comparison: Self.pair, options: options).pdf()
        #expect(PDFDocument(data: pdf.data)?.pageCount == 4)
    }

    @Test func cardFrontAndBackContentCanBeChosenIndependently() throws {
        let comparison = Comparison([
            Verse(book: "Test", chapter: 1, number: 1, text: "Alpha shared omega."),
            Verse(book: "Test", chapter: 1, number: 2, text: "Beta shared delta."),
        ])
        var options = Options()
        #expect(options.cardFrontContent == .verseReference)
        #expect(options.cardBackContent == .verseText)
        options.cardFrontContent = .uniqueBeginning
        options.cardBackContent = .uniqueEnding
        let documents = Documents(comparison: comparison, options: options)

        #expect(documents.card(options.cardFrontContent, index: 0).map(\.text).joined() == "Alpha")
        #expect(documents.card(options.cardBackContent, index: 0).map(\.text).joined() == "omega.")
        #expect(documents.card(.verseReference, index: 0).map(\.text).joined() == "Test 1:1")
        var once = options
        once.cardWordCounts = CardWordCounts(1)
        #expect(Documents(comparison: comparison, options: once).card(.words, index: 0).map(\.text).joined() == "Alpha omega")
        #expect(documents.card(.verseText, index: 0).map(\.text) == documents.verse(0).map(\.text))
    }

    @Test func uniqueWordFlashcardsCreateOneCardPerWordAndSkipEmptyVerses() throws {
        let comparison = Comparison([
            Verse(book: "Test", chapter: 1, number: 1, text: "Shared alpha omega."),
            Verse(book: "Test", chapter: 1, number: 2, text: "Shared beta."),
            Verse(book: "Test", chapter: 1, number: 3, text: "Shared shared."),
        ])
        var options = Options()
        options.flashcards = true
        options.cardFrontContent = .words
        options.cardWordCounts = CardWordCounts(1)
        options.cardBackContent = .verseReference
        options.customPage = true
        options.width = 5
        options.height = 3
        let documents = Documents(comparison: comparison, options: options)

        #expect(documents.flashcards.map(\.verseIndex) == [0, 0, 1])
        #expect(documents.flashcards.compactMap(\.focusWord?.text) == ["alpha", "omega", "beta"])
        #expect(documents.flashcards.map { documents.card(.verseReference, flashcard: $0).map(\.text).joined() } == ["Test 1:1", "Test 1:1", "Test 1:2"])
        #expect(PDFDocument(data: try documents.pdf().data)?.pageCount == 6)
    }

    @Test func repeatedWordFlashcardsCombineEveryMatchingVerse() throws {
        let comparison = Comparison([
            Verse(book: "Test", chapter: 1, number: 1, text: "Twice triple solo."),
            Verse(book: "Test", chapter: 1, number: 2, text: "Twice triple."),
            Verse(book: "Test", chapter: 1, number: 3, text: "Triple other."),
            Verse(book: "Test", chapter: 1, number: 4, text: "Common common common common."),
        ])
        var options = Options()
        options.cardFrontContent = .words
        options.cardWordCounts = CardWordCounts(2)
        options.cardBackContent = .verseReference
        var documents = Documents(comparison: comparison, options: options)

        #expect(documents.flashcards.compactMap(\.focusWord?.text) == ["Twice"])
        #expect(documents.flashcards[0].verseIndices == [0, 1])
        #expect(documents.card(.verseReference, flashcard: documents.flashcards[0]).map(\.text).joined() == "Test 1:1\nTest 1:2")

        options.cardFrontContent = .verseText
        options.cardBackContent = .words
        options.cardWordCounts = CardWordCounts(3)
        documents = Documents(comparison: comparison, options: options)
        #expect(documents.flashcards.compactMap(\.focusWord?.text) == ["triple"])
        #expect(documents.flashcards[0].verseIndices == [0, 1, 2])
        let sections = documents.card(.verseText, flashcard: documents.flashcards[0]).map(\.text).joined().components(separatedBy: "\n\n")
        #expect(sections.count == 3)
        #expect(sections[0].contains("solo."))
        #expect(sections[1].contains("Twice"))
        #expect(sections[2].contains("other."))
    }

    @Test func flashcardFrontsAndBacksAreCenteredByDefault() throws {
        var options = Options()
        #expect(options.centerFlashcards)
        options.flashcards = true
        options.customPage = true
        options.width = 5
        options.height = 3
        let comparison = Comparison([Verse(book: "John", chapter: 3, number: 16, text: "For God so loved the world.")])
        let document = try #require(PDFDocument(data: try Documents(comparison: comparison, options: options).pdf().data))
        #expect(document.pageCount == 2)
        for index in 0..<document.pageCount {
            let page = try #require(document.page(at: index))
            let pageBounds = page.bounds(for: .mediaBox)
            let textBounds = try #require(page.selection(for: pageBounds)).bounds(for: page)
            #expect(abs(textBounds.midX - pageBounds.midX) < 1)
            #expect(abs(textBounds.midY - pageBounds.midY) < 1)
        }
    }

    /// Scaling from the 576 pt ceiling uses estimated (proportional) widths in its search, then confirms
    /// with a real layout. Every card must still fit on its own page, and text must grow to fill it.
    @Test func ignoringSizesScalesEveryCardToFit() throws {
        let comparison = Comparison(bundledBible.select("Psalms 119").verses)
        var options = Options()
        options.flashcards = true; options.customPage = true; options.width = 5; options.height = 3
        options.flashcardScaling = .both; options.ignoreSizesWhenScaling = true
        let document = try #require(PDFDocument(data: try Documents(comparison: comparison, options: options).pdf().data))
        #expect(document.pageCount == comparison.verses.count * 2, "one front and one back page per verse")
        // A one-line reference front grows far beyond the default size rather than being shrunk needlessly.
        let font = document.page(at: 0)?.attributedString?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        #expect((font?.pointSize ?? 0) > 30)
    }

    @Test func flashcardScalingDefaultsOffAndCanTargetEitherSide() throws {
        #expect(Options().flashcardScaling == .off)
        func options(_ scaling: FlashcardScaling) -> Options {
            var options = Options()
            options.flashcards = true
            options.customPage = true
            options.width = 5
            options.height = 3
            options.flashcardScaling = scaling
            return options
        }

        let longBack = Comparison([
            Verse(book: "Test", chapter: 1, number: 1, text: String(repeating: "A long verse with punctuation. ", count: 25)),
        ])
        #expect(throws: AppFailure.self) {
            try Documents(comparison: longBack, options: options(.front)).pdf()
        }
        #expect(try Documents(comparison: longBack, options: options(.back)).pdf().data.isEmpty == false)

        let longFront = Comparison([
            Verse(book: String(repeating: "A", count: 80), chapter: 1, number: 1, text: "Short back."),
        ])
        #expect(try Documents(comparison: longFront, options: options(.front)).pdf().data.isEmpty == false)
        #expect(throws: AppFailure.self) {
            try Documents(comparison: longFront, options: options(.back)).pdf()
        }
        #expect(try Documents(comparison: longFront, options: options(.both)).pdf().data.isEmpty == false)
    }

    @Test func oversizedVerseThrowsNamingTheVerse() {
        var options = Self.linkedOptions
        options.customPage = true; options.width = 5; options.height = 3
        #expect { try Documents(comparison: Self.longVerse, options: options).pdf() } throws: { error in
            error.localizedDescription.contains("Acts 9:1")
        }
    }

    /// Links are written as named destinations while drawing; check they resolve to the right pages.
    /// Flash cards put verse 1's back on page 1 and verse 2's back on page 3, and each cites the other.
    @Test func pdfLinksJumpToTheCitedVerse() throws {
        var options = Self.linkedOptions
        options.flashcards = true; options.customPage = true; options.width = 5; options.height = 3
        let document = try #require(PDFDocument(data: try Documents(comparison: Self.pair, options: options).pdf().data))
        func linkTargets(onPage index: Int) -> [Int] {
            (document.page(at: index)?.annotations ?? []).compactMap { annotation in
                let destination = annotation.destination ?? (annotation.action as? PDFActionGoTo)?.destination
                return destination?.page.map(document.index(for:))
            }
        }
        #expect(!linkTargets(onPage: 1).isEmpty)
        #expect(Set(linkTargets(onPage: 1)) == [3])
        #expect(Set(linkTargets(onPage: 3)) == [1])
        #expect(linkTargets(onPage: 0).isEmpty, "Reference fronts have no subscripts")
    }

    @Test func pdfWithoutLinksHasNoAnnotations() throws {
        var options = Self.linkedOptions
        options.pdfLinks = false
        let document = try #require(PDFDocument(data: try Documents(comparison: Self.pair, options: options).pdf().data))
        #expect(document.page(at: 0)?.annotations.isEmpty == true)
    }

    @Test func wordLocationReferencesCanBeHidden() {
        let comparison = Comparison([
            Verse(book: "Test", chapter: 1, number: 1, text: "Three twice alpha."),
            Verse(book: "Test", chapter: 1, number: 2, text: "Three twice beta."),
            Verse(book: "Test", chapter: 1, number: 3, text: "Three gamma."),
        ])

        var options = Options()
        var documents = Documents(comparison: comparison, options: options)
        #expect(documents.verse(0).compactMap(\.target).count == 3, "two locations for “three” and one for “twice”")
        #expect(documents.card(.verseText, index: 0).compactMap(\.target).count == 3, "card exports show the same references")

        options.showWordReferences = false
        documents = Documents(comparison: comparison, options: options)
        #expect(documents.verse(0).contains { $0.subscripted } == false)
    }

    static var markedOptions: Options {
        var options = Options()
        options.countMarkers = true
        return options
    }

    @Test func automaticMarkerPositionsAreIndependentAndPersist() throws {
        var options = Self.markedOptions
        options.useColors = false
        options.phraseMarking.countMarkers = true
        options.markerPosition = .subscript
        for mode in [OccurrenceMarker.numbers, .letters] {
            options.markerStyle = mode
            options.phraseMarking.markerStyle = mode
            let docs = Documents(comparison: Self.pair, options: options)
            let value = mode == .numbers ? "2" : "B"
            #expect(docs.wordMarker(2).subscripted && !docs.wordMarker(2).superscripted)
            #expect(docs.phraseMarker(2).superscripted && !docs.phraseMarker(2).subscripted)
            let html = String(decoding: docs.html(), as: UTF8.self)
            #expect(html.contains("<sub>\(value)</sub>"))
        }
        options.markerPosition = .superscript
        options.phraseMarking.markerPosition = .subscript
        let data = try PropertyListEncoder().encode(options)
        let restored = try PropertyListDecoder().decode(Options.self, from: data)
        let docs = Documents(comparison: Self.pair, options: Options().withMarking(from: restored))
        #expect(docs.wordMarker(2).superscripted)
        #expect(docs.phraseMarker(2).subscripted)
    }

    @Test func wordAndPhraseLettersAreIndependent() throws {
        var options = Self.markedOptions
        options.useColors = false
        options.markerStyle = .letters
        options.phraseMarking.countMarkers = true
        let words = Documents(comparison: Self.pair, options: options)
        #expect(words.verse(0).filter(\.superscripted).map(\.text) == ["B", "B", "A"])
        #expect(words.phraseMarker(2).text == "2")
        #expect(String(decoding: words.html(), as: UTF8.self).contains("<sup>B</sup>"))

        options.markerStyle = .numbers
        options.phraseMarking.markerStyle = .letters
        let data = try JSONEncoder().encode(options)
        let restored = try #require(Options.decodingWithDefaults(from: data))
        let phrases = Documents(comparison: Self.pair, options: restored)
        #expect(phrases.wordMarker(2).text == "2")
        #expect((2...4).map { phrases.phraseMarker($0).text } == ["B", "C", "D"])
        #expect(Options().withMarking(from: restored).phraseMarking.markerStyle == .letters)
    }

    @Test func overlappingPhrasesEachGetBookendsAndNumbers() {
        // "God so loved the world" (A, B) overlaps "loved the world, that he gave his" (A, C), and
        // "loved the world" (all three) sits inside both.
        let verses = [
            Verse(book: "A", chapter: 1, number: 1, text: "For God so loved the world, that he gave his only begotten Son."),
            Verse(book: "B", chapter: 1, number: 1, text: "And God so loved the world, and sent his Son."),
            Verse(book: "C", chapter: 1, number: 1, text: "He loved the world, that he gave his life."),
        ]
        let comparison = Comparison(verses, unit: .longestPhrases())
        #expect(comparison.allPhrases[0].map { $0.words } == [1..<6, 3..<10, 3..<6], "the maximal shared runs, longer first at the same start")
        #expect(comparison.allPhrases[0].map(\.mark.count) == [2, 2, 3])
        var options = Options.classicPhrases
        options.useColors = false
        options.markWords = false
        options.phraseMarking.showReferences = false
        options.uniqueBeginning.enabled = false
        options.uniqueEnding.enabled = false
        options.phraseMarking.countMarkers = true
        for keyPath in [\PhraseMarking.styleTwice, \PhraseMarking.styleThreeTimes, \PhraseMarking.styleFourTimes] {
            options.phraseMarking[keyPath: keyPath].bookends.enabled = true
        }
        #expect(options.phraseMarking.showsOverlaps, "on by default")
        let text = { (o: Options, i: Int) in Documents(comparison: comparison, options: o).verse(i).map(\.text).joined() }
        // Every phrase is bookended and numbered, opened longest first and closed innermost first.
        #expect(text(options, 0) == "For [God so [[loved the world]3]2, that he gave his]2 only begotten Son.")
        #expect(text(options, 1) == "And [God so [loved the world]3]2, and sent his Son.")
        // Numbers on both ends, so each pair can be matched.
        options.phraseMarking.markersOnBothEnds = true
        #expect(text(options, 0) == "For 2[God so 2[3[loved the world]3]2, that he gave his]2 only begotten Son.")
        #expect(text(options, 2) == "He 2[3[loved the world]3, that he gave his]2 life.")
        // Off, only each word's longest phrase, as before.
        options.phraseMarking.showsOverlaps = false
        #expect(text(options, 0) == "For God so 2[loved the world, that he gave his]2 only begotten Son.")
        #expect(text(options, 1) == "And 2[God so loved the world]2, and sent his Son.")
        // Saved, and kept by a preset (whether overlaps show is a Compare tab choice).
        let decoded = try? PropertyListDecoder().decode(Options.self, from: PropertyListEncoder().encode(options))
        #expect(decoded?.phraseMarking.showsOverlaps == false && decoded?.phraseMarking.markersOnBothEnds == true)
        #expect(options.withMarking(from: Options.classicPhrases).phraseMarking.showsOverlaps == false)
    }

    @Test func aPhraseCutShortByALongerOneIsNotBookended() {
        // "alpha beta gamma" (with verse 2) overlaps the longer "beta gamma delta epsilon" (with verse 3),
        // which takes the shared words, leaving "alpha" alone.
        let comparison = Comparison([
            Verse(book: "Test", chapter: 1, number: 1, text: "alpha beta gamma delta epsilon."),
            Verse(book: "Test", chapter: 1, number: 2, text: "alpha beta gamma zeta."),
            Verse(book: "Test", chapter: 1, number: 3, text: "omega beta gamma delta epsilon."),
        ], unit: .longestPhrases())
        var options = Options.classicPhrases
        options.useColors = false
        options.markWords = false
        options.markPhrases = true
        options.phraseMarking.showReferences = false
        options.uniqueBeginning.enabled = false
        options.uniqueEnding.enabled = false
        options.phraseMarking.styleTwice.bookends = .init(enabled: true, opening: "[", closing: "]")
        options.phraseMarking.styleTwice.markers.superscriptText = "P"
        // With overlapping phrases off, only each word's longest phrase is marked.
        options.phraseMarking.showsOverlaps = false
        let docs = Documents(comparison: comparison, options: options)
        // Only whole phrases are bookended: not the lone leftover "alpha", which keeps its color.
        #expect(docs.verse(0).map(\.text).joined() == "alpha [beta gamma delta epsilon]P.")
        #expect(docs.verse(1).map(\.text).joined() == "[alpha beta gamma]P zeta.", "whole where it isn't cut short")
        options.useColors = true
        let colored = Documents(comparison: comparison, options: options).verse(0)
        #expect(colored.first { $0.text == "alpha" }?.background != nil)
        // Nor does it get an occurrence number: only the whole phrase is numbered.
        options.phraseMarking.countMarkers = true
        let numbered = Documents(comparison: comparison, options: options)
        #expect(numbered.verse(0).map(\.text).joined() == "alpha [beta gamma delta epsilon]P2.")
        #expect(numbered.verse(1).map(\.text).joined() == "[alpha beta gamma]P2 zeta.")
    }

    @Test func countMarkersNestAndSurviveSaving() throws {
        let comparison = Comparison([
            Verse(book: "Test", chapter: 1, number: 1, text: "Love is kind."),
            Verse(book: "Test", chapter: 1, number: 2, text: "Love is patient.")
        ], unit: .longestPhrases())
        var options = Options.classicPhrases
        options.useColors = false
        options.markWords = true
        options.markPhrases = true
        options.showWordReferences = false
        options.phraseMarking.showReferences = false
        options.uniqueBeginning.enabled = false
        options.uniqueEnding.enabled = false
        options.styleTwice.bookends.enabled = true
        options.styleTwice.markers.superscriptText = "W"
        options.styleOnce.markers.subscriptText = "1"
        options.phraseMarking.styleTwice.bookends = .init(enabled: true, opening: "[", closing: "]")
        options.phraseMarking.styleTwice.markers.subscriptText = "P"
        // A count's markers show like bold does, without occurrence markers or colors.
        let saved = try PropertyListEncoder().encode(options)
        let restored = try PropertyListDecoder().decode(Options.self, from: saved)
        let docs = Documents(comparison: comparison, options: restored)
        let runs = docs.verse(0)
        #expect(runs.map(\.text).joined() == "[[Love]W [is]W]P kind1.")
        #expect(runs.filter(\.superscripted).map(\.text) == ["W", "W"])
        #expect(runs.filter(\.subscripted).map(\.text) == ["P", "1"])
        #expect(docs.card(.sharedPhrases, index: 0).map(\.text).joined() == "[Love is]P")
        #expect(docs.card(.words, index: 0).map(\.text).joined() == "[Love]W [is]W kind1")
        let html = String(decoding: docs.html(), as: UTF8.self)
        #expect(html.contains("]<sub>P</sub>"))
        let json = try JSONEncoder().encode(options)
        let decoded = try #require(Options.decodingWithDefaults(from: json))
        #expect(decoded.styleTwice == options.styleTwice && decoded.styleOnce == options.styleOnce)
        #expect(decoded.phraseMarking.styleTwice == options.phraseMarking.styleTwice)
        #expect(!decoded.countMarkers && !decoded.phraseMarking.countMarkers, "loading doesn't switch occurrence markers on")

        // With occurrence markers too, the count's own come first.
        options.countMarkers = true
        options.markerStyle = .letters
        options.phraseMarking.countMarkers = true
        let both = Documents(comparison: comparison, options: options)
        #expect(both.card(.words, index: 0).map(\.text).joined() == "[Love]WB [is]WB kind1A")
        #expect(both.card(.sharedPhrases, index: 0).map(\.text).joined() == "[Love is]P2")
        // In the verse, a phrase's number goes just outside its closing bookend, not inside it.
        #expect(both.verse(0).map(\.text).joined() == "[[Love]WB [is]WB]P2 kind1A.")

        options.styleTwice = CountStyle()
        options.styleOnce = CountStyle()
        options.phraseMarking.styleTwice = CountStyle()
        options.countMarkers = false
        options.phraseMarking.countMarkers = false
        #expect(Documents(comparison: comparison, options: options).verse(0).map(\.text).joined() == "Love is kind.")
    }

    @Test func customOccurrenceMarkersBecomeTheCountsOwn() throws {
        // "Custom" used to be an occurrence-marker style: each count's bookends, superscript and subscript,
        // shown in place of the numbers while it was chosen and the markers were on.
        var shown = Options.classicPhrases
        shown.countMarkers = true
        shown.markerStyle = .custom
        shown.styleTwice.markers.bookends = .init(enabled: true, opening: "{", closing: "}")
        shown.styleTwice.markers.superscriptText = "W"
        // Phrases used letters, so their custom markers were hidden.
        shown.phraseMarking.countMarkers = true
        shown.phraseMarking.markerStyle = .letters
        shown.phraseMarking.styleThreeTimes.markers.bookends = .init(enabled: true, opening: "<", closing: ">")
        shown.phraseMarking.styleThreeTimes.markers.subscriptText = "x"
        let migrated = try #require(Options.decodingWithDefaults(from: JSONEncoder().encode(shown)))
        #expect(migrated.styleTwice.bookends == .init(enabled: true, opening: "{", closing: "}"))
        #expect(migrated.styleTwice.markers.bookends == .init())
        #expect(migrated.styleTwice.markers.superscriptText == "W")
        #expect(migrated.markerStyle == .numbers && !migrated.countMarkers, "Custom replaced the numbers, so they stay hidden")
        #expect(migrated.phraseMarking.styleThreeTimes.bookends == .init(enabled: false, opening: "<", closing: ">"))
        #expect(migrated.phraseMarking.styleThreeTimes.markers.subscriptText == nil)
        #expect(migrated.phraseMarking.markerStyle == .letters && migrated.phraseMarking.countMarkers)

        // Custom, but with the markers off: nothing was showing.
        var hidden = Options.classicPhrases
        hidden.markerStyle = .custom
        hidden.styleOnce.markers.superscriptText = "A"
        let off = try #require(Options.decodingWithDefaults(from: JSONEncoder().encode(hidden)))
        #expect(off.styleOnce.markers.superscriptText == nil && off.markerStyle == .numbers && !off.countMarkers)

        // The oldest settings had no style: their markers always showed, and still do.
        var oldest = Options.classicPhrases
        oldest.styleOnce.markers.superscriptText = "A"
        let kept = try #require(Options.decodingWithDefaults(from: JSONEncoder().encode(oldest)))
        #expect(kept.styleOnce.markers.superscriptText == "A" && !kept.countMarkers)
    }

    @Test func countMarkersFollowColoredWords() {
        let runs = Documents(comparison: Self.pair, options: Self.markedOptions).verse(0)
        let markers = runs.filter(\.superscripted).map(\.text)
        #expect(markers == ["2", "2", "1"], "Shared² words² here¹")
        // Each marker takes its word's color and directly follows it.
        for (i, run) in runs.enumerated() where run.superscripted {
            #expect(i > 0 && runs[i - 1].color == run.color && !runs[i - 1].small)
        }
    }

    @Test func noMarkersOrKeyByDefault() {
        let documents = Documents(comparison: Self.pair, options: Options())
        #expect(!documents.verse(0).contains { $0.superscripted })
        let html = String(decoding: documents.html(), as: UTF8.self)
        #expect(!html.contains("<sup>"))
        #expect(!html.contains("Key:"))
        #expect(!String(decoding: documents.rtf(), as: UTF8.self).contains("\\super"))
    }

    @Test func markersAndKeyInHTMLAndRTF() {
        let documents = Documents(comparison: Self.pair, options: Self.markedOptions)
        let html = String(decoding: documents.html(), as: UTF8.self)
        #expect(html.contains("<p class=\"legend\">"))
        #expect(html.contains("<sup><span style=\"color:#1559b3\">1</span></sup>"))
        let rtf = String(decoding: documents.rtf(), as: UTF8.self)
        #expect(rtf.contains("\\super"))
        #expect(rtf.contains("Key: "))
        #expect(documents.preview().string.hasPrefix("Key: once1"))
    }

    @Test func markersAndKeyInPDF() throws {
        let pdf = try Documents(comparison: Self.pair, options: Self.markedOptions).pdf()
        let text = try #require(PDFDocument(data: pdf.data)?.string)
        #expect(text.contains("Key:"))
        #expect(PDFDocument(data: pdf.data)?.pageCount == 1)
    }

    /// Flash cards must stay strict front/back pairs, so they get markers but no key page.
    @Test func flashcardsGetMarkersButNoKey() throws {
        var options = Self.markedOptions
        options.flashcards = true; options.customPage = true; options.width = 5; options.height = 3
        let document = try #require(PDFDocument(data: try Documents(comparison: Self.pair, options: options).pdf().data))
        #expect(document.pageCount == 4)
        #expect(document.string?.contains("Key:") == false)
    }

    @Test func allowBreaksReportsSpanningVerse() throws {
        var options = Self.linkedOptions
        options.customPage = true; options.width = 5; options.height = 3; options.allowBreaks = true
        let pdf = try Documents(comparison: Self.longVerse, options: options).pdf()
        #expect(pdf.overflowing == ["Acts 9:1"])
        #expect((PDFDocument(data: pdf.data)?.pageCount ?? 0) > 1)
    }
}

@Suite("Anki export")
struct AnkiTests {
    @Test func repeatedExportsProduceZipFiles() throws {
        let documents = Documents(comparison: DocumentTests.pair, options: DocumentTests.linkedOptions)
        for _ in 0..<3 {
            let data = try Anki.package(documents, deckName: "Swift test")
            #expect(data.prefix(2) == Data([0x50, 0x4b]), "ZIP signature missing")
        }
    }

    @Test func zipChecksumMatchesStandardCRC32() {
        #expect(Zip.crc32(Data("123456789".utf8)) == 0xCBF43926)
        #expect(Zip.crc32(Data()) == 0)
    }

    @Test func zipHasExpectedStructure() throws {
        let zip = try Zip.archive([("collection.anki2", Data(repeating: 7, count: 5000)), ("media", Data("{}".utf8))])
        #expect(zip.prefix(4) == Data([0x50, 0x4b, 0x03, 0x04]), "local file header")
        #expect(zip.suffix(22).prefix(4) == Data([0x50, 0x4b, 0x05, 0x06]), "end of central directory")
        #expect(zip.count < 5000, "repetitive data should be compressed")
    }

    @Test func largeDeck() throws {
        let verses = bundledBible.select("John 3:16-17\nActs 1:1").verses
        let many = Comparison(Array(repeating: verses, count: 96).flatMap { $0 }.enumerated().map { i, v in
            Verse(book: "Test", chapter: 1, number: i + 1, text: v.text)
        })
        let documents = Documents(comparison: many, options: Options())
        let deck = try Anki.package(documents, deckName: "288 verse test")
        #expect(!deck.isEmpty)
        let guids = Set(documents.flashcards.map { Anki.guid(deckName: "288 verse test", key: Anki.noteKey(documents, $0)) })
        #expect(guids.count == 288, "every card is its own note")
    }

    /// Re-exporting after changing how references are displayed must update the same notes, not add new ones.
    @Test func noteIDsIgnoreReferenceDisplay() {
        let verses = bundledBible.select("Psalms 23:1-3").verses
        var shortNames = Options()
        shortNames.singularPsalm = false
        shortNames.bookNameDisplay = .shortest
        let plain = Documents(comparison: Comparison(verses), options: Options())
        let short = Documents(comparison: Comparison(verses), options: shortNames)
        #expect(plain.reference(0) != short.reference(0), "the displayed references differ")
        #expect(plain.flashcards.count == 3)
        #expect(plain.flashcards.map { Anki.noteKey(plain, $0) } == short.flashcards.map { Anki.noteKey(short, $0) })
    }

    /// Two decks sharing a verse each get their own notes and title card, so importing one never empties
    /// the other or overwrites its cards.
    @Test func noteIDsArePerDeck() {
        #expect(Anki.guid(deckName: "Grace", key: "John 3:16") != Anki.guid(deckName: "Faith", key: "John 3:16"))
        #expect(Anki.guid(deckName: "Grace", key: "title card") != Anki.guid(deckName: "Faith", key: "title card"))
        #expect(Anki.guid(deckName: "Grace", key: "John 3:16") == Anki.guid(deckName: "Grace", key: "John 3:16"))
        #expect(Anki.guid(deckName: "Grace", key: "John 3:16").count == 20)
    }
}

@Suite("PDF font")
struct PDFFontTests {
    static let comparison = Comparison([
        Verse(book: "Test", chapter: 1, number: 1, text: "Alpha beta gamma."),
        Verse(book: "Test", chapter: 1, number: 2, text: "Alpha delta."),
    ])

    /// The font names embedded in a PDF's first page.
    func fontNames(_ options: Options) throws -> String {
        let data = try Documents(comparison: Self.comparison, options: options).pdf().data
        return String(decoding: data, as: UTF8.self)
    }

    @Test func timesNewRomanByDefault() throws {
        #expect(Options().pdfFont == "Times New Roman")
        #expect(try fontNames(Options()).contains("TimesNewRoman"))
    }

    @Test func chosenFontIsUsed() throws {
        var options = Options()
        options.pdfFont = "Helvetica"
        options.styleOnce = CountStyle(bold: true, italic: true)
        let pdf = try fontNames(options)
        #expect(pdf.contains("Helvetica") && !pdf.contains("TimesNewRoman"))
        #expect(pdf.contains("Helvetica-BoldOblique"), "bold italic from the same family")
    }

    @Test func missingFontFallsBack() throws {
        var options = Options()
        options.pdfFont = "No Such Font Family"
        #expect(try fontNames(options).contains("TimesNewRoman"))
    }

    @Test func savedWithoutAFontMeansTimes() throws {
        let saved = try #require(Options.decodingWithDefaults(from: Data(#"{"pdfSize": 14}"#.utf8)))
        #expect(saved.pdfFont == Options.defaultPDFFont)
    }
}

@Suite("Title page with a key")
struct TitlePageTests {
    /// Psalm 23:1–3 and John 3:16: two ranges.
    static let comparison = Comparison([
        Verse(book: "Psalms", chapter: 23, number: 1, text: "The LORD is my shepherd; I shall not want."),
        Verse(book: "Psalms", chapter: 23, number: 2, text: "He maketh me to lie down in green pastures."),
        Verse(book: "Psalms", chapter: 23, number: 3, text: "He restoreth my soul."),
        Verse(book: "John", chapter: 3, number: 16, text: "For God so loved the world."),
    ])
    static var options: Options {
        var options = Options()
        options.titlePage = true
        options.title = "Shepherd verses"
        return options
    }

    @Test func summaryListsRanges() {
        #expect(Documents(comparison: Self.comparison, options: Self.options).titleSummary() == "4 verses: Psalm 23:1–3; John 3:16")
    }

    @Test func keyExplainsWhatIsMarked() {
        let lines = Documents(comparison: Self.comparison, options: Self.options).keyLines().map { $0.map(\.text).joined() }
        #expect(lines.count == 4, "\(lines)")
        #expect(lines[0].hasPrefix("Words used once · twice · three times"))
        #expect(lines[1].hasPrefix("Opening words /"))
        #expect(lines[2].hasPrefix("/ Closing words"))
        #expect(lines[3].hasPrefix("word[Psalm 23:2]"))
        // The samples are marked as the verses are: "once" in the once color.
        let once = Documents(comparison: Self.comparison, options: Self.options).keyLines()[0].first { $0.text == "once" }
        #expect(once?.color == .blue)
    }

    @Test func keyFollowsTheSettings() {
        var options = Self.options
        options.markWords = false
        options.uniqueEnding.enabled = false
        options.referencePlacement = .endOfVerse
        let lines = Documents(comparison: Self.comparison, options: options).keyLines().map { $0.map(\.text).joined() }
        #expect(lines.count == 1, "\(lines)")
        #expect(lines[0].hasPrefix("Opening words"))
    }

    @Test func htmlStartsWithTheTitlePage() {
        var options = Self.options
        options.countMarkers = true
        let html = String(decoding: Documents(comparison: Self.comparison, options: options).html(), as: UTF8.self)
        #expect(html.contains("<h1>Shepherd verses</h1>"))
        #expect(html.contains("<title>Shepherd verses</title>"))
        #expect(html.contains("page-break-after:always"))
        #expect(!html.contains("class=\"legend\""), "the title page's key replaces the short one")
        #expect(html.range(of: "Shepherd verses</h1>")!.lowerBound < html.range(of: "id=\"verse-0\"")!.lowerBound)
    }

    @Test func blankTitleUsesTheDefault() {
        var options = Self.options
        options.title = "  "
        #expect(Documents(comparison: Self.comparison, options: options).title == Options.defaultTitle)
    }

    @Test func rtfHasATitleAndPageBreak() {
        let rtf = String(decoding: Documents(comparison: Self.comparison, options: Self.options).rtf(), as: UTF8.self)
        #expect(rtf.contains("Shepherd verses"))
        #expect(rtf.contains("\\page"))
    }

    @Test func pdfVersesStartOnTheNextPage() throws {
        let without = try #require(PDFDocument(data: try Documents(comparison: Self.comparison, options: Options()).pdf().data))
        let with = try #require(PDFDocument(data: try Documents(comparison: Self.comparison, options: Self.options).pdf().data))
        #expect(with.pageCount == without.pageCount + 1)
        #expect(with.page(at: 0)?.string?.contains("Shepherd verses") == true)
        #expect(with.page(at: 1)?.string?.contains("Psalm 23:1") == true)
    }

    @Test func flashcardsStartWithATitleCard() throws {
        var options = Self.options
        options.flashcards = true; options.customPage = true; options.width = 5; options.height = 3
        let document = try #require(PDFDocument(data: try Documents(comparison: Self.comparison, options: options).pdf().data))
        #expect(document.pageCount == 2 + 4 * 2)
        #expect(document.page(at: 0)?.string?.contains("Shepherd verses") == true)
        #expect(document.page(at: 1)?.string?.contains("Key") == true)
        // The key's lines are lines of their own.
        #expect((document.page(at: 1)?.string?.components(separatedBy: .newlines).count ?? 0) >= 4)
    }

    @Test func cardBacksListingSeveralVersesBreakLines() throws {
        // Two verses share "Shared words", so a word card's back lists both, each on its own line.
        var options = Options()
        options.flashcards = true; options.customPage = true; options.width = 5; options.height = 3
        options.cardFrontContent = .words; options.cardBackContent = .verseText
        options.cardWordCounts = CardWordCounts(2)
        let document = try #require(PDFDocument(data: try Documents(comparison: DocumentTests.pair, options: options).pdf().data))
        let back = try #require(document.page(at: 1)?.string)
        #expect(back.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count >= 2, "\(back)")
    }
}

struct HTMLEscapingTests {
    @Test func specialCharactersAreEscapedAndNotesKeepTheirLines() {
        #expect(escapeHTML("plain") == "plain")
        #expect(escapeHTML(#"a & b < c > d "e" é"#) == "a &amp; b &lt; c &gt; d &quot;e&quot; é")
        let documents = Documents(comparison: Comparison([Verse(book: "Test", chapter: 1, number: 1, text: "Hi.")]), options: Options())
        let html = documents.htmlRuns([Run(text: "x < y\nz", bold: true, note: true), Run(text: "w", superscripted: true, target: 3)], links: true)
        #expect(html == ##"<strong>x &lt; y<br>z</strong><sup><a href="#verse-3">w</a></sup>"##)
    }
}

struct EmptyComparisonTests {
    /// The title page's key used one of the list's verses as its example reference, so an empty list crashed.
    @Test func titlePageWithNoVersesDoesNotCrash() {
        var options = Options()
        options.titlePage = true
        let documents = Documents(comparison: Comparison([], unit: .longestPhrases()), options: options)
        #expect(String(decoding: documents.html(), as: UTF8.self).contains("0 verses"))
        #expect(!documents.titleCard().back.isEmpty)
    }
}
