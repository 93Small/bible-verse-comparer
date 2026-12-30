import Foundation

/// The Strong's number of each word of the built-in KJV, so words can be counted by the Hebrew or Greek
/// word they translate. Built from the public-domain KJV with Strong's numbers of CrossWire and
/// eBible.org, aligned word by word to the app's KJV text (see Resources/Strongs/ABOUT STRONG'S NUMBERS).
/// Words without a number (most "the", "of", "unto", and words the translators supplied) keep their spelling.
final class StrongsIndex: Sendable {
    /// For each verse reference, its words' numbers in order, space-separated, "-" for none:
    /// "G1063 G2316 G3779 G25 - G2889 …". A word translating two Greek words has "G3588+G2316".
    private let tags: [String: String]

    init(contentsOf url: URL) throws {
        guard let tags = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: String] else {
            throw AppFailure("The Strong's numbers file is damaged.")
        }
        self.tags = tags
    }

    /// The numbers that ship with the app, read the first time they're needed; nil if missing.
    static let shared: StrongsIndex? = Bundle.main.resourceURL.flatMap {
        try? StrongsIndex(contentsOf: $0.appendingPathComponent("Strongs").appendingPathComponent("KJV Strongs.json"))
    }

    /// Each of the verse's `wordCount` words' number (nil for none); nil when the verse isn't one the
    /// numbers were made for (another Bible's text, or an edited verse).
    func numbers(for verse: Verse, wordCount: Int) -> [String?]? {
        guard var line = tags[verse.reference] else { return nil }
        var result = [String?]()
        result.reserveCapacity(wordCount)
        line.withUTF8 { bytes in
            let count = bytes.count
            var i = 0
            while i < count {
                while i < count && bytes[i] == 0x20 { i += 1 }
                if i >= count { break }
                let start = i
                while i < count && bytes[i] != 0x20 { i += 1 }
                if i - start == 1 && bytes[start] == 0x2D {
                    result.append(nil)
                } else {
                    result.append(String(decoding: UnsafeBufferPointer(rebasing: bytes[start..<i]), as: UTF8.self))
                }
            }
        }
        return result.count == wordCount ? result : nil
    }

    /// Whether a comparison key is a Strong's number ("G25", "H430", "G3588+G2316") rather than a spelling,
    /// which is always lowercase.
    static func isNumber(_ key: String) -> Bool {
        guard let first = key.first, first == "G" || first == "H" else { return false }
        return key.dropFirst().allSatisfy { $0.isNumber || $0 == "+" || $0 == "G" || $0 == "H" }
    }

    /// A number as shown, with its original word when the dictionary has it: "G26 ἀγάπη agápē", or
    /// "G3588 ὁ ho, G2316 θεός theós" for a word translating two.
    static func display(_ key: String, lexicon: StrongsLexicon? = StrongsLexicon.shared) -> String {
        key.split(separator: "+").map { number in
            let number = String(number)
            guard let entry = lexicon?.entry(number) else { return number }
            return [number, entry.lemma, entry.transliteration].filter { !$0.isEmpty }.joined(separator: " ")
        }.joined(separator: ", ")
    }
}

/// Strong's dictionary: for each number, the Hebrew or Greek word, its transliteration and Strong's
/// definition. From Open Scriptures' Strong's dictionaries, licensed CC-BY-SA 4.0
/// (see Resources/Strongs/ABOUT STRONG'S NUMBERS).
final class StrongsLexicon: Sendable {
    struct Entry: Sendable, Equatable {
        let number: String
        let lemma: String
        let transliteration: String
        let definition: String
    }

    /// Number → [lemma, transliteration, definition].
    private let entries: [String: [String]]

    init(contentsOf url: URL) throws {
        guard let entries = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: [String]] else {
            throw AppFailure("The Strong's dictionary file is damaged.")
        }
        self.entries = entries
    }

    /// The dictionary that ships with the app, read the first time it's needed; nil if missing.
    static let shared: StrongsLexicon? = Bundle.main.resourceURL.flatMap {
        try? StrongsLexicon(contentsOf: $0.appendingPathComponent("Strongs").appendingPathComponent("Strongs Lexicon.json"))
    }

    var count: Int { entries.count }

    /// One number's entry ("G26"); nil if the dictionary doesn't have it.
    func entry(_ number: String) -> Entry? {
        guard let fields = entries[number], fields.count == 3 else { return nil }
        return Entry(number: number, lemma: fields[0], transliteration: fields[1], definition: fields[2])
    }

    /// The entries of a comparison key's numbers ("G3588+G2316" has two), in order.
    func entries(forKey key: String) -> [Entry] {
        key.split(separator: "+").compactMap { entry(String($0)) }
    }
}
