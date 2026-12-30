import Foundation

/// The Treasury of Scripture Knowledge (R. A. Torrey's edition of the 1830s work, public domain): for the
/// words and phrases of each verse, other verses on the same subject. 29,000 verses have entries.
final class TreasuryOfScripture: Sendable {
    /// A word or phrase of a verse and the references the Treasury gives for it ("Proverbs 8:22-24").
    struct Entry: Sendable, Equatable {
        let word: String
        let references: [String]
    }
    // TSK.bin, as Tools/tsk.py describes. A verse or a run of verses in one chapter is packed in a UInt32:
    // book << 24 | chapter << 16 | first << 8 | last, the book counted from 0 for Genesis.
    /// The verses that have entries, ascending.
    private let verseCodes: [UInt32]
    /// Where each verse's entries start in `entryWords` (one more than there are verses).
    private let entryStarts: [UInt32]
    /// Each entry's word or phrase, as an index in `words`.
    private let entryWords: [UInt32]
    /// Where each entry's references start in `references` (one more than there are entries).
    private let referenceStarts: [UInt32]
    private let references: [UInt32]
    private let words: [String]
    /// The KJV's names for the 66 books, for writing references.
    private let bookNames: [String]

    /// About how many bytes the Treasury keeps (for the tests' check that it stays small).
    var storedBytes: Int {
        4 * (verseCodes.count + entryStarts.count + entryWords.count + referenceStarts.count + references.count)
            + (words + bookNames).reduce(0) { $0 + 16 + $1.utf8.count }
    }

