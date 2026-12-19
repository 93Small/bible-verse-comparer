import Foundation

struct ComparisonEngine: Sendable {
    private let recent = RecentComparisons()

    func compare(_ source: String, in bible: Bible, limit: AppModel.VerseLimit?,
                 unit: ComparisonUnit, matching: WordMatching) -> (Bible.Selection, Comparison?) {
        PerformanceTrace.measure("Verse Comparison") {
            let key = RecentComparisons.Key(bible: ObjectIdentifier(bible), source: source, limit: limit, unit: unit, matching: matching)
            if let saved = recent.comparison(for: key) {
                PerformanceTrace.event("Comparison Cache Hit")
                return saved
            }
            let selection = PerformanceTrace.measure("Verse Selection") { bible.select(source) }
            let strongs = matching == .strongs ? StrongsIndex.shared : nil
            guard selection.errors.isEmpty, !selection.verses.isEmpty else { return (selection, nil) }
            let comparison = PerformanceTrace.measure("Comparison Build") {
                switch limit {
                case nil: Comparison(selection.verses, unit: unit, matching: matching, strongs: strongs)
                case let limit? where limit.comparesWholeList: Comparison(selection.verses, outputLimit: limit.count, unit: unit, matching: matching, strongs: strongs)
                case let limit?: Comparison(Array(selection.verses.prefix(limit.count)), unit: unit, matching: matching, strongs: strongs)
                }
            }
            recent.save(selection, comparison, for: key)
            return (selection, comparison)
        }
    }
}

/// The last few comparisons with what they were made from, newest first. Comparisons never change, so
/// one made from the same Bible, list, limit and unit can be shown again as it is. Up to four are kept,
/// fewer when they're long (about 4 MB per 600 verses): older ones go once the total passes the budget,
/// though the newest is always kept.
final class RecentComparisons: Sendable {
    struct Key: Equatable, Sendable {
        let bible: ObjectIdentifier, source: String, limit: AppModel.VerseLimit?, unit: ComparisonUnit
        var matching = WordMatching.exact
    }
    private static let kept = 4
    static let verseBudget = 2_000
    private let entries = Locked<[(key: Key, selection: Bible.Selection, comparison: Comparison)]>([])

    func comparison(for key: Key) -> (Bible.Selection, Comparison)? {
        entries.withLock { entries in entries.first { $0.key == key }.map { ($0.selection, $0.comparison) } }
    }
    func save(_ selection: Bible.Selection, _ comparison: Comparison, for key: Key) {
        entries.withLock { entries in
            entries.removeAll { $0.key == key }
            entries.insert((key, selection, comparison), at: 0)
            if entries.count > Self.kept { entries.removeLast() }
            while entries.count > 1, entries.reduce(0, { $0 + $1.comparison.verses.count }) > Self.verseBudget { entries.removeLast() }
        }
    }
}
