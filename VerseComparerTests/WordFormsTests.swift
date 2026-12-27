import Testing
import Foundation
import AppKit
@testable import Bible_Verse_Comparer

@Suite("Word forms")
struct WordFormsTests {
    @Test(arguments: [
        ["love", "loved", "loveth", "lovest", "loving", "loves", "lovedst"],
        ["sin", "sinned", "sinneth", "sinning", "sins"],
        ["bless", "blessed", "blesseth", "blessing", "blessings", "blest"],
        ["offer", "offered", "offering", "offerings"],
        ["carry", "carried", "carrieth", "carrying"],
        ["city", "cities"], ["die", "died", "dieth", "dying", "dies"],
        ["speak", "spake", "spoken", "speaketh", "speaking"], ["say", "said", "saith", "sayest"],
        ["come", "came", "cometh", "coming"], ["begin", "beginning", "began"], ["try", "tried"],
        ["king", "kings"], ["need", "needs", "needed"], ["eye", "eyes"], ["house", "houses"],
        ["god", "gods", "god's"], ["man", "men"], ["have", "hath", "had", "hast"],
        ["baptize", "baptized", "baptizest", "baptizeth", "baptizing", "baptism", "baptisms", "baptist", "baptist's"],
        // Families: the action, the one who does it, the quality, comparatives and ordinals.
        ["judge", "judged", "judgment", "judgments", "judgement"], ["circumcise", "circumcised", "circumcision"],
        ["pray", "prayed", "prayer", "prayers"], ["keep", "kept", "keeper", "keepers"], ["sin", "sinner", "sinful"],
        ["redeem", "redeemed", "redeemer"], ["sing", "sang", "singer", "singers"], ["hear", "heard", "hearer"],
        ["righteous", "righteousness", "righteousnesses"], ["faith", "faithful", "faithfulness"],
        ["holy", "holiness", "holier", "holiest"], ["great", "greater", "greatest", "greatness"],
        ["create", "created", "creation", "creator", "creature", "creatures"], ["glory", "glorious", "glorieth"],
        ["seven", "seventh"], ["four", "fourth"], ["hundred", "hundredth"], ["bless", "blessed", "blessedness"],
    ])
    func formsShareAStem(_ forms: [String]) {
        #expect(Set(forms.map(WordForms.stem)).count == 1, "\(forms.map { "\($0)→\(WordForms.stem($0))" })")
    }

    /// Words that only look like forms of other words stay apart.
    @Test(arguments: [("priest", "pry"), ("beast", "be"), ("feast", "fee"), ("east", "ea"), ("morning", "morn"),
                      ("evening", "even"), ("forest", "for"), ("this", "thi"), ("jesus", "jesu"), ("inn", "in"),
                      ("water", "wat"), ("thing", "th"), ("witness", "wit"), ("earth", "ear"), ("potter", "pot"),
                      ("summer", "sum"), ("shoulder", "should"), ("corner", "corn"), ("handful", "hand"),
                      ("business", "busy"), ("conversation", "convert"), ("brother", "broth"), ("seventy", "seven"),
                      ("health", "heal"), ("master", "mast"), ("tender", "tend")])
    func lookalikesStayApart(_ pair: (String, String)) {
        #expect(WordForms.stem(pair.0) != WordForms.stem(pair.1))
    }

    /// 1 John 4:7–8: "love" three times and "loveth" twice.
    private func comparison(_ matching: WordMatching) -> Comparison {
        Comparison(bundledBible.select("1 John 4:7-8").verses, matching: matching)
    }

    @Test func formsAreCountedAsOneWord() throws {
        let exact = comparison(.exact), forms = comparison(.forms)
        #expect(exact.counts["love"] == 3 && exact.counts["loveth"] == 2)
        #expect(forms.counts[WordForms.stem("love")] == 5)
        let loveth = try #require(forms.verses[0].words.first { $0.text == "loveth" })
        // The spelling is kept for word lists, whatever is counted.
        #expect(loveth.form == "loveth" && loveth.key == WordForms.stem("love"))
        #expect(forms.key(of: "loveth") == WordForms.stem("love"))
        #expect(exact.key(of: "loveth") == "loveth")
    }

    @Test func indexEntriesListEverySpelling() throws {
        let entry = try #require(Concordance(comparison(.forms)).entries.first { $0.word.hasPrefix("love") })
        #expect(entry.word == "love, loveth")
        #expect(entry.count == 5)
        #expect(Concordance(comparison(.exact)).entries.contains { $0.word == "loveth" && $0.count == 2 })
    }

    @Test func wordListsStillMatchTheSpelling() throws {
        var options = Options()
        options.wordLists = [WordList(name: "Test", entries: ["loveth"], color: .orange)]
        let documents = Documents(comparison: comparison(.forms), options: options)
        let row = comparison(.forms).verses[1]
        let marks = documents.listMarks(row).lists
        for (word, list) in zip(row.words, marks) { #expect((list != nil) == (word.form == "loveth"), "\(word.text)") }
    }

    @Test func searchCanMatchWordForms() {
        let search = BibleSearchTests.search
        let spelled = search.search("speak", match: .allWords, scope: .book("john"))
        let forms = search.search("speak", match: .allWords, scope: .book("john"), wordForms: true)
        #expect(forms.total > spelled.total)
        #expect(forms.hits.contains { $0.verse.reference == "John 1:15" })   // "…of whom I spake"
    }

    @MainActor @Test func changingTheSettingComparesAgain() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        model.input = "1 John 4:7-8"
        model.compare()
        await model.finishPendingWork()
        #expect(model.comparison?.counts["loveth"] == 2)
        model.options.wordMatching = .forms
        #expect(!model.ready)
        await model.finishPendingWork()
        #expect(model.ready)
        #expect(model.comparison?.matching == .forms)
        #expect(model.comparison?.counts[WordForms.stem("love")] == 5)
        #expect(model.status.contains("word forms"))
    }

    @Test func phrasesMatchByWordForms() {
        let verses = [
            Verse(book: "Test", chapter: 1, number: 1, text: "For he loved the world and gave his life."),
            Verse(book: "Test", chapter: 1, number: 2, text: "Yea, he loveth the world and giveth his life."),
        ]
        func phrases(_ matching: WordMatching) -> [String] {
            let comparison = Comparison(verses, unit: .longestPhrases(minimum: 2), matching: matching)
            return comparison.sharedRuns(in: 0).map { comparison.verses[0].words[$0.words].map(\.text).joined(separator: " ") }
        }
        #expect(phrases(.exact) == ["the world and", "his life"])
        #expect(phrases(.forms) == ["he loved the world and gave his life"])
    }
}
