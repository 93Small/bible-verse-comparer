import Testing
@testable import Bible_Verse_Comparer

@Suite("Settings search")
struct SettingsSearchTests {
    private func sections(_ query: String) -> Set<SettingsDestination> { Set(SettingsIndex.search(query).map(\.destination)) }

    @Test func findsSettingsInsideSections() {
        // These used to find nothing: only section names were searched.
        #expect(sections("underline").contains(.rareWords))
        #expect(sections("underline").contains(.uniqueWords))
        #expect(sections("opacity").contains(.rareWords))
        #expect(sections("softness") == [.pageDesign])
        #expect(sections("strong's") == [.sameWord])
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
