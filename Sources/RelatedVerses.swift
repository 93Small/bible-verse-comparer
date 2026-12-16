import Foundation

/// The Treasury of Scripture Knowledge (R. A. Torrey's edition of the 1830s work, public domain): for the
/// words and phrases of each verse, other verses on the same subject. 29,000 verses have entries.
final class TreasuryOfScripture: Sendable {
    /// A word or phrase of a verse and the references the Treasury gives for it ("Proverbs 8:22-24").
    struct Entry: Sendable, Equatable {
        let word: String
        let references: [String]
    }
    private let entries: [String: [Entry]]

    init(contentsOf url: URL) throws {
        guard let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: [[Any]]] else {
            throw AppFailure("The Treasury of Scripture Knowledge file is damaged.")
        }
        entries = object.mapValues { rows in
            rows.compactMap { row in
                guard row.count == 2, let word = row[0] as? String, let references = row[1] as? [String] else { return nil }
                return Entry(word: word, references: references)
            }
        }
    }

    /// The Treasury that ships with the app, read the first time it's needed; nil if missing.
    static let shared: TreasuryOfScripture? = Bundle.main.resourceURL.flatMap {
        try? TreasuryOfScripture(contentsOf: $0.appendingPathComponent("TSK").appendingPathComponent("TSK.json"))
    }

    /// The entries for a verse, in the verse's order ("Genesis 1:1": "beginning", then "God").
    func entries(for reference: String) -> [Entry] { entries[reference] ?? [] }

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
        let listed = Set(verses.map(\.reference))
        var found = [String: Suggestion]()
        for verse in verses {
            for entry in entries(for: verse.reference) {
                for reference in entry.references {
                    if found[reference] != nil {
                        if !found[reference]!.sources.contains(where: { $0.reference == verse.reference }) {
                            found[reference]!.sources.append((verse.reference, entry.word))
                        }
                        continue
                    }
                    let selection = bible.select(reference)
                    guard selection.errors.isEmpty, !selection.verses.isEmpty,
                          !selection.verses.allSatisfy({ listed.contains($0.reference) }) else { continue }
                    found[reference] = Suggestion(reference: reference.replacingOccurrences(of: "-", with: "–"),
                                                  verses: selection.verses, sources: [(verse.reference, entry.word)])
                }
            }
        }
        return found.values.sorted { a, b in
            if a.sources.count != b.sources.count { return a.sources.count > b.sources.count }
            return Self.order(a.verses[0]) < Self.order(b.verses[0])
        }
    }

    /// Where a verse comes in the Bible, for sorting.
    private static func order(_ verse: Verse) -> (Int, Int, Int) {
        (Canon.position(ofBook: bookKey(verse.book)) ?? Int.max, verse.chapter, verse.number)
    }
}
