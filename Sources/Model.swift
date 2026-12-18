import Foundation
import AppKit
import CoreText
import os
import UniformTypeIdentifiers

/// Font Manager enumeration is relatively expensive and the Mac's installed families don't change while
/// the app is running, so they're listed once. Fonts the app loads itself (FontStore) aren't in that
/// list, even once usable, so they're added here. PDF rendering and the font picker share the result.
enum InstalledFontCatalog {
    private struct State {
        let system: [String]
        /// Each font store's loaded families, by its folder.
        var loaded = [URL: [String]]()
        var families: [String]
        var set: Set<String>
    }
    private static let current: OSAllocatedUnfairLock<State> = {
        let system = NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }.sorted()
        return OSAllocatedUnfairLock(initialState: State(system: system, families: system, set: Set(system)))
    }()
    /// Read from render tasks as well as the main thread.
    static var families: [String] { current.withLock { $0.families } }
    static var familySet: Set<String> { current.withLock { $0.set } }
    /// Records the families a font store has loaded.
    static func setLoaded(_ families: [String], by store: URL) {
        current.withLock { state in
            state.loaded[store] = families
            state.set = Set(state.system).union(state.loaded.values.joined())
            state.families = state.set.sorted()
        }
    }
}

/// Font files the user has loaded for PDF, PNG and SVG pages, copied into the app's storage and made
/// available to this app only (nothing is installed on the Mac). They're registered again at each launch.
struct FontStore: Sendable {
    let folder: URL

    static let shared = FontStore(folder: (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        ?? FileManager.default.temporaryDirectory).appendingPathComponent("Fonts", isDirectory: true))
    static let maxFileSize = 50 * 1_048_576
    /// TrueType, OpenType and collections of them (.ttf, .otf, .ttc).
    static let supportedTypes: [UTType] = [.font]

    /// One stored font file and the families it holds (a collection can hold several).
    struct LoadedFont: Identifiable, Equatable {
        let url: URL
        let families: [String]
        var id: URL { url }
        var fileName: String { url.lastPathComponent }
    }

    /// The families a font file holds; empty if it isn't a readable font.
    static func families(in url: URL) -> [String] {
        let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor] ?? []
        let names = descriptors.compactMap { CTFontDescriptorCopyAttribute($0, kCTFontFamilyNameAttribute) as? String }
        return Array(Set(names)).sorted()
    }

    /// Every stored font file, in the order loaded.
    var fonts: [LoadedFont] {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return items.sorted { a, b in
            let dates = [a, b].map { (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast }
            return dates[0] < dates[1]
        }.compactMap { item in
            guard let file = (try? FileManager.default.contentsOfDirectory(at: item, includingPropertiesForKeys: nil))?.first else { return nil }
            let families = Self.families(in: file)
            return families.isEmpty ? nil : LoadedFont(url: file, families: families)
        }
    }

    /// Makes every stored font available to the app (at launch).
    func registerAll() {
        let fonts = fonts
        for font in fonts { CTFontManagerRegisterFontsForURL(font.url as CFURL, .process, nil) }
        InstalledFontCatalog.setLoaded(fonts.flatMap(\.families), by: folder)
    }

    /// Checks that the file is a font of reasonable size, copies it into the store and makes it available.
    /// Returns its families.
    func importFont(from source: URL) throws -> [String] {
        let accessing = source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }
        let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= Self.maxFileSize else { throw AppFailure("“\(source.lastPathComponent)” is larger than 50 MB. Choose a smaller font file.") }
        let families = Self.families(in: source)
        guard !families.isEmpty else { throw AppFailure("“\(source.lastPathComponent)” isn't a font this Mac can read. Choose a TrueType or OpenType font (.ttf, .otf or .ttc).") }
        // The same file loaded again is used where it is.
        if let existing = fonts.first(where: { $0.fileName == source.lastPathComponent && FileManager.default.contentsEqual(atPath: $0.url.path, andPath: source.path) }) {
            return existing.families
        }
        let destination = folder.appendingPathComponent(UUID().uuidString, isDirectory: true).appendingPathComponent(source.lastPathComponent)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: source, to: destination)
        var failure: Unmanaged<CFError>?
        guard CTFontManagerRegisterFontsForURL(destination as CFURL, .process, &failure) else {
            let installed = families.allSatisfy(InstalledFontCatalog.familySet.contains)
            try? FileManager.default.removeItem(at: destination.deletingLastPathComponent())
            // A font already installed on the Mac can't be loaded twice; it's in the list already.
            if installed { return families }
            throw AppFailure("“\(source.lastPathComponent)” couldn't be loaded: \((failure?.takeRetainedValue()).map { CFErrorCopyDescription($0) as String } ?? "the font may be damaged").")
        }
        InstalledFontCatalog.setLoaded(fonts.flatMap(\.families), by: folder)
        return families
    }

    /// Stops using a stored font file and deletes it.
    func remove(_ font: LoadedFont) {
        CTFontManagerUnregisterFontsForURL(font.url as CFURL, .process, nil)
        try? FileManager.default.removeItem(at: font.url.deletingLastPathComponent())
        InstalledFontCatalog.setLoaded(fonts.flatMap(\.families), by: folder)
    }
}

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
struct Word: Sendable {
    let text: String
    /// What the comparison counts the word as: its spelling, lowercased, or when matching word forms or
    /// Strong's numbers, its stem or number.
    let key: String
    let range: NSRange
    /// Its spelling, lowercased: what word lists match, whatever the comparison counts.
    let form: String
    init(text: String, key: String, range: NSRange, form: String? = nil) {
        self.text = text
        self.key = key
        self.range = range
        self.form = form ?? key
    }
    /// The same word, counted as `key`.
    func keyed(_ key: String) -> Word { Word(text: text, key: key, range: range, form: form) }
}
struct ComparedVerse: Sendable {
    let verse: Verse
    let words: [Word]
    let prefix: Int
    let suffix: Int
}
/// What the comparison counts: single words, or the longest runs of words each verse shares with the
/// others. Only one applies at a time.
enum ComparisonUnit: Equatable, Hashable, Sendable {
    case words
    /// Shared runs shorter than `minimum` words are ignored.
    case longestPhrases(minimum: Int = 2)

    /// The range of the minimum-length slider.
    static let phraseLengths = 2...32
}

/// For one word in phrase mode: how often the phrase it belongs to occurs in the whole list, and the
/// other verses containing that phrase (in list order). Consecutive words with the same mark read as
/// one shared run.
struct PhraseMark: Equatable, Sendable {
    let count: Int
    let others: [Int]
    static let unshared = PhraseMark(count: 1, others: [])
    /// Only phrases shared two to four times are colored or list their other verses in the marking.
    static let mostListed = 4
    /// Phrase flash cards go up to phrases used eight times, so those keep their other verses too; a more
    /// common phrase keeps its count but not its (possibly thousands-long) list of verses.
    static let mostTracked = 8

    /// The mark for a phrase occurring in `occurrences` (a verse per occurrence), seen from `verse`.
    init(occurrences: [Int], from verse: Int) {
        count = occurrences.count
        others = count <= Self.mostTracked ? Comparison.others(occurrences, excluding: verse) : []
    }
    init(count: Int, others: [Int]) {
        self.count = count
        self.others = others
    }
}

