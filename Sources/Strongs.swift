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
        guard let line = tags[verse.reference] else { return nil }
        let numbers = line.split(separator: " ").map { $0 == "-" ? nil : String($0) }
        return numbers.count == wordCount ? numbers : nil
    }

    /// Whether a comparison key is a Strong's number ("G25", "H430", "G3588+G2316") rather than a spelling,
    /// which is always lowercase.
    static func isNumber(_ key: String) -> Bool {
        guard let first = key.first, first == "G" || first == "H" else { return false }
        return key.dropFirst().allSatisfy { $0.isNumber || $0 == "+" || $0 == "G" || $0 == "H" }
    }

    /// A number as shown: "G25", or "G3588, G2316" for a word translating two.
    static func display(_ key: String) -> String { key.replacingOccurrences(of: "+", with: ", ") }
}
