import Testing
import Foundation
import AppKit
import PDFKit
@testable import Bible_Verse_Comparer

@Suite("Bible loading and reference lookup")
struct BibleTests {
    @Test func loadsWholeBible() {
        #expect(bundledBible.verses.count == 31102)
        #expect(bundledBible.books.count == 66)
    }

    @Test func selectionPreservesOrderAndRemovesDuplicates() {
        let selection = bundledBible.select("John 3:16-17\nActs 1:1\nJohn 3:16")
        #expect(selection.errors.isEmpty)
        #expect(selection.verses.map(\.reference) == ["John 3:16", "John 3:17", "Acts 1:1"])
        #expect(selection.duplicates == 1)
    }

    @Test func rejectsInvalidEndpoint() {
        #expect(!bundledBible.select("John 3:16-999").errors.isEmpty)
    }

    @Test func crossChapterRange() {
        #expect(bundledBible.select("John 3:36-4:2").verses.map(\.reference) == ["John 3:36", "John 4:1", "John 4:2"])
    }

    @Test func wholeChapter() {
        #expect(bundledBible.select("Psalms 119").verses.count == 176)
    }

    /// Whole books, ranges across books, testaments and the whole Bible: their verse counts and ends.
    @Test(arguments: [
        ("Bible", 31_102, "Genesis 1:1", "Revelation 22:21"),
        ("Whole Bible", 31_102, "Genesis 1:1", "Revelation 22:21"),
        ("Genesis–Revelation", 31_102, "Genesis 1:1", "Revelation 22:21"),
        ("Genesis 1:1-Revelation 22:21", 31_102, "Genesis 1:1", "Revelation 22:21"),
        ("Old Testament", 23_145, "Genesis 1:1", "Malachi 4:6"),
        ("NT", 7_957, "Matthew 1:1", "Revelation 22:21"),
        ("Genesis", 1_533, "Genesis 1:1", "Genesis 50:26"),
        ("1 John", 105, "1 John 1:1", "1 John 5:21"),
        ("Matthew-John", 3_779, "Matthew 1:1", "John 21:25"),
        ("Isaiah 40-Malachi 4", 4_724, "Isaiah 40:1", "Malachi 4:6"),
        ("Genesis 50-Exodus 1", 48, "Genesis 50:1", "Exodus 1:22"),
        ("Genesis 50:26-Exodus 1:1", 2, "Genesis 50:26", "Exodus 1:1"),
        ("Genesis 1-Genesis 2", 56, "Genesis 1:1", "Genesis 2:25"),
    ])
    func wholeBooksAndRangesAcrossBooks(input: String, count: Int, first: String, last: String) {
        let selection = bundledBible.select(input)
        #expect(selection.errors.isEmpty, "\(selection.errors)")
        #expect(selection.verses.count == count)
        #expect(selection.verses.first?.reference == first && selection.verses.last?.reference == last)
    }

    /// Ranges across books that can't be read say why, and ordinary ranges are read as before.
    @Test func rangesAcrossBooksReportTheirMistakes() {
        #expect(bundledBible.select("Revelation-Genesis").errors.first?.contains("comes after") == true)
        #expect(bundledBible.select("Genesis 51-Exodus 1").errors.first?.contains("invalid range endpoints") == true)
        #expect(bundledBible.select("Jo").errors.first?.contains("could be") == true)
        #expect(bundledBible.select("Hezekiah").errors.first?.contains("book not found") == true)
        #expect(bundledBible.select("John 3:16-4:2").verses.count == 23)
        #expect(bundledBible.select("Genesis-Genesis").verses.count == 1_533)
    }

    /// Regression: a chapter of Int.max used to overflow and crash the app.
    @Test(arguments: ["John 9223372036854775807", "John 9223372036854775807:1", "John 99999999999999999999999"])
    func hugeChapterNumbersReportAnError(input: String) {
        let selection = bundledBible.select(input)
        #expect(selection.verses.isEmpty)
        #expect(!selection.errors.isEmpty)
    }

    @Test(arguments: [
        ("John", "john"), ("Jn", "john"), ("Psalm", "psalms"), ("Ps", "psalms"), ("Ps.", "psalms"),
        ("Rom", "romans"), ("1 Cor", "1corinthians"), ("I Corinthians", "1corinthians"), ("II Kings", "2kings"),
        ("First John", "1john"), ("1st Jn", "1john"), ("3rd John", "3john"), ("Song of Songs", "songofsolomon"),
        ("Phil", "philippians"), ("Philem", "philemon"), ("Revelations", "revelation"), ("Is", "isaiah"),
        ("Judg", "judges"), ("Jude", "jude"), ("Mt", "matthew"), ("Jas", "james"),
    ])
    func resolvesBookAbbreviations(typed: String, key: String) {
        #expect(bundledBible.resolveBook(typed) == .found(key))
    }

    @Test func ambiguousAbbreviationListsTheCandidates() {
        #expect(bundledBible.resolveBook("Jo") == .ambiguous(["Job", "Joel", "John", "Jonah", "Joshua"]))
        let errors = bundledBible.select("Jud 1:1").errors
        #expect(errors.count == 1)
        #expect(errors.first?.contains("Jude, Judges") == true)
    }