struct Comparison: Sendable {
    /// Tells comparisons apart, so marking saved for one isn't reused for another.
    let id = UUID()
    let verses: [ComparedVerse]
    let counts: [String: Int]
    let references: [String: [Int]]
    /// The verses that go into the output: the first `shown.count`. The rest still count toward word
    /// frequencies and cross-references ("compare the whole list, output only the first N").
    let shown: Range<Int>
    let unit: ComparisonUnit
    /// What counts as the same word.
    let matching: WordMatching
    /// For each word of each verse when comparing phrases, the shared phrases it belongs to, most preferred
    /// first (empty when it shares none); empty when comparing words. Rendering picks the first whose
    /// count color is switched on, so turning one color off doesn't blank words that another phrase colors.
    let phraseCandidates: [[[PhraseMark]]]
    /// For each verse when comparing phrases, its shared phrases whole: every repeated run that is some
    /// word's preferred phrase, with all the words it covers, in reading order. Where phrases overlap,
    /// the marking gives the shared words to the longer one, but a phrase card needs the whole phrase.
    let wholePhrases: [[(words: Range<Int>, mark: PhraseMark)]]
    /// Each word's preferred mark, ignoring which colors are on: its first candidate, or unshared.
    var phraseMarks: [[PhraseMark]] { phraseCandidates.map { $0.map { $0.first ?? .unshared } } }
    private static let wordRegex = try! NSRegularExpression(pattern: #"[\p{L}\p{M}]+(?:[’'][\p{L}\p{M}]+)*|\p{N}+(?:[.,]\p{N}+)?"#)

    /// The comparison keys of the words in `text`, by the same rules used for verses (so a word list's
    /// "God’s" or "LORD," matches the verse's words).
    static func keys(in text: String) -> [String] {
        let ns = text as NSString
        return wordRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range).lowercased().replacingOccurrences(of: "’", with: "'")
        }
    }
    /// Each verse's words, keyed for `matching`.
    static func keyedWords(_ verses: [Verse], matching: WordMatching, strongs: StrongsIndex? = nil) -> [[Word]] {
        switch matching {
        case .exact:
            return verses.map { words(in: $0.text) }
        case .strongs:
            return verses.map { verse in
                let row = words(in: verse.text)
                guard let numbers = strongs?.numbers(for: verse, wordCount: row.count) else { return row }
                return zip(row, numbers).map { word, number in number.map(word.keyed) ?? word }
            }
        case .forms:
            // A verse list repeats its words a lot, so each spelling is stemmed once.
            var stems = [String: String]()
            return verses.map { verse in
                words(in: verse.text).map { word in
                    if let stem = stems[word.form] { return word.keyed(stem) }
                    let stem = WordForms.stem(word.form)
                    stems[word.form] = stem
                    return word.keyed(stem)
                }
            }
        }
    }

    /// The key the comparison counts a clicked word under: the key of that spelling in `verse` when
    /// known (with Strong's numbers the same spelling can stand for different words), else its first use.
    func key(of text: String, inVerse verse: Int? = nil) -> String? {
        guard let form = Comparison.keys(in: text).first else { return nil }
        if let verse, verses.indices.contains(verse), let word = verses[verse].words.first(where: { $0.form == form }) { return word.key }
        for row in verses { if let word = row.words.first(where: { $0.form == form }) { return word.key } }
        return nil
    }

    /// The words of a verse's text, each with its comparison key and where it is in the text.
    static func words(in text: String) -> [Word] {
        let ns = text as NSString
        return wordRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            let value = ns.substring(with: $0.range)
            return Word(text: value, key: value.lowercased().replacingOccurrences(of: "’", with: "'"), range: $0.range)
        }
    }
    /// `strongs` gives the Strong's numbers for `.strongs` matching; without it (or for a verse it doesn't
    /// cover) words are matched by spelling.
    init(_ verses: [Verse], outputLimit: Int? = nil, unit: ComparisonUnit = .words, matching: WordMatching = .exact, strongs: StrongsIndex? = nil) {
        shown = 0..<min(max(outputLimit ?? verses.count, 0), verses.count)
        self.unit = unit
        self.matching = matching
        let words = Comparison.keyedWords(verses, matching: matching, strongs: strongs)
        var counts = [String: Int](), refs = [String: [Int]]()
        for (i, row) in words.enumerated() {
            var uniqueKeys = Set<String>()
            uniqueKeys.reserveCapacity(row.count)
            for word in row {
                counts[word.key, default: 0] += 1
                uniqueKeys.insert(word.key)
            }
            for key in uniqueKeys { refs[key, default: []].append(i) }
        }
        let keys = words.map { $0.map(\.key) }
        /// A trie of word sequences; `count` is how many verses pass through each node.
        final class Node {
            var count = 0
            var children = [String: Node]()
        }
        /// For each verse, how many leading words (trailing, when `reverse`) it takes to tell it apart from
        /// every other verse: the depth at which its path through the trie is used by that verse alone.
        func edges(reverse: Bool) -> [Int] {
            let root = Node()
            // Insert every verse, counting how many verses share each prefix.
            for row in keys {
                var node = root
                if reverse {
                    for key in row.reversed() {
                        let child = node.children[key] ?? Node()
                        node.children[key] = child
                        child.count += 1
                        node = child
                    }
                } else {
                    for key in row {
                        let child = node.children[key] ?? Node()
                        node.children[key] = child
                        child.count += 1
                        node = child
                    }
                }
            }
            // Walk each verse until its prefix is unique; a verse that never becomes unique needs all its words.
            return keys.map { row in
                var node = root
                if reverse {
                    for (i, key) in row.reversed().enumerated() {
                        guard let child = node.children[key] else { break }
                        if child.count == 1 { return i + 1 }
                        node = child
                    }
                } else {
                    for (i, key) in row.enumerated() {
                        guard let child = node.children[key] else { break }
                        if child.count == 1 { return i + 1 }
                        node = child
                    }
                }
                return row.count
            }
        }
        let prefixes = edges(reverse: false), suffixes = edges(reverse: true)
        self.verses = verses.indices.map { ComparedVerse(verse: verses[$0], words: words[$0], prefix: prefixes[$0], suffix: suffixes[$0]) }
        self.counts = counts; self.references = refs
        switch unit {
        case .words:
            phraseCandidates = []
            wholePhrases = []
        case .longestPhrases(let minimum):
            (phraseCandidates, wholePhrases) = Self.longestPhrases(keys, minimum: Self.clampedLength(minimum))
        }
    }

    /// The shared phrases of a verse in phrase mode, as displayed: runs of consecutive words with the same
    /// preferred mark, each with the range of word positions it covers. Empty when comparing words.
    func sharedRuns(in verse: Int) -> [(words: Range<Int>, mark: PhraseMark)] {
        guard !phraseCandidates.isEmpty else { return [] }
        let marks = phraseCandidates[verse].map { $0.first ?? .unshared }
        var result = [(words: Range<Int>, mark: PhraseMark)]()
        var start = 0
        for i in marks.indices where i + 1 == marks.count || marks[i + 1] != marks[i] {
            if marks[i].count > 1 { result.append((start..<i + 1, marks[i])) }
            start = i + 1
        }
        return result
    }

    /// A phrase length within `ComparisonUnit.phraseLengths`.
    static func clampedLength(_ length: Int) -> Int {
        min(max(length, ComparisonUnit.phraseLengths.lowerBound), ComparisonUnit.phraseLengths.upperBound)
    }

    /// The other verses in `occurrences` (verse indices, one per occurrence), each once, in list order.
    static func others(_ occurrences: [Int], excluding verse: Int) -> [Int] {
        var seen = Set<Int>()
        return occurrences.filter { $0 != verse && seen.insert($0).inserted }
    }

    /// The shared phrases a word could be marked with, most preferred first, without repeats.
    private static func ranked(_ marks: [PhraseMark]) -> [PhraseMark] {
        var result = [PhraseMark]()
        for mark in marks where !result.contains(mark) { result.append(mark) }
        return result
    }

    /// Runs of two or more words that occur more than once in the list. A word's candidates are the
    /// repeated runs covering it, longest first; each run's mark counts every occurrence of that exact run.
    /// Positions of every pair of adjacent words, by "first second" key. Every repeated run of 2+ words
    /// begins with a repeated pair, so pairs seed the search for runs.
    struct PairKey: Hashable { let first: String, second: String }
    struct PairPosition: Equatable { let verse: Int, start: Int }
    static func pairPositions(_ keys: [[String]]) -> [PairKey: [PairPosition]] {
        var pairs = [PairKey: [PairPosition]]()
        for (verse, row) in keys.enumerated() where row.count >= 2 {
            for start in 0..<(row.count - 1) {
                pairs[PairKey(first: row[start], second: row[start + 1]), default: []]
                    .append(PairPosition(verse: verse, start: start))
            }
        }
        return pairs
    }

    /// A run of 2+ words that also occurs elsewhere: where it starts in its verse, how long it is, and
    /// the verse of every occurrence (in list order, a verse repeated per occurrence).
    struct RepeatedRun { let start: Int, length: Int, verses: [Int] }

    /// For each verse, the runs of 2+ words that also occur elsewhere in `keys`: one per length at each
    /// start, since a run can match one verse for longer than another.
    static func repeatedRuns(_ keys: [[String]], pairs: [PairKey: [PairPosition]]) -> [[RepeatedRun]] {
        // Words are numbered once, so following a match compares integers rather than strings.
        var ids = [String: Int]()
        let numbered = keys.map { row in row.map { key in
            if let id = ids[key] { return id }
            ids[key] = ids.count
            return ids.count - 1
        } }
        // Keyed by start * 4096 + length (verses are far shorter than 4096 words).
        var runs = keys.map { _ in [Int: [Int]]() }
        for seeds in pairs.values where seeds.count > 1 {
            // A tree of what follows each occurrence of the pair, counting how many occurrences pass
            // through each point. Comparing two occurrences word by word gives a match length where
            // their paths part (or one ends); walking one occurrence's path finds every such point at
            // once, so a common pair ("of the", thousands of times) costs linear rather than quadratic
            // time, with exactly the same lengths.
            // Each point also lists the verses of the occurrences through it: exactly the occurrences of
            // the phrase that point stands for, so counts and cross-references need no further search.
            var verses = [seeds.map(\.verse)], children = [[Int: Int]()]
            for seed in seeds {
                let row = numbered[seed.verse]
                var node = 0
                for position in (seed.start + 2)..<max(seed.start + 2, row.count) {
                    if let next = children[node][row[position]] {
                        node = next
                    } else {
                        children[node][row[position]] = verses.count
                        node = verses.count
                        verses.append([])
                        children.append([:])
                    }
                    verses[node].append(seed.verse)
                }
            }
            for seed in seeds {
                let row = numbered[seed.verse]
                var node = 0, depth = 0
                while true {
                    let position = seed.start + 2 + depth
                    guard position < row.count, let next = children[node][row[position]] else {
                        // This occurrence ends here; any other that got this far matches it this long.
                        if verses[node].count > 1 { runs[seed.verse][seed.start * 4096 + depth + 2] = verses[node] }
                        break
                    }
                    // Some other occurrence stops matching here: a match of this length.
                    if verses[node].count > verses[next].count { runs[seed.verse][seed.start * 4096 + depth + 2] = verses[node] }
                    // Past this point no other occurrence follows, so there are no longer matches.
                    if verses[next].count == 1 { break }
                    node = next
                    depth += 1
                }
            }
        }
        return runs.map { $0.map { RepeatedRun(start: $0.key / 4096, length: $0.key % 4096, verses: $0.value) } }
    }

    static func longestPhraseCandidates(_ keys: [[String]], minimum: Int = 2) -> [[[PhraseMark]]] {
        longestPhrases(keys, minimum: minimum).candidates
    }

    /// Each word's phrase candidates (see `phraseCandidates`), and each verse's whole phrases (see `wholePhrases`).
    /// The repeated runs of the last list compared, kept because finding them is most of a phrase
    /// comparison's time and doesn't depend on the shortest-phrase length: moving that slider only filters them.
    private static let lastRuns = Locked<(keys: [[String]], runs: [[RepeatedRun]])?>(nil)

    /// Lets go of the last list's repeated runs (when memory is short); the next comparison finds them again.
    static func forgetSavedRuns() { lastRuns.withLock { $0 = nil } }

    /// The repeated runs of `keys`, reusing the last list's when it's the same. With `remember` false
    /// (a part of a list), the last list's are kept rather than replaced.
    static func repeatedRuns(_ keys: [[String]], remember: Bool = true) -> [[RepeatedRun]] {
        if let saved = lastRuns.withLock({ $0?.keys == keys ? $0?.runs : nil }) { return saved }
        let runs = repeatedRuns(keys, pairs: pairPositions(keys))
        if remember { lastRuns.withLock { $0 = (keys, runs) } }
        return runs
    }

    static func longestPhrases(_ keys: [[String]], minimum: Int = 2) -> (candidates: [[[PhraseMark]]], whole: [[(words: Range<Int>, mark: PhraseMark)]]) {
        let all = repeatedRuns(keys)
        let runs = minimum <= 2 ? all : all.map { $0.filter { $0.length >= minimum } }
        var allCandidates = [[[PhraseMark]]](), allWhole = [[(words: Range<Int>, mark: PhraseMark)]]()
        for (verse, row) in keys.enumerated() {
            // Each run's mark is worked out once, then handed to every word it covers, longest runs first.
            var candidates = [[PhraseMark]](repeating: [], count: row.count)
            // The run each word got first (its preferred phrase), so those runs can be listed whole.
            var preferred = [Int?](repeating: nil, count: row.count)
            let sorted = runs[verse].sorted(by: { $0.length != $1.length ? $0.length > $1.length : $0.start < $1.start })
            for (number, run) in sorted.enumerated() {
                let mark = PhraseMark(occurrences: run.verses, from: verse)
                for position in run.start..<run.start + run.length where !candidates[position].contains(mark) {
                    if candidates[position].isEmpty { preferred[position] = number }
                    candidates[position].append(mark)
                }
            }
            let numbers: Set<Int> = Set(preferred.compactMap { $0 })
            var used: [RepeatedRun] = numbers.map { sorted[$0] }
            used.sort { $0.start != $1.start ? $0.start < $1.start : $0.length > $1.length }
            let whole: [(words: Range<Int>, mark: PhraseMark)] = used.map { run in
                (words: run.start..<run.start + run.length, mark: PhraseMark(occurrences: run.verses, from: verse))
            }
            allCandidates.append(candidates)
            allWhole.append(whole)
        }
        return (allCandidates, allWhole)
    }
}
enum FlashcardScaling: String, CaseIterable, Codable, Identifiable {
    case off = "Off"
    case front = "Front only"
    case back = "Back only"
    case both = "Front and back"

