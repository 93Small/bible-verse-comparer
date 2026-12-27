import Testing
import Foundation
@testable import Bible_Verse_Comparer

/// The Output tab's Quick setup buttons, and which settings count as advanced.
@Suite("Quick setup")
@MainActor
struct QuickSetupTests {
    @Test func eachSetupSetsItsContentsFormatAndMarking() async throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults)
        await model.finishPendingWork()
        for setup in QuickSetup.all {
            model.applyQuickSetup(setup)
            #expect(model.content == setup.content && model.format == setup.format)
            #expect(model.currentMarkingStyle?.id == setup.style.id)
            #expect(model.matches(setup))
            #expect(QuickSetup.all.filter(model.matches) == [setup], "only one setup is shown selected")
        }
        // Changing the marking afterwards leaves the setup.
        model.options.useColors.toggle()
        #expect(!QuickSetup.all.contains(where: model.matches))
    }

    @Test func numberedMemorizeUsesVerseCardsWithoutColor() throws {
        let name = "VerseComparerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { forgetDefaults(name) }
        let model = AppModel(defaults: defaults, bibleFolder: nil)
        model.options.cardFrontContent = .words
        model.options.cardBackContent = .sharedPhrases
        let numbered = QuickSetup.all.first { $0.useVerseCards }
        let setup = try #require(numbered)
        model.applyQuickSetup(setup)
        #expect(model.content == .flashcards && model.format == .pdf)
        #expect(model.options.cardFrontContent == .verseReference)
        #expect(model.options.cardBackContent == .verseText)
        #expect(!model.options.useColors && model.options.countMarkers && model.options.phraseMarking.countMarkers)
        #expect(model.matches(setup))
        model.options.cardFrontContent = .words
        #expect(!model.matches(setup))
    }

    @Test func everySetupsFormatSuitsItsContents() {
        for setup in QuickSetup.all { #expect(setup.content.formats.contains(setup.format)) }
        #expect(Set(QuickSetup.all.map(\.name)).count == QuickSetup.all.count)
    }

    /// Every advanced title is a real setting, so search turns Advanced on for it.
    @Test func advancedSettingsAreInTheIndex() {
        let titles = Set(SettingsIndex.entries.map(\.title))
        #expect(SettingsIndex.advanced.subtracting(titles).isEmpty)
    }
}

/// The preset menu's button shows a long name shortened, so the name can't widen the settings panel.
@Suite("Preset menu")
@MainActor
struct PresetMenuTests {
    @Test func shortNamesAreShownWhole() {
        #expect(MarkingStylePicker.shortened("Standard") == "Standard")
        let exact = String(repeating: "a", count: MarkingStylePicker.shownLength)
        #expect(MarkingStylePicker.shortened(exact) == exact)
    }

    @Test func longNamesAreCutWithAnEllipsis() {
        let shown = MarkingStylePicker.shortened("Easy reading (no references or dividers)")
        #expect(shown == "Easy reading (no re…")
        #expect(shown.count <= MarkingStylePicker.shownLength)
        // No space left before the ellipsis.
        #expect(MarkingStylePicker.shortened("Other verses at the end of each verse") == "Other verses at the…")
    }

    @Test func everyBuiltInPresetFitsTheLimit() {
        for style in MarkingStyle.builtIn {
            #expect(MarkingStylePicker.shortened(style.name).count <= MarkingStylePicker.shownLength)
        }
    }
}