    @Test func unknownBookIsNotFound() {
        #expect(bundledBible.resolveBook("Hezekiah") == .missing)
        #expect(bundledBible.select("Hezekiah 1:1").errors.first?.contains("book not found") == true)
    }

    @Test(arguments: [
        ("In the beginning", "In the beginning"),
        ("  In  the\tbeginning\n", "In the beginning"),
        ("God’s word", "God’s word"),
        ("non\u{00A0}breaking", "non breaking"),
        ("ideographic\u{3000}space", "ideographic space"),
        ("", ""),
    ])
    func whitespaceIsNormalized(raw: String, expected: String) {
        #expect(Bible.normalized(raw) == expected)
    }

    /// A chosen folder is untrusted: an oversized "book" is refused before it is read into memory.
    @Test func oversizedBookFileIsRefused() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Huge \(UUID().uuidString.prefix(6))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Jude.json")
        #expect(FileManager.default.createFile(atPath: file.path, contents: Data("{}".utf8)))
        // A sparse file: reports 33 MB without writing 33 MB to disk.
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: UInt64(Bible.maxBookFileSize) + 1_048_576)
        try handle.close()
        #expect { try Bible(folder: folder) } throws: { error in
            error.localizedDescription.contains("Jude.json") && error.localizedDescription.contains("too large")
        }
    }

    @Test func tooManyBookFilesAreRefused() throws {
        let maximumBookCount = 256
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Many Books \(UUID().uuidString.prefix(6))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for index in 0...maximumBookCount {
            let file = folder.appendingPathComponent("Book\(index).json")
            #expect(FileManager.default.createFile(atPath: file.path, contents: Data("{}".utf8)))
        }
        #expect { try Bible(folder: folder) } throws: { error in
            error.localizedDescription.contains("more than \(maximumBookCount)")
        }
    }

    @Test func excessiveAggregateBookSizeIsRefused() throws {
        let maximumFolderSize = 256 * 1_048_576
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Large Bible \(UUID().uuidString.prefix(6))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let fileCount = maximumFolderSize / Bible.maxBookFileSize + 1
        for index in 0..<fileCount {
            let file = folder.appendingPathComponent("Book\(index).json")
            #expect(FileManager.default.createFile(atPath: file.path, contents: Data()))
            let handle = try FileHandle(forWritingTo: file)
            try handle.truncate(atOffset: UInt64(Bible.maxBookFileSize))
            try handle.close()
        }
        #expect { try Bible(folder: folder) } throws: { error in
            error.localizedDescription.contains("total limit")
        }
    }

    @Test func abbreviationsWorkInReferences() {
        let selection = bundledBible.select("Ps 23:1\nJn 3:16\nII Kings 2:11")
        #expect(selection.errors.isEmpty)
        #expect(selection.verses.map(\.reference) == ["Psalms 23:1", "John 3:16", "2 Kings 2:11"])
    }
}

@Suite("Book name completion")
@MainActor
struct BookCompletionTests {
    @Test(arguments: [
        ("Jo", ["Job", "Joel", "John", "Jonah", "Joshua"]),
        ("1 Jo", ["1 John"]),
        ("First Jo", ["1 John"]),
        ("Jn", ["John"]),
        ("Song of S", ["Song of Solomon"]),
        ("Phil", ["Philemon", "Philippians"]),
        ("Hez", []),
    ])
    func completesBookNames(typed: String, expected: [String]) {
        #expect(bundledBible.completions(for: typed) == expected)
    }

    /// The editor finds the partly typed name before the insertion point.
    @Test(arguments: [
        ("Jo", "Jo"), ("John 3:16\n1 Co", "1 Co"), ("- Ro", "Ro"), ("2. Ps", "Ps"), ("Gen 1:1; Ex", "Ex"),
        ("Song of S", "Song of S"), ("John 3", nil), ("John 3:1", nil), ("", nil),
    ] as [(String, String?)])
    func findsThePartlyTypedName(text: String, expected: String?) {
        let view = VerseListEditor.TextView()
        view.string = text
        view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        let range = view.bookNameRange()
        #expect(range.map { (text as NSString).substring(with: $0) } == expected)
    }
}

@Suite("What each line of the verse list selects")
struct LineNoteTests {
    @Test func eachLineGetsItsCountOrProblem() {
        let notes = AppModel.lineNotes("Ps 23\n\nJohn 3:16-17\nPs 23:1\nJo 1:1\nJohn 3:16-18", in: bundledBible)
        #expect(notes[0] == AppModel.LineNote(text: "6 verses", problem: false))
        #expect(notes[1] == nil, "blank lines have no note")
        #expect(notes[2]?.text == "2 verses")
        #expect(notes[3]?.text == "already listed")
        #expect(notes[4]?.problem == true)
        #expect(notes[4]?.text.hasPrefix("⚠︎ “Jo” could be") == true, "\(notes[4]?.text ?? "")")
        #expect(notes[5]?.text == "1 new of 3")
    }
}