    var id: String { rawValue }
    var scalesFront: Bool { self == .front || self == .both }
    var scalesBack: Bool { self == .back || self == .both }
}

/// A named list of words and phrases (one per entry) highlighted in one color wherever they occur.
struct WordList: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var entries: [String]
    @SRGBColor var color: NSColor
    var opacity = 1.0
    var enabled = true
    /// Another list whose color (and opacity) this one shares, so several lists highlight in one color.
    var sharesColorWith: UUID? = nil
    /// The built-in list this came from, if any (its resource name).
    var builtIn: String? = nil
    /// Whether the list colors its words (`.text`) or highlights them (`.highlight`, also nil: lists saved
    /// before the choice existed). Optional so those lists still load. Lists sharing a color share this too.
    var colorStyle: ColorStyle? = nil

    /// Shown with the built-in lists, which were sorted by software and so aren't authoritative.
    static let builtInNote = "The built-in lists were sorted automatically from the KJV, so some words may be missing or in the wrong list (about 580 rare names are only in Proper Nouns). Edit them freely."

    /// The lists that ship with the app, generated from the KJV (see Tools/make-word-lists.swift).
    static let builtInNames = ["Place Names", "Nouns", "Proper Nouns", "Verbs", "Names of People", "Names of Things", "Body Parts", "Animals"]
    /// The lists version 1.0 came with: every later one is new to someone who started with 1.0.
    static let firstBuiltInNames = ["Place Names", "Nouns", "Proper Nouns", "Verbs", "Names of People", "Names of Things"]

    /// A built-in list from the app's resources, switched off until chosen.
    static func builtInList(_ name: String, color: NSColor, bundle: Bundle = .main) -> WordList? {
        guard let url = bundle.url(forResource: name, withExtension: "txt", subdirectory: "Word Lists"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var list = WordList(name: name, entries: entries(from: text), color: color)
        list.enabled = false
        list.builtIn = name
        return list
    }

    /// Standard highlighter colors for new lists, in turn: yellow, orange, aqua, rose, mint, sand.
    static let defaultColors: [NSColor] = [
        NSColor(srgbRed: 255/255, green: 236/255, blue: 105/255, alpha: 1),
        NSColor(srgbRed: 255/255, green: 196/255, blue: 120/255, alpha: 1),
        NSColor(srgbRed: 140/255, green: 226/255, blue: 222/255, alpha: 1),
        NSColor(srgbRed: 255/255, green: 168/255, blue: 168/255, alpha: 1),
        NSColor(srgbRed: 174/255, green: 240/255, blue: 202/255, alpha: 1),
        NSColor(srgbRed: 236/255, green: 214/255, blue: 170/255, alpha: 1),
    ]
    static let maximumFileSize = 5_000_000

    init(name: String, entries: [String], color: NSColor) {
        self.name = name
        self.entries = entries
        _color = SRGBColor(wrappedValue: color)
    }

    /// Entries from a text file or typed text: one per line, or separated by commas, semicolons or tabs.
    /// Blank and duplicate entries are dropped; the original spelling is kept for display.
    static func entries(from text: String) -> [String] {
        var seen = Set<String>()
        return text.components(separatedBy: CharacterSet(charactersIn: "\n\r,;\t"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !Comparison.keys(in: $0).isEmpty && seen.insert(Comparison.keys(in: $0).joined(separator: " ")).inserted }
    }

    /// The list's entries as comparison keys: single words, and phrases of two or more words. Cached by
    /// entries, since previews rebuild documents often and the built-in lists have thousands of entries.
    var keys: (words: Set<String>, phrases: [[String]]) {
        if let cached = Self.keyCache.withLock({ $0[entries] }) { return cached }
        var words = Set<String>(), phrases = [[String]]()
        for entry in entries {
            let keys = Comparison.keys(in: entry)
            if keys.count == 1 { words.insert(keys[0]) } else if keys.count > 1 { phrases.append(keys) }
        }
        Self.keyCache.withLock { cache in
            if cache.count > 64 { cache.removeAll() }
            cache[entries] = (words, phrases)
        }
        return (words, phrases)
    }
    private static let keyCache = Locked([[String]: (words: Set<String>, phrases: [[String]])]())
}

/// A value guarded by a lock, for caches read from background rendering.
final class Locked<Value>: @unchecked Sendable {
    private var value: Value
    private let lock = NSLock()
    init(_ value: Value) { self.value = value }
    func withLock<Result>(_ body: (inout Value) -> Result) -> Result {
        lock.lock(); defer { lock.unlock() }
        return body(&value)
    }
}

/// The marked verses of the last render, reused by the next one when only output settings changed
/// (format, sizes, font, page, background, links…): marking is about half the time of a render.
final class MarkingCache: @unchecked Sendable {
    private struct State {
        var comparison: UUID?
        var key: Options?
        var generation = 0
        var verses = [Int: [Run]]()
    }
    private let state = Locked(State())

    /// The generation to use for `comparison` marked with `options`: the current one if they're what
    /// it holds, else a new, empty one.
    func generation(for comparison: UUID, options: Options) -> Int {
        let key = options.markingKey
        return state.withLock { state in
            if state.comparison != comparison || state.key != key {
                state = State(comparison: comparison, key: key, generation: state.generation + 1)
            }
            return state.generation
        }
    }

    /// Verse `index`'s marked runs: saved ones if `generation` is still current, else made (and saved).
    func runs(_ index: Int, generation: Int, make: () -> [Run]) -> [Run] {
        if let saved = state.withLock({ $0.generation == generation ? $0.verses[index] : nil }) { return saved }
        let made = make()
        state.withLock { if $0.generation == generation { $0.verses[index] = made } }
        return made
    }
}

extension Options {
    /// These options with every output-only setting (sizes, font, page, links, background, outline, card
    /// layout and sides) at its default: two options with the same key mark the verses identically.
    var markingKey: Options {
        var key = self
        let plain = Options()
        key.htmlSize = plain.htmlSize; key.pdfSize = plain.pdfSize; key.rtfSize = plain.rtfSize
        key.pdfFrontSize = plain.pdfFrontSize; key.pdfBackSize = plain.pdfBackSize
        key.ankiFrontSize = plain.ankiFrontSize; key.ankiBackSize = plain.ankiBackSize
        key.pdfFont = plain.pdfFont
        key.htmlLinks = plain.htmlLinks; key.pdfLinks = plain.pdfLinks; key.rtfLinks = plain.rtfLinks
        key.customPage = plain.customPage; key.flashcardCustomPage = plain.flashcardCustomPage
        key.width = plain.width; key.height = plain.height
        key.flashcards = plain.flashcards; key.centerFlashcards = plain.centerFlashcards
        key.flashcardScaling = plain.flashcardScaling; key.ignoreSizesWhenScaling = plain.ignoreSizesWhenScaling
        key.allowBreaks = plain.allowBreaks
        key.backgroundImage = plain.backgroundImage; key.backBackgroundImage = plain.backBackgroundImage
        key.sameBackgroundBothSides = plain.sameBackgroundBothSides; key.backgroundFit = plain.backgroundFit
        key.textOutline = plain.textOutline; key.outlineTransparency = plain.outlineTransparency
        key.outlineThickness = plain.outlineThickness; key.outlineSoftness = plain.outlineSoftness
        key.outlineSoftnessResolution = plain.outlineSoftnessResolution; key.backOutlineSoftnessResolution = plain.backOutlineSoftnessResolution
        key.outlineColorMode = plain.outlineColorMode; key.outlineColor = plain.outlineColor
        key.sameOutlineBothSides = plain.sameOutlineBothSides; key.backTextOutline = plain.backTextOutline
        key.backOutlineTransparency = plain.backOutlineTransparency; key.backOutlineThickness = plain.backOutlineThickness
        key.backOutlineSoftness = plain.backOutlineSoftness; key.backOutlineColorMode = plain.backOutlineColorMode
        key.backOutlineColor = plain.backOutlineColor
        key.cardFrontContent = plain.cardFrontContent; key.cardBackContent = plain.cardBackContent
        key.cardPhraseCounts = plain.cardPhraseCounts; key.cardWordCounts = plain.cardWordCounts
        key.flashcardVerseColoring = plain.flashcardVerseColoring; key.concordanceOfPhrases = plain.concordanceOfPhrases
        return key
    }

    /// The color and opacity list `index` highlights in: its own, or the list it shares a color with.
    func highlightColor(ofList index: Int) -> (color: NSColor, opacity: Double) {
        let list = colorLeader(ofList: index)
        return (list.color, list.opacity)
    }

    /// Whether list `index` colors its words' text rather than highlighting them (a list sharing another's
    /// color follows that list).
    func colorsText(ofList index: Int) -> Bool { colorLeader(ofList: index).colorStyle == .text }

    /// The list whose color list `index` uses: the one it shares with, else itself.
    private func colorLeader(ofList index: Int) -> WordList {
        let list = wordLists[index]
        if let leader = list.sharesColorWith, let shared = wordLists.first(where: { $0.id == leader }) { return shared }
        return list
    }

    /// The color list `index` colors its words in when it colors text: its color, solid, darkened just enough
    /// to read on white when it's a pale highlighter color (yellow and sand would hardly show as text).
    func textColor(ofList index: Int) -> NSColor {
        Self.readableOnWhite(highlightColor(ofList: index).color)
    }

    /// `color`, solid, darkened toward black until its luminance is low enough to read as text on white;
    /// a color already dark enough is unchanged.
    static func readableOnWhite(_ color: NSColor) -> NSColor {
        var c = (color.usingColorSpace(.sRGB) ?? .black).withAlphaComponent(1)
        func luminance(_ c: NSColor) -> Double {
            func linear(_ v: CGFloat) -> Double { let v = Double(v); return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
        }
        // A luminance of 0.18 or less is at least 4.5:1 against white, the contrast body text needs.
        var steps = 0
        while luminance(c) > 0.18, steps < 30, let darker = c.blended(withFraction: 0.08, of: .black)?.usingColorSpace(.sRGB) {
            c = darker
            steps += 1
        }
        return c
    }
}

enum ColorStyle: String, CaseIterable, Codable, Identifiable {
    /// Offered after "Color": the text itself, or the background behind it.
    case text = "Text"
    case highlight = "Background"
    var id: Self { self }
}

/// Where the other verses sharing a word or phrase are listed: right after it, or gathered at the end of
/// its verse (labeled with the word or phrase), which keeps the verse itself easier to read.
enum ReferencePlacement: String, CaseIterable, Codable, Identifiable {
    case afterWord = "After each word"
    case endOfVerse = "At the end of the verse"
    var id: Self { self }
}

enum OutlineColorMode: String, CaseIterable, Codable, Identifiable {
    case custom = "Custom color"
    /// Black or white, whichever contrasts more with each piece of text (so dark text gets a light outline).
    case contrasting = "Contrast with text"
    var id: Self { self }

    /// Black or white, whichever has the higher WCAG contrast ratio against `text`.
    static func contrasting(with text: NSColor) -> NSColor {
        let rgb = text.usingColorSpace(.sRGB) ?? .black
        func linear(_ c: CGFloat) -> CGFloat { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let luminance = 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent) + 0.0722 * linear(rgb.blueComponent)
        // Contrast against black is (L + 0.05) / 0.05, against white 1.05 / (L + 0.05).
        return (luminance + 0.05) / 0.05 >= 1.05 / (luminance + 0.05) ? .black : .white
    }
}

/// The kinds of marking a word can have. `Options.priorityOrder` ranks them: when two want the same text
/// color, underline, or count number and other verses, the higher one's shows; overlapping backgrounds
/// blend with the higher one on top. Bold and italics always combine.
enum MarkingSource: String, CaseIterable, Codable, Identifiable {
    case lists = "Word lists", opening = "Opening words", closing = "Closing words", phrases = "Shared phrases", words = "Word frequency"
    var id: Self { self }
    var title: String { rawValue }
    static let defaultOrder: [MarkingSource] = [.lists, .opening, .closing, .phrases, .words]
    /// This kind split by count (with "Rank each count separately"): words once, twice and three times;
    /// phrases twice, three and four times. Lists and opening/closing words stay whole.
    var items: [PriorityItem] {
        switch self {
        case .lists: [.lists]
        case .opening: [.opening]
        case .closing: [.closing]
        case .words: [.wordsOnce, .wordsTwice, .wordsThreeTimes]
        case .phrases: [.phrasesTwice, .phrasesThreeTimes, .phrasesFourTimes]
        }
    }
}

/// One row of the priority ranking when counts are ranked separately: a kind of marking, with repeated
/// words and shared phrases split by how many times they're used.
enum PriorityItem: String, CaseIterable, Codable, Identifiable {
    case lists, opening, closing
    case wordsOnce, wordsTwice, wordsThreeTimes
    case phrasesTwice, phrasesThreeTimes, phrasesFourTimes
    var id: Self { self }

    var kind: MarkingSource {
        switch self {
        case .lists: .lists
        case .opening: .opening
        case .closing: .closing
        case .wordsOnce, .wordsTwice, .wordsThreeTimes: .words
        case .phrasesTwice, .phrasesThreeTimes, .phrasesFourTimes: .phrases
        }
    }
    var title: String {
        switch self {
        case .lists, .opening, .closing: kind.title
        case .wordsOnce: "Word frequency · once"
        case .wordsTwice: "Word frequency · twice"
        case .wordsThreeTimes: "Word frequency · 3 times"
        case .phrasesTwice: "Shared phrases · twice"
        case .phrasesThreeTimes: "Shared phrases · 3 times"
        case .phrasesFourTimes: "Shared phrases · 4 times"
        }
    }
    /// The row for a word used `count` times (once to three times), or a phrase shared `count` times (two to four).
    static func word(_ count: Int) -> PriorityItem? { [1: .wordsOnce, 2: .wordsTwice, 3: .wordsThreeTimes][count] }
    static func phrase(_ count: Int) -> PriorityItem? { [2: .phrasesTwice, 3: .phrasesThreeTimes, 4: .phrasesFourTimes][count] }
}

/// How a verse's unique beginning (or ending) is marked: the words that set it apart from the others.
struct UniqueMarking: Equatable, Codable {
    var enabled = true
    var underline = true, bold = false, italic = false, colored = false
    @SRGBColor var color = NSColor(srgbRed: 255/255, green: 214/255, blue: 102/255, alpha: 1)
    /// Whether `color` colors the words themselves or goes behind them.
    var colorStyle = ColorStyle.highlight
    /// The mark after a unique beginning (before a unique ending), such as "/".
    var showMarker = true
    var marker = "/"

    static let maximumMarkerLength = 8
    /// The marker to show, or nil when it's off or blank. Long markers are cut to `maximumMarkerLength`.
    var shownMarker: String? {
        let trimmed = marker.trimmingCharacters(in: .whitespacesAndNewlines)
        return enabled && showMarker && !trimmed.isEmpty ? String(trimmed.prefix(Self.maximumMarkerLength)) : nil
    }
}

/// How the words of one count are styled, on top of (or instead of) their color.
struct CountStyle: Equatable, Codable, Sendable {
    var bold = false, italic = false, underline = false
    static let plain = CountStyle()
}


/// How shared phrases are marked: like word counts, with their own colors (text or highlight), styles,
/// count markers and cross-references, so words and phrases can be marked at the same time.
struct PhraseMarking: Equatable, Codable {
    /// Highlights by default, so phrases show behind word colors when both are marked.
    var colorStyle = ColorStyle.highlight
    @SRGBColor var twice = NSColor(srgbRed: 24/255, green: 129/255, blue: 74/255, alpha: 1)
    @SRGBColor var threeTimes = NSColor(srgbRed: 197/255, green: 42/255, blue: 49/255, alpha: 1)
    @SRGBColor var fourTimes = NSColor(srgbRed: 124/255, green: 58/255, blue: 160/255, alpha: 1)
    @SRGBColor var highlightTwice = NSColor(srgbRed: 182/255, green: 235/255, blue: 165/255, alpha: 1)
    @SRGBColor var highlightThreeTimes = NSColor(srgbRed: 255/255, green: 179/255, blue: 203/255, alpha: 1)
    @SRGBColor var highlightFourTimes = NSColor(srgbRed: 215/255, green: 187/255, blue: 255/255, alpha: 1)
    var opacity = 1.0, separateOpacities = false
    var twiceOpacity = 1.0, threeTimesOpacity = 1.0, fourTimesOpacity = 1.0
    var colorTwice = true, colorThreeTimes = true, colorFourTimes = true
    /// Bold, italics and a thick underline per count. (Word counts underline double, unique parts single.)
    var styleTwice = CountStyle(), styleThreeTimes = CountStyle(), styleFourTimes = CountStyle()
    var countMarkers = false
    var showReferences = true, referencesOnlyForColored = true

    func opacity(separate: Double) -> Double { separateOpacities ? separate : opacity }
}

/// How verses on flash cards are marked when phrases are compared: like the verses, or without the
/// phrase marking (words only).
enum FlashcardVerseColoring: String, CaseIterable, Codable, Identifiable {
    /// Whether a card's verse shows the shared-phrase marking.
    case phrases = "Show", words = "Hide"
    var id: String { rawValue }
}

enum CardContent: String, CaseIterable, Codable, Identifiable {
    /// Rare words: one card per word used a chosen number of times (`Options.cardWordCounts`, once to
    /// three times), listing every verse it occurs in.
    case words = "Rare words"
    case verseText = "Verse text"
    /// The verse text after its reference.
    case wholeVerse = "Verse with reference"
    /// The words that set the verse apart at its start (end).
    case uniqueBeginning = "Opening words"
    case verseReference = "Verse reference"
    case uniqueEnding = "Closing words"
    /// Shared phrases, from a phrase comparison: one card per phrase, listing every verse it occurs in.
    /// Which ones (used twice up to eight times) is `Options.cardPhraseCounts`.
    case sharedPhrases = "Shared phrases"

    var id: String { rawValue }
    /// The sides that show a whole verse.
    var showsVerse: Bool { self == .verseText || self == .wholeVerse }
    var showsWords: Bool { self == .words }
    var showsPhrases: Bool { self == .sharedPhrases }
    /// Whether this side makes one card per word or phrase rather than one per verse.
    var isFocused: Bool { showsWords || showsPhrases }
}

/// How Bible book names are written in exported references.
enum BookNameDisplay: String, CaseIterable, Codable, Identifiable {
    case full = "Full names"
    case shortest = "Standard Abbreviations"
    case maximum = "Limit by Letter Count"

    var id: Self { self }

    var displayName: LocalizedStringResource {
        switch self {
        case .full: "Full Names"
        case .shortest: "Standard Abbreviations"
        case .maximum: "Limit by Letter Count"
        }
    }
}

/// Which words a Words card side uses, by how many times they occur in the list (once to three times); any mix.
struct CardWordCounts: Equatable, Codable {
    var once = true, twice = true, threeTimes = true

    /// Each count with its setting and its label, for the checkboxes.
    static let choices: [(count: Int, path: WritableKeyPath<CardWordCounts, Bool> & Sendable, label: String)] = [
        (1, \.once, "once"), (2, \.twice, "twice"), (3, \.threeTimes, "3 times"),
    ]
    /// Only these counts (others off), or every count when given none.
    init(_ counts: Int...) {
        for choice in Self.choices { self[keyPath: choice.path] = counts.isEmpty || counts.contains(choice.count) }
    }
    init() {}

    func contains(_ count: Int) -> Bool { Self.choices.first { $0.count == count }.map { self[keyPath: $0.path] } ?? false }
    var isEmpty: Bool { !Self.choices.contains { self[keyPath: $0.path] } }
}

/// Which shared phrases a Shared phrases card side uses, by how many times they occur (two to eight); any mix.
struct CardPhraseCounts: Equatable, Codable {
    var twice = true, threeTimes = true, fourTimes = true
    /// Phrases used five to eight times aren't colored in the verses; off unless chosen.
    var fiveTimes = false, sixTimes = false, sevenTimes = false, eightTimes = false

    /// Each count with its setting and its label, for the checkboxes.
    static let choices: [(count: Int, path: WritableKeyPath<CardPhraseCounts, Bool> & Sendable, label: String)] = [
        (2, \.twice, "twice"), (3, \.threeTimes, "3 times"), (4, \.fourTimes, "4 times"), (5, \.fiveTimes, "5 times"),
        (6, \.sixTimes, "6 times"), (7, \.sevenTimes, "7 times"), (8, \.eightTimes, "8 times"),
    ]
    /// Only these counts (others off), or every count when given none.
    init(_ counts: Int...) {
        for choice in Self.choices { self[keyPath: choice.path] = counts.isEmpty || counts.contains(choice.count) }
    }
    init() {}

    func contains(_ count: Int) -> Bool { Self.choices.first { $0.count == count }.map { self[keyPath: $0.path] } ?? false }
    var isEmpty: Bool { !Self.choices.contains { self[keyPath: $0.path] } }
}

/// Settings. Swift synthesizes Codable, so a new setting needs no saving code; load saved settings with
/// `Options.decodingWithDefaults(from:)`, which tolerates missing, unknown and damaged entries.
struct Options: Equatable, Codable {
    var numberVerses = false
    var boldNumbers = false
    var singularPsalm = true
    var bookNameDisplay = BookNameDisplay.full
    /// Maximum letters after a numeric prefix when book names are limited.
    var bookNameMaxLetters = 4
    var directions = false
    /// Where the other verses sharing a word or phrase are listed.
    var referencePlacement = ReferencePlacement.afterWord
    /// Start exports with a title page (for flash cards, a title card) that has a key to the marking.
    var titlePage = false
    /// The title page's title; blank uses `defaultTitle`.
    var title = ""
    static let defaultTitle = "Compared KJV Verses"
    /// Mark words by how often they occur (colors, styles, markers, references). Shared phrases are marked
    /// when the comparison has them (see `phraseMarking`); both can be on at once.
    var markWords = true
    /// Mark shared phrases, when the comparison has found them. The comparison also finds them for phrase
    /// flash-card sides; these then work with the marking off. (Set from AppModel's `markPhrases`.)
    var markPhrases = true
    /// What counts as the same word when counting (exact spelling, word forms, or Strong's numbers).
    var wordMatching = WordMatching.exact
    var showWordReferences = true
    /// Adds ¹ ² ³ after colored words (and a key) so counts are readable without color.
    var countMarkers = false
    /// The master switch for every color (word and phrase counts, opening and closing words, word lists),
    /// for black-and-white output; off, bold, italics and underlines stay, and each group's own color
    /// settings are kept for when it's switched back on.
    var useColors = true
    var phraseMarking = PhraseMarking()
    /// Which marking wins where two clash, highest first (see MarkingSource). Use `priority`, which
    /// always holds every kind once, whatever was saved.
    var priorityOrder = MarkingSource.defaultOrder
    var priority: [MarkingSource] { Self.normalized(priorityOrder) }
    /// `order` with each kind once, any missing ones added in their default places at the end.
    static func normalized(_ order: [MarkingSource]) -> [MarkingSource] {
        var seen = Set<MarkingSource>()
        let saved = order.filter { seen.insert($0).inserted }
        return saved + MarkingSource.defaultOrder.filter { !seen.contains($0) }
    }
    /// A marking's place in `priority`: lower is higher priority.
    func rank(_ source: MarkingSource) -> Int { priority.firstIndex(of: source) ?? MarkingSource.allCases.count }
    /// Whether `source` wins over `other` where they clash.
    func ranks(_ source: MarkingSource, above other: MarkingSource) -> Bool { rank(source) < rank(other) }

    /// Rank repeated words and shared phrases by each count (once, twice…) rather than as a whole, using
    /// `detailedPriority`. Off, every count of a kind shares the kind's place in `priority`.
    var splitCountPriorities = false
    /// The ranking with counts split, highest first; empty until first changed. Use `detailedPriority`.
    var detailedPriorityOrder = [PriorityItem]()
    /// The split ranking: as saved, else `priority` with each kind split in place; always every row once.
    var detailedPriority: [PriorityItem] {
        let base = detailedPriorityOrder.isEmpty ? priority.flatMap(\.items) : detailedPriorityOrder
        var seen = Set<PriorityItem>()
        let saved = base.filter { seen.insert($0).inserted }
        return saved + priority.flatMap(\.items).filter { !seen.contains($0) }
    }
    /// A row's place in the ranking in use: lower is higher priority.
    func rank(_ item: PriorityItem) -> Int {
        splitCountPriorities ? detailedPriority.firstIndex(of: item) ?? PriorityItem.allCases.count : rank(item.kind)
    }
    /// Whether `item` wins over `other` where they clash.
    func ranks(_ item: PriorityItem, above other: PriorityItem) -> Bool { rank(item) < rank(other) }
    /// Whether the word index lists shared phrases (found for it, marked or not) or words; words by default.
    var concordanceOfPhrases = false
    /// Only the word index entries containing this (ignoring case and accents); blank lists them all.
    var concordanceFilter = ""
    /// How the words that set each verse apart at its start and at its end are marked.
    var uniqueBeginning = UniqueMarking()
    var uniqueEnding = UniqueMarking(color: NSColor(srgbRed: 150/255, green: 220/255, blue: 235/255, alpha: 1))
    /// Unique endings take the beginnings' styles, color, marker and priorities (keeping their own on/off
    /// switch), so one set of settings styles both.
    var uniqueEndingMatchesBeginning = true
    /// The ending marking actually used: the beginnings' when matching them.
    var effectiveUniqueEnding: UniqueMarking {
        guard uniqueEndingMatchesBeginning else { return uniqueEnding }
        var matched = uniqueBeginning
        matched.enabled = uniqueEnding.enabled
        return matched
    }
    @SRGBColor var blue = NSColor(srgbRed: 21/255, green: 89/255, blue: 179/255, alpha: 1)
    @SRGBColor var green = NSColor(srgbRed: 24/255, green: 129/255, blue: 74/255, alpha: 1)
    @SRGBColor var red = NSColor(srgbRed: 197/255, green: 42/255, blue: 49/255, alpha: 1)
    /// Each count's color can be switched off on its own; those words then stay black.
    var colorOnce = true, colorTwice = true, colorThreeTimes = true
    /// Bold, italics and a double underline for each count, whether or not colors are on. (The single
    /// underline is the unique beginnings and endings.)
    var styleOnce = CountStyle(), styleTwice = CountStyle(), styleThreeTimes = CountStyle()
    /// Whether counts are shown by coloring the text or by highlighting it (black text on a color).
    var colorStyle = ColorStyle.text
    /// Highlight colors, in the same families as the text colors: the standard highlighter blue, green
    /// and pink.
    @SRGBColor var highlightOnce = NSColor(srgbRed: 166/255, green: 211/255, blue: 255/255, alpha: 1)
    @SRGBColor var highlightTwice = NSColor(srgbRed: 182/255, green: 235/255, blue: 165/255, alpha: 1)
    @SRGBColor var highlightThreeTimes = NSColor(srgbRed: 255/255, green: 179/255, blue: 203/255, alpha: 1)
    /// How opaque the highlights are, from `highlightOpacityRange`; 1 is solid. One value covers every
    /// highlight unless `separateHighlightOpacities` is on, when each count uses its own.
    var highlightOpacity = 1.0, separateHighlightOpacities = false
    var highlightOnceOpacity = 1.0, highlightTwiceOpacity = 1.0, highlightThreeTimesOpacity = 1.0
    static let highlightOpacityRange = 0.1...1.0

    /// The opacity a count's highlight actually uses (unclamped).
    func opacity(separate: Double) -> Double { separateHighlightOpacities ? separate : highlightOpacity }
    /// Words and phrases to highlight, each list in its own color. The first list containing a word wins.
    var wordLists = [WordList]()
    /// The user's notes, by verse reference ("John 3:16"), so a note follows its verse into any list and
    /// translation. Shown under the verse in exports and on the backs of its flash cards. Like word lists,
    /// they're the user's content and survive Reset All Settings.
    var verseNotes = [String: String]()
    /// Whether exports show the verse notes.
    var includeNotes = true
    /// Leave out the cross-references of words whose count color is switched off (one color, or all).
    var referencesOnlyForColoredWords = true
    var htmlSize = 12.0, pdfSize = 12.0, rtfSize = 12.0
    var pdfFrontSize = 12.0, pdfBackSize = 12.0
    /// The font family of PDF exports (verses, flash cards and word indexes); bold and italic come from the
    /// same family. A family that isn't installed falls back to Times New Roman.
    var pdfFont = Options.defaultPDFFont
    static let defaultPDFFont = "Times New Roman"
    /// Fonts offered first in the font menu: book faces that print well, where installed.
    static let suggestedPDFFonts = ["Times New Roman", "Georgia", "Palatino", "Baskerville", "Hoefler Text",
                                    "Charter", "Iowan Old Style", "Helvetica Neue", "Avenir Next", "Optima", "Gill Sans"]
    var ankiFrontSize = 22.0, ankiBackSize = 22.0
    /// With a phrase comparison, how verses on flash cards (Verse text, Verse with reference) are colored: by
    /// their shared phrases, like the verse exports, or by how often each word occurs.
    var flashcardVerseColoring = FlashcardVerseColoring.phrases
    var cardFrontContent = CardContent.verseReference
    var cardBackContent = CardContent.verseText
    var cardPhraseCounts = CardPhraseCounts()
    var cardWordCounts = CardWordCounts()
    /// The side that decides what each card is about: a word- or phrase-based side (the front, when both
    /// are), otherwise the front, which makes one card per verse.
    var cardFocus: CardContent { cardFrontContent.isFocused ? cardFrontContent : cardBackContent.isFocused ? cardBackContent : cardFrontContent }
    var htmlLinks = false, pdfLinks = false, rtfLinks = true
    /// Verse PDFs default to Letter; flash-card PDFs default to the custom card dimensions.
    var customPage = false, flashcardCustomPage = true, width = 5.0, height = 3.0
    var flashcards = false, centerFlashcards = true, flashcardScaling = FlashcardScaling.off, ignoreSizesWhenScaling = false, allowBreaks = false
    /// PDF background images, as BackgroundStore names: `backgroundImage` goes on every page (flash-card
    /// fronts too); `backBackgroundImage` on flash-card backs when they don't share the front's image.
    var backgroundImage: String? = nil, backBackgroundImage: String? = nil
    var sameBackgroundBothSides = true
    /// How background images are sized. A new setting name (the old vector-only "backgroundScaling" is
    /// ignored when loading), so photos stay at their actual size for people who never chose otherwise.
    var backgroundFit = BackgroundFit.actualSize
    /// An outline of color around each letter of PDF text, so it reads clearly over background images.
    /// Transparency 0 is a solid outline, 1 invisible; thickness is how far it reaches beyond a thin base
    /// border, and softness how blurred its outer edge is, both in points.
    var textOutline = false
    var outlineTransparency = 0.4, outlineThickness = 0.0, outlineSoftness = 3.0
    /// Whether the outline uses `outlineColor` or a color picked per text color for the most contrast.
    var outlineColorMode = OutlineColorMode.custom
    @SRGBColor var outlineColor = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    static let outlineThicknessRange = 0.0...10.0, outlineSoftnessRange = 0.0...32.0
    /// How many rings of fading color a soft edge has for each point it reaches (see SoftnessRings):
    /// more is smoother, fewer is quicker. Each side has its own.
    var outlineSoftnessResolution = Options.defaultSoftnessResolution, backOutlineSoftnessResolution = Options.defaultSoftnessResolution
    static let outlineSoftnessResolutionRange = 0.5...8.0, defaultSoftnessResolution = 2.5
    /// With flash cards, whether the backs use the outline above (the front's) or their own, below.
    var sameOutlineBothSides = true
    /// Flash-card backs' own outline, used when `sameOutlineBothSides` is off; like the front's settings.
    var backTextOutline = false
    var backOutlineTransparency = 0.4, backOutlineThickness = 0.0, backOutlineSoftness = 3.0
    var backOutlineColorMode = OutlineColorMode.custom
    @SRGBColor var backOutlineColor = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

    /// One side's outline settings, gathered: the front's (and every page that isn't a flash card's back),
    /// or with flash cards the back's.
    struct Outline: Equatable {
        var enabled: Bool, transparency: Double, thickness: Double, softness: Double, resolution: Double
        var colorMode: OutlineColorMode, color: NSColor
    }
    var frontOutline: Outline {
        Outline(enabled: textOutline, transparency: outlineTransparency, thickness: outlineThickness, softness: outlineSoftness,
                resolution: outlineSoftnessResolution, colorMode: outlineColorMode, color: outlineColor)
    }
    var backOutline: Outline {
        guard flashcards, !sameOutlineBothSides else { return frontOutline }
        return Outline(enabled: backTextOutline, transparency: backOutlineTransparency, thickness: backOutlineThickness,
                       softness: backOutlineSoftness, resolution: backOutlineSoftnessResolution,
                       colorMode: backOutlineColorMode, color: backOutlineColor)
    }
    /// Gives the backs their own outline, starting as a copy of the front's so nothing changes until edited.
    mutating func separateBackOutline() {
        backTextOutline = textOutline; backOutlineTransparency = outlineTransparency
        backOutlineThickness = outlineThickness; backOutlineSoftness = outlineSoftness
        backOutlineSoftnessResolution = outlineSoftnessResolution
        backOutlineColorMode = outlineColorMode; backOutlineColor = outlineColor
        sameOutlineBothSides = false
    }
    var usesCustomPage: Bool { flashcards ? flashcardCustomPage : customPage }
    /// These settings for PNG pages: the same layout with nothing behind the text, so the page is transparent.
    var transparent: Options {
        var options = self
        options.backgroundImage = nil
        options.backBackgroundImage = nil
        return options
    }
    var pageSize: CGSize { usesCustomPage ? CGSize(width: width * 72, height: height * 72) : CGSize(width: 612, height: 792) }
}
extension Options {
    /// A reference written with the selected Psalm wording and book-name length.
    func reference(for verse: Verse) -> String {
        "\(displayedBookName(verse.book)) \(verse.chapter):\(verse.number)"
    }

    func displayedBookName(_ original: String) -> String {
        let book = singularPsalm && original == "Psalms" ? "Psalm" : original
        switch bookNameDisplay {
        case .full:
            return book
        case .shortest:
            return Self.shortBookNames[bookKey(book)] ?? Self.limitedBookName(book, letters: 3)
        case .maximum:
            return Self.limitedBookName(book, letters: max(1, bookNameMaxLetters))
        }
    }

    /// Familiar compact forms. A custom Bible book not in this table gets a readable three-letter fallback.
    private static let shortBookNames: [String: String] = [
        "genesis": "Gen", "exodus": "Ex", "leviticus": "Lev", "numbers": "Num", "deuteronomy": "Deut",
        "joshua": "Josh", "judges": "Judg", "ruth": "Ruth", "1samuel": "1 Sam", "2samuel": "2 Sam",
        "1kings": "1 Kgs", "2kings": "2 Kgs", "1chronicles": "1 Chr", "2chronicles": "2 Chr",
        "ezra": "Ezra", "nehemiah": "Neh", "esther": "Est", "job": "Job", "psalm": "Ps", "psalms": "Ps",
        "proverbs": "Prov", "ecclesiastes": "Eccl", "songofsolomon": "Song", "isaiah": "Isa",
        "jeremiah": "Jer", "lamentations": "Lam", "ezekiel": "Ezek", "daniel": "Dan", "hosea": "Hos",
        "joel": "Joel", "amos": "Amos", "obadiah": "Obad", "jonah": "Jonah", "micah": "Mic",
        "nahum": "Nah", "habakkuk": "Hab", "zephaniah": "Zeph", "haggai": "Hag",
        "zechariah": "Zech", "malachi": "Mal", "matthew": "Matt", "mark": "Mark", "luke": "Luke",
        "john": "Jn", "acts": "Acts", "romans": "Rom", "1corinthians": "1 Cor", "2corinthians": "2 Cor",
        "galatians": "Gal", "ephesians": "Eph", "philippians": "Phil", "colossians": "Col",
        "1thessalonians": "1 Thess", "2thessalonians": "2 Thess", "1timothy": "1 Tim", "2timothy": "2 Tim",
        "titus": "Titus", "philemon": "Phlm", "hebrews": "Heb", "james": "Jas", "1peter": "1 Pet",
        "2peter": "2 Pet", "1john": "1 Jn", "2john": "2 Jn", "3john": "3 Jn", "jude": "Jude",
        "revelation": "Rev",
    ]

    /// Limits alphabetic characters while preserving a leading ordinal number and avoiding trailing spaces.
    private static func limitedBookName(_ book: String, letters: Int) -> String {
        let prefix = book.prefix { $0.isNumber || $0.isWhitespace }
        let name = book.dropFirst(prefix.count)
        var used = 0
        let shortened = name.prefix { character in
            if character.isLetter {
                guard used < letters else { return false }
                used += 1
            }
            return true
        }
        let result = String(prefix + shortened).trimmingCharacters(in: .whitespaces)
        return result.isEmpty ? book : result
    }

    /// Loads saved settings: a setting missing from `data` keeps its default, unknown settings are ignored,
    /// and a damaged entry falls back to its default without losing the others.
    /// Saved settings' earlier names and their current ones: the text shadow became the text outline.
    static let renamedKeys = [
        "textShadow": "textOutline", "shadowTransparency": "outlineTransparency", "shadowSize": "outlineThickness",
        "shadowFade": "outlineSoftness", "shadowColorMode": "outlineColorMode", "shadowColor": "outlineColor",
    ]
    static func decodingWithDefaults(from data: Data) -> Options? {
        guard var saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let defaults = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(Options())) as? [String: Any] else { return nil }
        func decode(_ values: [String: Any]) -> Options? {
            (try? JSONSerialization.data(withJSONObject: values)).flatMap { try? JSONDecoder().decode(Options.self, from: $0) }
        }
        /// Saved groups of settings (such as a count's style) keep their saved entries and take defaults
        /// for any added since.
        func merge(_ defaultValue: Any, _ savedValue: Any) -> Any {
            guard let defaultGroup = defaultValue as? [String: Any], let savedGroup = savedValue as? [String: Any] else { return savedValue }
            return defaultGroup.merging(savedGroup, uniquingKeysWith: merge)
        }
        // Settings saved under an earlier name carry over to the new one.
        for (old, new) in renamedKeys where saved[new] == nil {
            if let value = saved.removeValue(forKey: old) { saved[new] = value }
        }
        saved = saved.reduce(into: [:]) { result, entry in result[entry.key] = defaults[entry.key].map { merge($0, entry.value) } ?? entry.value }
        if let options = decode(defaults.merging(saved) { _, saved in saved }) { return options }
        // Something is damaged: take the saved entries one at a time, keeping each that still decodes.
        var merged = defaults
        for (key, value) in saved {
            var trial = merged
            trial[key] = value
            if decode(trial) != nil { merged = trial }
        }
        return decode(merged)
    }
}

/// An NSColor saved as its sRGB components `[red, green, blue]`, so Options can use synthesized Codable.
@propertyWrapper struct SRGBColor: Codable, Equatable {
    var wrappedValue: NSColor
    init(wrappedValue: NSColor) { self.wrappedValue = wrappedValue }
    init(from decoder: Decoder) throws {
        let rgb = try decoder.singleValueContainer().decode([Double].self)
        guard rgb.count == 3 else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Expected [red, green, blue]")) }
        wrappedValue = NSColor(srgbRed: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1)
    }
    func encode(to encoder: Encoder) throws {
        let color = wrappedValue.usingColorSpace(.sRGB) ?? .black
        var container = encoder.singleValueContainer()
        try container.encode([color.redComponent, color.greenComponent, color.blueComponent].map(Double.init))
    }
}

/// A named set of marking settings (colors, styles, count numbers, references, opening and closing words,
/// priorities), to switch between ways of marking at once, such as one for reading and one for printing.
/// Output, flash-card and page settings, and word lists, aren't part of a style.
struct MarkingStyle: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    /// The settings the style was saved from; only the marking ones are used.
    var options: Options

    /// Saved styles, read leniently: each style's settings load like the app's own (defaults for settings
    /// added since, earlier names carried over), and a damaged style is skipped rather than losing them all.
    static func decodingSaved(from data: Data) -> [MarkingStyle] {
        guard let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return entries.compactMap { entry in
            guard let name = entry["name"] as? String,
                  let settings = entry["options"].flatMap({ try? JSONSerialization.data(withJSONObject: $0) }),
                  let options = Options.decodingWithDefaults(from: settings) else { return nil }
            let id = (entry["id"] as? String).flatMap(UUID.init(uuidString:)) ?? UUID()
            return MarkingStyle(id: id, name: name, options: options)
        }
    }

    /// The styles that come with the app.
    static let builtIn: [MarkingStyle] = {
        let standard = Options()
        var reading = standard
        reading.showWordReferences = false
        reading.phraseMarking.showReferences = false
        reading.uniqueBeginning.showMarker = false
        reading.uniqueEnding.showMarker = false
        var endNotes = standard
        endNotes.referencePlacement = .endOfVerse
        var highlighter = standard
        highlighter.colorStyle = .highlight
        highlighter.phraseMarking.colorStyle = .highlight
        var print = standard
        print.useColors = false
        print.countMarkers = true
        print.phraseMarking.countMarkers = true
        return [
            MarkingStyle(id: UUID(uuidString: "6C1E0D62-0000-4000-8000-000000000001")!, name: "Standard", options: standard),
            MarkingStyle(id: UUID(uuidString: "6C1E0D62-0000-4000-8000-000000000002")!, name: "Easy reading (no references or dividers)", options: reading),
            MarkingStyle(id: UUID(uuidString: "6C1E0D62-0000-4000-8000-000000000003")!, name: "Other verses at the end of each verse", options: endNotes),
            MarkingStyle(id: UUID(uuidString: "6C1E0D62-0000-4000-8000-000000000004")!, name: "Highlighter", options: highlighter),
            MarkingStyle(id: UUID(uuidString: "6C1E0D62-0000-4000-8000-000000000005")!, name: "Black and white with count numbers", options: print),
        ]
    }()
}

