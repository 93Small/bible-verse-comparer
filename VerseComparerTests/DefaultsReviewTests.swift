import Testing
import Foundation
import AppKit
@testable import Bible_Verse_Comparer

/// The built-in word lists' stray entries, and default colors that keep words and phrases apart.
@Suite("Built-in lists and default colors")
struct DefaultsReviewTests {
    @Test func builtInListsDontListCommonWords() throws {
        for name in WordList.builtInNames {
            let list = try #require(WordList.builtInList(name, color: .yellow))
            for stray in ["I", "I.", "O", "a", "A"] { #expect(!list.entries.contains(stray), "\(name) lists “\(stray)”") }
        }
    }

    @Test func listsSavedWithTheStrayEntriesLoseThem() {
        var places = WordList(name: "Place Names", entries: ["Ai", "I.", "Ibleam"], color: .yellow)
        places.builtIn = "Place Names"
        var nouns = WordList(name: "Nouns", entries: ["O", "ox"], color: .yellow)
        nouns.builtIn = "Nouns"
        // A list the user made keeps whatever they put in it.
        let mine = WordList(name: "Mine", entries: ["I.", "O"], color: .yellow)
        let fixed = WordList.removingStrayEntries([places, nouns, mine])
        #expect(fixed[0].entries == ["Ai", "Ibleam"])
        #expect(fixed[1].entries == ["ox"])
        #expect(fixed[2].entries == ["I.", "O"])
    }

    @MainActor @Test func savedSettingsAreFixedWhenLoaded() throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        var places = WordList(name: "Place Names", entries: ["Ai", "I."], color: .yellow)
        places.builtIn = "Place Names"
        defaults.set(try JSONEncoder().encode([places]), forKey: AppModel.Key.wordLists)
        let options = PreferencesStore(defaults: defaults).loadOptions(for: AppDefaults())
        #expect(options.wordLists.first?.entries == ["Ai"])
    }

    /// No phrase count shares a color with a word count, as text or as highlight.
    @Test func phraseColorsDifferFromWordColors() {
        let options = Options()
        func hex(_ color: NSColor) -> String {
            let c = color.usingColorSpace(.sRGB)!
            return String(format: "%02x%02x%02x", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
        }
        let wordText = Set([options.blue, options.green, options.red].map(hex))
        let wordHighlights = Set([options.highlightOnce, options.highlightTwice, options.highlightThreeTimes].map(hex))
        let phrase = options.phraseMarking
        #expect(wordText.isDisjoint(with: [phrase.twice, phrase.threeTimes, phrase.fourTimes].map(hex)))
        #expect(wordHighlights.isDisjoint(with: [phrase.highlightTwice, phrase.highlightThreeTimes, phrase.highlightFourTimes].map(hex)))
    }

    @Test func occurrenceMarkersAreNumbersByDefault() {
        let options = Options()
        #expect(options.markerStyle == .numbers && options.phraseMarking.markerStyle == .numbers)
    }
}