    init(contentsOf url: URL) throws {
        let damaged = AppFailure("The Treasury of Scripture Knowledge file is damaged.")
        let data = try Data(contentsOf: url)
        var offset = 0
        func uint32s(_ count: Int) throws -> [UInt32] {
            guard count >= 0, count <= (data.count - offset) / 4 else { throw damaged }
            let values = data.withUnsafeBytes { raw in
                (0..<count).map { UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: offset + $0 * 4, as: UInt32.self)) }
            }
            offset += count * 4
            return values
        }
        func lines(_ byteCount: Int) throws -> [String] {
            guard byteCount >= 0, byteCount <= data.count - offset,
                  let text = String(data: data[data.startIndex + offset ..< data.startIndex + offset + byteCount], encoding: .utf8) else { throw damaged }
            offset += byteCount
            return text.components(separatedBy: "\n")
        }
        guard data.prefix(4) == Data("TSK2".utf8) else { throw damaged }
        offset = 4
        let counts = try uint32s(5).map(Int.init)
        verseCodes = try uint32s(counts[0])
        entryStarts = try uint32s(counts[0] + 1)
        entryWords = try uint32s(counts[1])
        referenceStarts = try uint32s(counts[1] + 1)
        references = try uint32s(counts[2])
        words = try lines(counts[3])
        bookNames = try lines(counts[4])
        // Every offset and index points inside its array, so lookups never need to check.
        func ascending(_ starts: [UInt32], ending count: Int) -> Bool {
            starts.first == 0 && starts.last == UInt32(count) && zip(starts, starts.dropFirst()).allSatisfy { $0 <= $1 }
        }
        guard offset == data.count, bookNames.count == Canon.books.count,
              ascending(entryStarts, ending: entryWords.count), ascending(referenceStarts, ending: references.count),
              entryWords.allSatisfy({ Int($0) < words.count }),
              verseCodes.allSatisfy({ Int($0 >> 24) < Canon.books.count }),
              references.allSatisfy({ Int($0 >> 24) < Canon.books.count }) else { throw damaged }
    }

    /// The Treasury that ships with the app, read the first time it's needed; nil if missing.
    static let shared: TreasuryOfScripture? = Bundle.main.resourceURL.flatMap {
        try? TreasuryOfScripture(contentsOf: $0.appendingPathComponent("TSK").appendingPathComponent("TSK.bin"))
    }

    private static func code(book: Int, chapter: Int, first: Int, last: Int) -> UInt32? {
        guard (0..<Canon.books.count).contains(book), (1...255).contains(chapter), (1...255).contains(first), (first...255).contains(last) else { return nil }
        return UInt32(book) << 24 | UInt32(chapter) << 16 | UInt32(first) << 8 | UInt32(last)
    }

    /// Where the verse's entries are in `entryWords`, if it has any.
    private func entryRange(bookPosition position: Int, chapter: Int, number: Int) -> Range<Int>? {
        guard let code = Self.code(book: position, chapter: chapter, first: number, last: number) else { return nil }
        var low = 0, high = verseCodes.count
        while low < high {
            let mid = (low + high) >> 1
            if verseCodes[mid] < code { low = mid + 1 } else { high = mid }
        }
        guard low < verseCodes.count, verseCodes[low] == code else { return nil }
        return Int(entryStarts[low]) ..< Int(entryStarts[low + 1])
    }

    private func entryRange(book: String, chapter: Int, number: Int) -> Range<Int>? {
        guard let position = Canon.position(ofBook: bookKey(book)) else { return nil }
        return entryRange(bookPosition: position, chapter: chapter, number: number)
    }

    private func referenceCodes(ofEntry index: Int) -> ArraySlice<UInt32> {
        references[Int(referenceStarts[index]) ..< Int(referenceStarts[index + 1])]
    }

    /// "Proverbs 8:22-24", with `dash` between the verses of a run.
    private func reference(_ code: UInt32, dash: String = "-") -> String {
        let first = (code >> 8) & 0xFF, last = code & 0xFF
        return "\(bookNames[Int(code >> 24)]) \((code >> 16) & 0xFF):\(first)" + (first == last ? "" : "\(dash)\(last)")
    }

    /// The entries for a verse, in the verse's order ("Genesis 1:1": "beginning", then "God").
    func entries(for reference: String) -> [Entry] {
        let parts = reference.split(separator: " ")
        guard parts.count > 1 else { return [] }
        let numbers = parts.last!.split(separator: ":")
        guard numbers.count == 2, let chapter = Int(numbers[0]), let number = Int(numbers[1]),
              let range = entryRange(book: parts.dropLast().joined(separator: " "), chapter: chapter, number: number) else { return [] }
        return range.map { Entry(word: words[Int(entryWords[$0])], references: referenceCodes(ofEntry: $0).map { self.reference($0) }) }
    }

    /// A verse (or a few in a row) the Treasury gives for verses of the list.
    struct Suggestion: Identifiable, Sendable {
        /// As written in the verse list: "Proverbs 8:22–24".
        let reference: String
        let verses: [Verse]
        /// The listed verses pointing to it, each with the word or phrase it was given for.
        var sources: [(reference: String, word: String)]
        var id: String { reference }
        /// "Linked from “loved” in John 3:16 and “commendeth” in Romans 5:8"
        var reason: String {
            let parts = sources.map { "“\($0.word)” in \($0.reference)" }
            return "Linked from " + (parts.count > 1 ? parts.dropLast().joined(separator: ", ") + " and " + parts.last! : parts.first ?? "")
        }
    }

    /// The verses the Treasury gives for the listed `verses`, as found in `bible`, leaving out ones
    /// already listed. Those given for the most listed verses come first, then in Bible order.
    func suggestions(for verses: [Verse], in bible: Bible) -> [Suggestion] {
        // Pre-index each canonical book's rows once so target lookups avoid dictionary hashing.
        let bookRows: [[Verse]?] = Canon.books.map { bible.books[$0] }
        var listedCodes = Set<UInt32>(minimumCapacity: verses.count)
        var listedRefs = Set<String>()
        var lastBook = "", lastPos: Int? = nil
        func position(ofBook book: String) -> Int? {
            if book != lastBook {
                lastBook = book
                lastPos = Canon.position(ofBook: bookKey(book))
            }
            return lastPos
        }
        for verse in verses {
            if let pos = position(ofBook: verse.book),
               let code = Self.code(book: pos, chapter: verse.chapter, first: verse.number, last: verse.number) {
                listedCodes.insert(code)
            } else {
                listedRefs.insert(verse.reference)
            }
        }
        var found = [UInt32: Suggestion]()
        found.reserveCapacity(min(verses.count * 8, 24_000))
        var unavailable = Set<UInt32>()
        for verse in verses {
            guard let pos = position(ofBook: verse.book),
                  let range = entryRange(bookPosition: pos, chapter: verse.chapter, number: verse.number) else { continue }
            let verseRef = verse.reference
            for entry in range {
                let word = words[Int(entryWords[entry])]
                for code in referenceCodes(ofEntry: entry) {
                    if let idx = found.index(forKey: code) {
                        let sources = found[idx].value.sources
                        if sources.last?.reference != verseRef && !sources.contains(where: { $0.reference == verseRef }) {
                            found.values[idx].sources.append((verseRef, word))
                        }
                        continue
                    }
                    // Fast reject for single-verse references already in the list.
                    if ((code >> 8) & 0xFF) == (code & 0xFF) && listedCodes.contains(code) { continue }
                    guard !unavailable.contains(code) else { continue }
                    let rows = Self.verses(code, in: bookRows)
                    guard !rows.isEmpty else { unavailable.insert(code); continue }
                    let allListed: Bool
                    if rows.count == 1 {
                        allListed = listedCodes.contains(code) || (!listedRefs.isEmpty && listedRefs.contains(rows[0].reference))
                    } else {
                        let bookMask = code & 0xFFFF_0000
                        allListed = rows.allSatisfy { row in
                            let single = bookMask | (UInt32(row.number) << 8) | UInt32(row.number)
                            return listedCodes.contains(single) || (!listedRefs.isEmpty && listedRefs.contains(row.reference))
                        }
                    }
                    if allListed { unavailable.insert(code); continue }
                    found[code] = Suggestion(reference: reference(code, dash: "–"), verses: rows, sources: [(verseRef, word)])
                }
            }
        }
        // Codes are in Bible order, and a run sorts after a single verse it starts with.
        return found.sorted { a, b in
            if a.value.sources.count != b.value.sources.count { return a.value.sources.count > b.value.sources.count }
            return a.key < b.key
        }.map(\.value)
    }

    /// The verses a packed reference names in `bookRows`, or none if the bible lacks its first or last verse.
    private static func verses(_ code: UInt32, in bookRows: [[Verse]?]) -> [Verse] {
        guard let rows = bookRows[Int(code >> 24)] else { return [] }
        let chapter = Int((code >> 16) & 0xFF), first = Int((code >> 8) & 0xFF), last = Int(code & 0xFF)
        var low = 0, high = rows.count
        while low < high {
            let mid = (low + high) >> 1
            let row = rows[mid]
            if row.chapter < chapter || (row.chapter == chapter && row.number < first) { low = mid + 1 } else { high = mid }
        }
        guard low < rows.count, rows[low].chapter == chapter, rows[low].number == first else { return [] }
        if first == last { return [rows[low]] }
        var end = low + 1
        while end < rows.count && rows[end].chapter == chapter && rows[end].number <= last { end += 1 }
        guard rows[end - 1].number == last else { return [] }
        return Array(rows[low..<end])
    }
}
