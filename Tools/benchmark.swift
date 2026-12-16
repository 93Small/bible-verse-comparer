// Times the app's heavy work in an optimized build, with the memory each part keeps.
// Run with Tools/benchmark.sh (tests and Xcode's debug builds are 10–30 times slower, so time it here).
import Foundation

@main struct Benchmark {
    static let clock = ContinuousClock()

    /// Memory the app has allocated and not freed, in MB.
    static func allocated() -> Double {
        var statistics = malloc_statistics_t()
        malloc_zone_statistics(nil, &statistics)
        return Double(statistics.size_in_use) / 1_048_576
    }

    /// Runs `work` (the best of `runs` times) and prints its time, with the memory its result keeps.
    @discardableResult static func measure<T>(_ name: String, runs: Int = 3, keeps: Bool = false, _ work: () throws -> T) rethrows -> T {
        var best = Duration.seconds(1_000), result: T?
        var kept = 0.0
        for _ in 0..<runs {
            result = nil
            let before = allocated(), start = clock.now
            let value = try work()
            best = min(best, start.duration(to: clock.now))
            kept = allocated() - before
            result = value
        }
        let ms = Double(best.components.seconds) * 1000 + Double(best.components.attoseconds) / 1e15
        print(name.padding(toLength: 32, withPad: " ", startingAt: 0) + String(format: "%9.1f ms", ms) + (keeps ? String(format: "   %6.1f MB", kept) : ""))
        return result!
    }

    @MainActor static func main() throws {
        let resources = URL(fileURLWithPath: CommandLine.arguments[1])
        let bible = try measure("Load the KJV", keeps: true) { try Bible(folder: resources.appendingPathComponent("Bible Books")) }
        let strongs = measure("Load Strong's numbers", keeps: true) { try? StrongsIndex(contentsOf: resources.appendingPathComponent("Strongs/KJV Strongs.json")) }
        measure("Load the Strong's dictionary", keeps: true) { try? StrongsLexicon(contentsOf: resources.appendingPathComponent("Strongs/Strongs Lexicon.json")) }
        let treasury = try measure("Load the Treasury", keeps: true) { try TreasuryOfScripture(contentsOf: resources.appendingPathComponent("TSK/TSK.bin")) }
        let search = measure("Build the search index", keeps: true) { BibleSearch(bible) }
        measure("Search: love") { search.search("love", match: .allWords, scope: .wholeBible, wordForms: false, limit: 2_000) }
        measure("Search: love, with word forms") { search.search("love", match: .allWords, scope: .wholeBible, wordForms: true, limit: 2_000) }
        measure("Search: lov*") { search.search("lov*", match: .allWords, scope: .wholeBible, wordForms: false, limit: 2_000) }
        measure("Search: \"the son of man\"") { search.search("the son of man", match: .phrase, scope: .wholeBible, wordForms: false, limit: 2_000) }

        let gospels = (1...28).map { "Matthew \($0)" } + (1...16).map { "Mark \($0)" } + (1...24).map { "Luke \($0)" } + (1...21).map { "John \($0)" }
        let lists = [("Psalm 119", "Psalm 119"), ("Genesis 1–20", (1...20).map { "Genesis \($0)" }.joined(separator: "\n")),
                     ("The Gospels", gospels.joined(separator: "\n"))]
        for (name, list) in lists {
            let verses = bible.select(list).verses
            print("\n\(name) (\(verses.count) verses)")
            let words = measure("  Compare words") { Comparison(verses) }
            measure("  Compare word forms") { Comparison(verses, matching: .forms) }
            measure("  Compare Strong's numbers") { Comparison(verses, matching: .strongs, strongs: strongs) }
            Comparison.forgetSavedRuns()
            let phrases = measure("  Compare phrases", runs: 1) { Comparison(verses, unit: .longestPhrases(minimum: 2)) }
            measure("  Word index") { Concordance(words) }
            measure("  Phrase index") { Concordance(phrases, phrases: true) }
            measure("  Related verses") { treasury.suggestions(for: verses, in: bible) }
            let documents = Documents(comparison: words, options: Options())
            measure("  HTML") { documents.html() }
            measure("  RTF") { documents.rtf() }
            try measure("  PDF") { try documents.pdf() }
        }
    }
}
