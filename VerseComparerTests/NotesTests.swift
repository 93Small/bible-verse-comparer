import Testing
import Foundation
import PDFKit
@testable import Bible_Verse_Comparer

@Suite("Verse notes")
struct NotesTests {
    private static let comparison = Comparison([
        Verse(book: "Test", chapter: 1, number: 1, text: "Alpha shared words."),
        Verse(book: "Test", chapter: 1, number: 2, text: "Beta shared words."),
    ])

    private func options(_ notes: [String: String] = ["Test 1:1": "Compare <this>\nwith verse 2"]) -> Options {
        var options = Options()
        options.verseNotes = notes
        return options
    }

    @Test func notesFollowTheirVerseInHTML() {
        let html = String(decoding: Documents(comparison: Self.comparison, options: options()).html(), as: UTF8.self)
        #expect(html.contains("<em><br>Compare &lt;this&gt;<br>with verse 2</em>"))
        // Only the verse with a note gets one, and it comes after that verse's text.
        let verse1 = try? #require(html.range(of: "id=\"verse-0\""))
        let note = try? #require(html.range(of: "Compare &lt;this&gt;"))
        let verse2 = try? #require(html.range(of: "id=\"verse-1\""))
        if let verse1, let note, let verse2 { #expect(verse1.upperBound < note.lowerBound && note.upperBound < verse2.lowerBound) }
        #expect(html.components(separatedBy: "<br>").count == 3)  // the note's own line, and its second line
    }

    @Test func notesCanBeLeftOutWithoutLosingThem() {
        var hidden = options()
        hidden.includeNotes = false
        let html = String(decoding: Documents(comparison: Self.comparison, options: hidden).html(), as: UTF8.self)
        #expect(!html.contains("Compare &lt;this"))
        #expect(hidden.verseNotes["Test 1:1"] != nil)
    }

    @Test func blankNotesShowNothing() {
        let documents = Documents(comparison: Self.comparison, options: options(["Test 1:1": "  \n "]))
        #expect(documents.noteRuns(0).isEmpty)
        #expect(documents.full(0).allSatisfy { !$0.note })
    }

    @Test func notesAreInRTFAndPDF() throws {
        let documents = Documents(comparison: Self.comparison, options: options())
        let rtf = String(decoding: documents.rtf(), as: UTF8.self)
        #expect(rtf.contains("Compare <this>\\line with verse 2"))
        let pdf = try #require(PDFDocument(data: try documents.pdf().data))
        let text = (0..<pdf.pageCount).compactMap { pdf.page(at: $0)?.string }.joined()
        #expect(text.contains("Compare <this>"))
    }

    @Test func notesGoOnTheBacksOfFlashCards() {
        var options = options()
        options.flashcards = true
        options.cardFrontContent = .verseReference
        options.cardBackContent = .verseText
        let documents = Documents(comparison: Self.comparison, options: options)
        let backs = documents.flashcards.map { documents.cardBack($0).map(\.text).joined() }
        #expect(backs.first?.hasSuffix("\nCompare <this>\nwith verse 2") == true)
        #expect(backs.last?.contains("Compare") == false)
        // Not on the front.
        #expect(documents.flashcards.allSatisfy { !documents.card(.verseReference, flashcard: $0).contains(where: \.note) })
    }

    @Test func notesChangeTheMarkingKey() {
        #expect(options().markingKey != Options().markingKey)
    }

    @MainActor @Test func savedUndoableAndKeptThroughReset() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.undoManager = undo
        model.input = "John 3:16\nJohn 3:17"
        #expect(model.listVerses().map(\.reference) == ["John 3:16", "John 3:17"])

        undo.beginUndoGrouping()
        model.setNotes(["John 3:16": "  God's love  \n", "John 3:17": "   "], include: true)
        undo.endUndoGrouping()
        #expect(model.options.verseNotes == ["John 3:16": "God's love"])
        #expect(undo.undoActionName == "Edit Notes")

        undo.beginUndoGrouping()
        model.options.numberVerses = true
        model.restoreDefaults()
        undo.endUndoGrouping()
        #expect(model.options.verseNotes == ["John 3:16": "God's love"])
        await model.finishPendingWork()

        let reopened = AppModel(defaults: defaults)
        await reopened.finishPendingWork()
        #expect(reopened.options.verseNotes == ["John 3:16": "God's love"])

        // Applying a marking style leaves the notes alone.
        if let style = MarkingStyle.builtIn.first { reopened.applyMarkingStyle(style) }
        #expect(reopened.options.verseNotes == ["John 3:16": "God's love"])

        undo.undo()  // the reset
        undo.undo()  // the notes
        #expect(model.options.verseNotes.isEmpty)
        await model.finishPendingWork()
    }
}
