import Testing
import Foundation
@testable import Bible_Verse_Comparer

/// The Export tab's Quick setup buttons, and which settings count as advanced.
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
