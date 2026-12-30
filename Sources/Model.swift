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
        // Group by book caching the previous book's key (all verses of a book arrive contiguously),
        // and only sort a book if it isn't already strictly ordered by (chapter, number).
        var grouped = [String: [Verse]](minimumCapacity: 66)
        var lastBook = "", lastKey = ""
        for verse in result {
            if verse.book != lastBook {
                lastBook = verse.book
                lastKey = bookKey(verse.book)
            }
            grouped[lastKey, default: []].append(verse)
        }
        for key in grouped.keys {
            guard var rows = grouped[key] else { continue }
            var sorted = true
            for i in 1..<rows.count {
                let a = rows[i - 1], b = rows[i]
                if a.chapter > b.chapter || (a.chapter == b.chapter && a.number > b.number) {
                    sorted = false
                    break
                }
            }
            if !sorted {
                rows.sort { ($0.chapter, $0.number) < ($1.chapter, $1.number) }
                grouped[key] = rows
            }
            // Sorted rows make duplicates adjacent, so no per-verse key strings are needed.
            for i in 1..<rows.count {
                let a = rows[i - 1], b = rows[i]
                if a.chapter == b.chapter && a.number == b.number {
                    throw AppFailure("Duplicate verse: \(b.reference)")
                }
            }
        }
        self.books = grouped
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
    private static let bulletPrefixRegex = try! NSRegularExpression(pattern: #"^(?:[-•*]\s+|\d+[.)]\s+)"#)
    /// Binary search over rows sorted by (chapter, verse): first index at or after the given position.
    private static func lowerBound(_ rows: [Verse], _ chapter: Int, _ number: Int) -> Int {
        var low = 0, high = rows.count
        while low < high {
            let mid = (low + high) / 2
            if (rows[mid].chapter, rows[mid].number) < (chapter, number) { low = mid + 1 } else { high = mid }
        }
        return low
    }
    /// Names for more than one book: the whole Bible and each testament, by `bookKey`.
    private static let collections: [String: Range<Int>] = [
        "bible": 0..<Canon.books.count, "wholebible": 0..<Canon.books.count, "thebible": 0..<Canon.books.count,
        "oldtestament": 0..<Canon.oldTestamentCount, "ot": 0..<Canon.oldTestamentCount,
        "newtestament": Canon.oldTestamentCount..<Canon.books.count, "nt": Canon.oldTestamentCount..<Canon.books.count,
    ]
    /// A book name, optionally with a chapter and a verse: one end of a range across books.
    private static let positionRegex = try! NSRegularExpression(pattern: #"^(.+?)(?:\s+(\d+)(?:\s*:\s*(\d+))?)?$"#)

    /// The verses of a reference naming more than one chapter's worth by book: "Bible" (or "Whole Bible"),
    /// "Old Testament" ("OT"), "New Testament" ("NT"), a whole book ("Genesis", "1 John"), or a range
    /// across books ("Genesis-Revelation", "Matthew-John", "Isaiah 40-Malachi 4", "Genesis 1:1-Exodus 2:10"),
    /// in Bible order. Nil for any other reference (such as "John 3:16-4:2"), which `select` reads.
    func spannedVerses(_ ref: String) -> Result<[Verse], AppFailure>? {
        if let range = Self.collections[bookKey(ref)] {
            // The whole Bible also takes any books of a Bible folder that aren't among the 66.
            var found = Canon.books[range].flatMap { books[$0] ?? [] }
            if range == 0..<Canon.books.count {
                found += verses.filter { Canon.position(ofBook: bookKey($0.book)) == nil }
            }
            return found.isEmpty ? .failure(AppFailure("no verses found for \(ref).")) : .success(found)
        }
        let sides = ref.split(separator: "-", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        // A range across books names a book after the dash; "John 3:16-18" and "John 3:16-4:2" don't.
        if sides.count == 2 {
            guard sides[1].contains(where: \.isLetter) else { return nil }
            return spannedRange(from: sides[0], to: sides[1], ref)
        }
        // A book on its own, with no chapter: the whole book.
        guard sides.count == 1, let last = ref.last, last.isLetter else { return nil }
        switch resolveBook(ref) {
        case .found(let key): return .success(books[key] ?? [])
        case .ambiguous(let names): return .failure(AppFailure("“\(ref)” could be \(names.joined(separator: ", ")). Type more of the book name."))
        case .missing: return .failure(AppFailure("book not found: \(ref)."))
        }
    }

    /// One end of a range across books: the book (by key), and the chapter and verse when given.
    private func position(_ text: String) -> Result<(key: String, chapter: Int?, verse: Int?), AppFailure> {
        let ns = text as NSString
        guard let match = Self.positionRegex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else {
            return .failure(AppFailure("unrecognized reference “\(text)”."))
        }
        // A number that's written but too large to read makes the whole position unreadable.
        var tooLarge = false
        func number(_ i: Int) -> Int? {
            let range = match.range(at: i)
            guard range.location != NSNotFound else { return nil }
            guard let value = Int(ns.substring(with: range)) else { tooLarge = true; return nil }
            return value
        }
        let book = ns.substring(with: match.range(at: 1))
        let chapter = number(2), verse = number(3)
        guard !tooLarge else { return .failure(AppFailure("chapter or verse number too large: \(text).")) }
        switch resolveBook(book) {
        case .found(let key): return .success((key, chapter, verse))
        case .ambiguous(let names): return .failure(AppFailure("“\(book)” could be \(names.joined(separator: ", ")). Type more of the book name."))
        case .missing: return .failure(AppFailure("book not found: \(book)."))
        }
    }

    /// The verses from `start` to `end` ("Genesis 1:1" to "Revelation 22:21"; a chapter or verse left off
    /// starts at the book's or chapter's beginning and ends at its end), through every book between.
    private func spannedRange(from start: String, to end: String, _ ref: String) -> Result<[Verse], AppFailure> {
        let from: (key: String, chapter: Int?, verse: Int?), to: (key: String, chapter: Int?, verse: Int?)
        switch (position(start), position(end)) {
        case (.failure(let failure), _), (_, .failure(let failure)): return .failure(failure)
        case (.success(let first), .success(let last)): from = first; to = last
        }
        let keys: [String]
        if from.key == to.key {
            keys = [from.key]
        } else {
            guard let first = Canon.position(ofBook: from.key), let last = Canon.position(ofBook: to.key) else {
                return .failure(AppFailure("a range across books needs two of the 66 books: \(ref)."))
            }
            guard first < last else { return .failure(AppFailure("\(start) comes after \(end) in the Bible: \(ref).")) }
            keys = Canon.books[first...last].filter { books[$0] != nil }
        }
        guard let firstRows = books[from.key], let lastRows = books[to.key] else { return .failure(AppFailure("no verses found for \(ref).")) }
        func exists(_ rows: [Verse], _ i: Int, _ chapter: Int, _ verse: Int?) -> Bool {
            i < rows.count && rows[i].chapter == chapter && (verse == nil || rows[i].number == verse)
        }
        // Where the range starts in the first book, and the index just past its end in the last.
        var startIndex = 0, endIndex = lastRows.count
        if let chapter = from.chapter {
            startIndex = Self.lowerBound(firstRows, chapter, from.verse ?? 0)
            guard exists(firstRows, startIndex, chapter, from.verse) else { return .failure(AppFailure("invalid range endpoints: \(ref).")) }
        }
        if let chapter = to.chapter {
            let at = Self.lowerBound(lastRows, chapter, to.verse ?? 0)
            guard exists(lastRows, at, chapter, to.verse) else { return .failure(AppFailure("invalid range endpoints: \(ref).")) }
            // Without a verse, the end is just past the chapter's last verse.
            endIndex = to.verse == nil ? lastRows[at...].prefix { $0.chapter == chapter }.endIndex : at + 1
        }
        if keys.count == 1 {
            guard startIndex < endIndex else { return .failure(AppFailure("invalid range endpoints: \(ref).")) }
            return .success(Array(firstRows[startIndex..<endIndex]))
        }
        var found = Array(firstRows[startIndex...])
        for key in keys.dropFirst().dropLast() { found += books[key] ?? [] }
        found += lastRows[..<endIndex]
        return .success(found)
    }

    /// The verses a list selects, in order without repeats; `references` counts the references written.
    struct Selection: Sendable { var verses: [Verse]; var errors: [String]; var duplicates: Int; var references = 0 }
    func select(_ input: String) -> Selection {
        let regex = Bible.referenceRegex
        var chosen = [Verse](), errors = [String](), seen = Set<String>(), duplicates = 0, references = 0
        for (line, raw) in input.components(separatedBy: .newlines).enumerated() {
            for part in raw.components(separatedBy: ";") {
                var ref = part.trimmingCharacters(in: .whitespaces)
                if let first = ref.first, first == "-" || first == "•" || first == "*" || first.isASCII && first.isNumber {
                    let nsRef = ref as NSString
                    if let prefix = Bible.bulletPrefixRegex.firstMatch(in: ref, range: NSRange(location: 0, length: nsRef.length)) {
                        ref = nsRef.substring(from: prefix.range.length)
                    }
                }
                if ref.contains("–") { ref = ref.replacingOccurrences(of: "–", with: "-") }
                if ref.contains("—") { ref = ref.replacingOccurrences(of: "—", with: "-") }
                if ref.isEmpty { continue }
                references += 1
                let ns = ref as NSString
                // A whole book, a range across books, or a testament or the whole Bible.
                if let spanned = spannedVerses(ref) {
                    switch spanned {
                    case .success(let found):
                        for verse in found { if seen.insert(verse.reference).inserted { chosen.append(verse) } else { duplicates += 1 } }
                    case .failure(let failure): errors.append("Line \(line + 1): \(failure.message)")
                    }
                    continue
                }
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
