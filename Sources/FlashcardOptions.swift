import Foundation

enum FlashcardScaling: String, CaseIterable, Codable, Identifiable {
    case off = "Off"
    case front = "Front only"
    case back = "Back only"
    case both = "Front and back"

    var id: String { rawValue }
    var scalesFront: Bool { self == .front || self == .both }
    var scalesBack: Bool { self == .back || self == .both }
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
    /// Word lists: one card per word of the chosen lists (`Options.cardWordLists`) found in the verses,
    /// listing every verse it occurs in.
    case wordLists = "Word lists"

    var id: String { rawValue }
    /// The sides that show a whole verse.
    var showsVerse: Bool { self == .verseText || self == .wholeVerse }
    var showsWords: Bool { self == .words }
    var showsPhrases: Bool { self == .sharedPhrases }
    var showsListWords: Bool { self == .wordLists }
    /// Whether this side makes one card per word or phrase rather than one per verse.
    var isFocused: Bool { showsWords || showsPhrases || showsListWords }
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
