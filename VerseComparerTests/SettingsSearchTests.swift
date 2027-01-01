import Testing
@testable import Bible_Verse_Comparer

@Suite("Settings search")
struct SettingsSearchTests {
    private func sections(_ query: String) -> Set<SettingsDestination> { Set(SettingsIndex.search(query).map(\.destination)) }

    @Test func findsSettingsInsideSections() {
        // These used to find nothing: only section names were searched.
        // How marks look is on the Style tab; what's marked (with which counts) on the Compare tab.
        #expect(sections("underline").contains(.wordLook))
        #expect(sections("underline").contains(.uniqueLook))
        #expect(sections("opacity").contains(.wordLook))
        #expect(sections("twice").contains(.rareWords))
        #expect(SettingsDestination.wordLook.tab == .style && SettingsDestination.rareWords.tab == .compare)
        #expect(sections("softness") == [.pageDesign])
        #expect(sections("strong's") == [.sameWord])
        // How words are matched is with what's compared, not with how it looks.
        #expect(SettingsDestination.sameWord.tab == .compare)
        #expect(SettingsIndex.search("Match words").first?.destination == .sameWord)
        // Earlier names still find the renamed setting.
        #expect(sections("compare").contains(.sameWord))
        #expect(SettingsIndex.search("same word").first?.destination == .sameWord)
        #expect(sections("shortest shared") == [.phrases])
        #expect(sections("title page") == [.format])
        #expect(sections("psalm") == [.verseLabels])
    }

    @Test func everyWordMustMatchInAnyOrder() {
        let results = SettingsIndex.search("clickable cross")
        #expect(results.first?.title == "Make cross-references clickable")
        #expect(SettingsIndex.search("outline zebra").isEmpty)
        #expect(SettingsIndex.search("   ").isEmpty)
    }

    @Test func settingsNamedByTheQueryComeFirst() {
        // "Font" is a setting's own name; "Text size" only lists font among its keywords.
        #expect(SettingsIndex.search("font").first?.title == "Font")
        #expect(SettingsIndex.search("OUTLINE").first?.title == "Text outline")
    }

    @Test func entriesAreUnique() {
        let ids = SettingsIndex.entries.map(\.id)
        #expect(Set(ids).count == ids.count)
    }
}
