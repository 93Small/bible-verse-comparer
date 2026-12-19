import Foundation

struct AppFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
struct Verse: Identifiable, Sendable {
    let book: String
    let chapter: Int
    let number: Int
    let text: String
    var reference: String { "\(book) \(chapter):\(number)" }
    var id: String { reference }
}
func bookKey(_ value: String) -> String {
    value.lowercased().filter { $0.isLetter || $0.isNumber }
}
// Immutable after initialization, so background lookups can safely share it.
final class Bible: Sendable {
    let verses: [Verse]
    let books: [String: [Verse]]
    init(folder: URL) throws {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension.lowercased() == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        let bookFiles = files.filter { $0.lastPathComponent.lowercased() != "books.json" }
        guard bookFiles.count <= Bible.maxBookFileCount else {
            throw AppFailure("Bible folder contains more than \(Bible.maxBookFileCount) book JSON files.")
        }
        var totalSize = 0
        for file in bookFiles {
            let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= Bible.maxBookFileSize else {
                throw AppFailure("\(file.lastPathComponent): File is larger than \(Bible.maxBookFileSize / 1_048_576) MB, too large for one Bible book.")
            }
            let (newTotal, overflow) = totalSize.addingReportingOverflow(size)
            guard !overflow, newTotal <= Bible.maxBibleFolderSize else {
                throw AppFailure("Bible folder JSON files exceed the \(Bible.maxBibleFolderSize / 1_048_576) MB total limit.")
            }
            totalSize = newTotal
        }
        let workerCount = min(bookFiles.count, 4)
        let results = Locked([(index: Int, result: Result<[Verse], Error>)]())
        // Book files are independent. A small fixed worker pool reduces launch time without
        // decoding all 66 JSON files simultaneously and causing a large transient memory spike.
        DispatchQueue.concurrentPerform(iterations: workerCount) { worker in
            var local = [(index: Int, result: Result<[Verse], Error>)]()
            for index in stride(from: worker, to: bookFiles.count, by: workerCount) {
                local.append((index, Result { try Bible.parse(bookFiles[index]) }))
            }
            results.withLock { $0.append(contentsOf: local) }
        }
        let parsed = results.withLock { $0 }.sorted { $0.index < $1.index }
        let verseCount = try parsed.reduce(into: 0) { count, item in count += try item.result.get().count }
        var result = [Verse]()
        result.reserveCapacity(verseCount)
        for item in parsed { result.append(contentsOf: try item.result.get()) }
        guard !result.isEmpty else { throw AppFailure("No Bible verses found in this folder.") }
        verses = result
        self.books = Dictionary(grouping: result, by: { bookKey($0.book) }).mapValues { $0.sorted { ($0.chapter, $0.number) < ($1.chapter, $1.number) } }
        // Sorted rows make duplicates adjacent, so no per-verse key strings are needed.
        for rows in self.books.values {
            for (a, b) in zip(rows, rows.dropFirst()) where a.chapter == b.chapter && a.number == b.number { throw AppFailure("Duplicate verse: \(b.reference)") }
        }
    }
    static let maxBookFileSize = 32 * 1_048_576
    static let maxBookFileCount = 256
    static let maxBibleFolderSize = 256 * 1_048_576
    /// Common abbreviations and alternate names that are not simple prefixes of the book name.
    /// Keys and values are `bookKey` forms; values only apply when that book is loaded.
    private static let aliases: [String: String] = [
        "dt": "deuteronomy", "lv": "leviticus", "nm": "numbers", "nb": "numbers", "jsh": "joshua",
        "jdg": "judges", "jdgs": "judges", "jg": "judges", "rth": "ruth", "jb": "job",
        "pss": "psalms", "psa": "psalms", "prv": "proverbs", "qoh": "ecclesiastes",
        "song": "songofsolomon", "songofsongs": "songofsolomon", "sos": "songofsolomon", "canticles": "songofsolomon",
        "ezk": "ezekiel", "dn": "daniel", "jl": "joel", "jon": "jonah", "zc": "zechariah", "zp": "zephaniah", "ml": "malachi",
        "mt": "matthew", "mk": "mark", "mrk": "mark", "lk": "luke", "jn": "john", "jhn": "john",
        "rm": "romans", "phil": "philippians", "php": "philippians", "phm": "philemon", "phlm": "philemon",
        "jas": "james", "jm": "james", "revelations": "revelation",
        "1jn": "1john", "2jn": "2john", "3jn": "3john", "1pt": "1peter", "2pt": "2peter",
    ]
    enum BookMatch: Equatable { case found(String), ambiguous([String]), missing }
    /// Resolves what the user typed to a loaded book: exact name, alias, or unique prefix,
    /// also accepting Roman-numeral and spelled-out ordinals ("II Kings", "First John", "1st John").
    func resolveBook(_ typed: String) -> BookMatch {
        let key = bookKey(typed)
        var candidates = [key]
        let ordinals: [(words: [String], digit: String)] = [(["iii", "third", "3rd"], "3"), (["ii", "second", "2nd"], "2"), (["i", "first", "1st"], "1")]
        for (words, digit) in ordinals {
            for word in words where key.hasPrefix(word) && key.count > word.count { candidates.append(digit + key.dropFirst(word.count)) }
        }
        var firstAmbiguity: [String]?
        for candidate in candidates {
            if books[candidate] != nil { return .found(candidate) }
            if let alias = Bible.aliases[candidate], books[alias] != nil { return .found(alias) }
            let matches = books.keys.filter { $0.hasPrefix(candidate) }.sorted()
            if matches.count == 1 { return .found(matches[0]) }
            if matches.count > 1, firstAmbiguity == nil { firstAmbiguity = matches.compactMap { books[$0]?.first?.book } }
        }
        return firstAmbiguity.map(BookMatch.ambiguous) ?? .missing
    }
    /// The book names a partly typed name could be completed to, alphabetically: those it's a prefix of
    /// (also as an ordinal, "First Jo" → 1 John), or the book an abbreviation stands for ("Jn" → John).
    func completions(for typed: String) -> [String] {
        let key = bookKey(typed)
        guard !key.isEmpty else { return [] }
        var candidates = [key]
        let ordinals: [(words: [String], digit: String)] = [(["iii", "third", "3rd"], "3"), (["ii", "second", "2nd"], "2"), (["i", "first", "1st"], "1")]
        for (words, digit) in ordinals {
            for word in words where key.hasPrefix(word) && key.count > word.count { candidates.append(digit + key.dropFirst(word.count)) }
        }
        var keys = Set<String>()
        for candidate in candidates {
            if let alias = Bible.aliases[candidate], books[alias] != nil { keys.insert(alias) }
            keys.formUnion(books.keys.filter { $0.hasPrefix(candidate) })
        }
        return keys.compactMap { books[$0]?.first?.book }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
    /// Collapses whitespace runs to single spaces; returns the text untouched (no allocation) when already clean.
    /// The check runs over contiguous UTF-8 bytes, which is ~15× faster than walking Unicode scalars of the
    /// bridged JSON strings; only verses containing non-ASCII text (about 6% of the KJV) take the full Unicode path.
    static func normalized(_ text: String) -> String {
        var text = text
        let asciiClean: Bool? = text.withUTF8 { bytes in
            var previousSpace = true
            for byte in bytes {
                if byte >= 0x80 { return nil }
                let space = byte == 0x20
                if (9...13).contains(byte) || (space && previousSpace) { return false }
                previousSpace = space
            }
            return !previousSpace
        }
        let clean = asciiClean ?? {
            var previousSpace = true
            for scalar in text.unicodeScalars {
                let space = scalar == " "
                if (!space && scalar.properties.isWhitespace) || (space && previousSpace) { return false }
                previousSpace = space
            }
            return !previousSpace
        }()
        if clean || text.isEmpty { return text }
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    // Reads JSONSerialization's NSArray/NSDictionary output directly; casting to [[String: Any]]
    // would eagerly bridge every row of the 31k-verse Bible into Swift dictionaries.
    private static func parse(_ file: URL) throws -> [Verse] {
        var result = [Verse]()
        func integer(_ value: Any?) -> Int? {
            if let number = value as? Int { return number }
            return (value as? String).flatMap(Int.init)
        }
        func read(_ object: NSDictionary, file: String) throws {
            if let nested = object["books"] as? NSArray {
                for case let book as NSDictionary in nested { try read(book, file: file) }; return
            }
            if let chapters = object["chapters"] as? NSArray, let book = (object["book_name"] ?? object["book"]) as? String {
                for chapter in chapters {
                    guard let chapter = chapter as? NSDictionary, let n = integer(chapter["chapter"]), n > 0, let rows = chapter["verses"] as? NSArray else { throw AppFailure("Invalid chapter in \(file).") }
                    for row in rows {
                        guard let row = row as? NSDictionary, let v = integer(row["verse"]), v > 0, let text = row["text"] as? String else { throw AppFailure("Invalid verse in \(file).") }
                        result.append(Verse(book: book, chapter: n, number: v, text: normalized(text)))
                    }
                }; return
            }
            if let rows = object["verses"] as? NSArray {
                for row in rows {
                    guard let row = row as? NSDictionary, let book = (row["book_name"] ?? row["book"]) as? String,
                          let c = integer(row["chapter"]), c > 0, let v = integer(row["verse"]), v > 0, let text = row["text"] as? String else { throw AppFailure("Invalid verse in \(file).") }
                    result.append(Verse(book: book, chapter: c, number: v, text: normalized(text)))
                }; return
            }
            throw AppFailure("\(file) has no supported verse data.")
        }
        do {
            guard let object = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? NSDictionary else { throw AppFailure("Top level must be an object.") }
            try read(object, file: file.lastPathComponent)
        } catch { throw AppFailure("\(file.lastPathComponent): \(error.localizedDescription)") }
        return result
    }
    private static let referenceRegex = try! NSRegularExpression(pattern: #"^(.+?)\s+(\d+)(?:\s*:\s*(\d+))?(?:\s*-\s*(?:(\d+)\s*:\s*)?(\d+))?$"#)
    /// Binary search over rows sorted by (chapter, verse): first index at or after the given position.
    private static func lowerBound(_ rows: [Verse], _ chapter: Int, _ number: Int) -> Int {
        var low = 0, high = rows.count
        while low < high {
            let mid = (low + high) / 2
            if (rows[mid].chapter, rows[mid].number) < (chapter, number) { low = mid + 1 } else { high = mid }
        }
        return low
    }
    /// The verses a list selects, in order without repeats; `references` counts the references written.
    struct Selection: Sendable { var verses: [Verse]; var errors: [String]; var duplicates: Int; var references = 0 }
    func select(_ input: String) -> Selection {
        let regex = Bible.referenceRegex
        var chosen = [Verse](), errors = [String](), seen = Set<String>(), duplicates = 0, references = 0
        for (line, raw) in input.components(separatedBy: .newlines).enumerated() {
            for part in raw.components(separatedBy: ";") {
                let ref = part.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: #"^(?:[-•*]\s+|\d+[.)]\s+)"#, with: "", options: .regularExpression).replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: "—", with: "-")
                if ref.isEmpty { continue }
                references += 1
                let ns = ref as NSString
                guard let match = regex.firstMatch(in: ref, range: NSRange(location: 0, length: ns.length)) else { errors.append("Line \(line + 1): unrecognized reference “\(ref)”."); continue }
                func group(_ i: Int) -> String? { let range = match.range(at: i); return range.location == NSNotFound ? nil : ns.substring(with: range) }
                let rows: [Verse]
                switch resolveBook(group(1)!) {
                case .found(let key): rows = books[key]!
                case .ambiguous(let names): errors.append("Line \(line + 1): “\(group(1)!)” could be \(names.joined(separator: ", ")). Type more of the book name."); continue
                case .missing: errors.append("Line \(line + 1): book not found: \(ref)."); continue
                }
                guard let chapter = Int(group(2)!) else { errors.append("Line \(line + 1): chapter number too large: \(ref)."); continue }
                let start = group(3).flatMap(Int.init), endChapter = group(4).flatMap(Int.init) ?? chapter, endVerse = group(5).flatMap(Int.init) ?? start
                let found: ArraySlice<Verse>
                if let start = start, let end = endVerse {
                    let first = Bible.lowerBound(rows, chapter, start), last = Bible.lowerBound(rows, endChapter, end)
                    func exists(_ i: Int, _ c: Int, _ v: Int) -> Bool { i < rows.count && rows[i].chapter == c && rows[i].number == v }
                    guard (chapter, start) <= (endChapter, end), exists(first, chapter, start), exists(last, endChapter, end) else { errors.append("Line \(line + 1): invalid range endpoints: \(ref)."); continue }
                    found = rows[first...last]
                } else {
                    guard group(5) == nil else { errors.append("Line \(line + 1): specify a starting verse for a range."); continue }
                    // prefix(while:) instead of searching for chapter + 1, which would overflow for Int.max.
                    found = rows[Bible.lowerBound(rows, chapter, 0)...].prefix { $0.chapter == chapter }
                }
                if found.isEmpty { errors.append("Line \(line + 1): no verses found for \(ref).") }
                for verse in found { if seen.insert(verse.reference).inserted { chosen.append(verse) } else { duplicates += 1 } }
            }
        }
        return Selection(verses: chosen, errors: errors, duplicates: duplicates, references: references)
    }
}