extension Options {
    /// These settings with the marking of `style` (everything a MarkingStyle covers) in place of their own.
    func withMarking(from style: Options) -> Options {
        var result = self
        result.useColors = style.useColors
        result.markWords = style.markWords
        result.showWordReferences = style.showWordReferences
        result.referencesOnlyForColoredWords = style.referencesOnlyForColoredWords
        result.referencePlacement = style.referencePlacement
        result.directions = style.directions
        result.countMarkers = style.countMarkers
        result.colorStyle = style.colorStyle
        result.blue = style.blue; result.green = style.green; result.red = style.red
        result.colorOnce = style.colorOnce; result.colorTwice = style.colorTwice; result.colorThreeTimes = style.colorThreeTimes
        result.styleOnce = style.styleOnce; result.styleTwice = style.styleTwice; result.styleThreeTimes = style.styleThreeTimes
        result.highlightOnce = style.highlightOnce; result.highlightTwice = style.highlightTwice; result.highlightThreeTimes = style.highlightThreeTimes
        result.highlightOpacity = style.highlightOpacity
        result.separateHighlightOpacities = style.separateHighlightOpacities
        result.highlightOnceOpacity = style.highlightOnceOpacity
        result.highlightTwiceOpacity = style.highlightTwiceOpacity
        result.highlightThreeTimesOpacity = style.highlightThreeTimesOpacity
        // Whether phrases are marked follows the comparison, so a style keeps how they look but not that switch.
        let markPhrases = result.markPhrases
        result.phraseMarking = style.phraseMarking
        result.markPhrases = markPhrases
        result.uniqueBeginning = style.uniqueBeginning
        result.uniqueEnding = style.uniqueEnding
        result.uniqueEndingMatchesBeginning = style.uniqueEndingMatchesBeginning
        result.priorityOrder = style.priorityOrder
        result.splitCountPriorities = style.splitCountPriorities
        result.detailedPriorityOrder = style.detailedPriorityOrder
        return result
    }

    /// Whether these settings mark verses exactly as `style` does.
    func marksLike(_ style: Options) -> Bool { withMarking(from: style) == self }
}
