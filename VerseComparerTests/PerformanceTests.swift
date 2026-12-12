import Foundation
import Testing
@testable import Bible_Verse_Comparer

/// Repeatable workloads for comparing performance between commits. These tests verify the output and
/// print elapsed times; they deliberately avoid hard timing limits because CI and developer Macs differ.
@Suite("Performance baselines", .serialized)
struct PerformanceBaselineTests {
    @Test func wordComparisonAtCommonAndStressSizes() {
        for count in [10, 100, 500, 1_000] {
            let verses = Self.verses(count)
            let (comparison, duration) = Self.timed {
                Comparison(verses)
            }

            #expect(comparison.verses.count == count)
            #expect(comparison.counts["shared"] == count)
            Self.report("word comparison", count: count, duration: duration)
        }
    }

    @Test func sharedPhraseComparisonAtCommonAndStressSizes() {
        for count in [10, 100, 500] {
            let verses = Self.verses(count)
            let (comparison, duration) = Self.timed {
                Comparison(verses, unit: .longestPhrases())
            }

            #expect(comparison.verses.count == count)
            #expect(!comparison.phraseCandidates.isEmpty)
            Self.report("phrase comparison", count: count, duration: duration)
        }
    }

    @Test func documentRenderingBaselines() throws {
        let comparison = Comparison(Self.verses(100), unit: .longestPhrases())

        let (html, htmlDuration) = Self.timed {
            Documents(comparison: comparison, options: Options()).html()
        }
        #expect(!html.isEmpty)
        Self.report("HTML render", count: 100, duration: htmlDuration)

        let documents: Documents = Documents(comparison: comparison, options: Options())
        let (pdf, pdfDuration) = try Self.timed {
            try documents.pdf()
        }
        #expect(!pdf.data.isEmpty)
        Self.report("PDF render", count: 100, duration: pdfDuration)
    }

    private static func verses(_ count: Int) -> [Verse] {
        (0..<count).map { index in
            Verse(
                book: "Test",
                chapter: index / 50 + 1,
                number: index % 50 + 1,
                text: "A shared phrase appears in group \(index % 20), with distinct ending number \(index)."
            )
        }
    }

    private static func timed<Value>(_ work: () throws -> Value) rethrows -> (Value, Duration) {
        let clock = ContinuousClock()
        let start = clock.now
        let value = try work()
        return (value, start.duration(to: clock.now))
    }

    private static func report(_ operation: String, count: Int, duration: Duration) {
        print("PERFORMANCE BASELINE | \(operation) | \(count) verses | \(duration)")
    }
}
