import SwiftUI

/// Verses → Related Verses… (⇧⌘R): the verses the Treasury of Scripture Knowledge gives for the words
/// of the verses in the list, to add the chosen ones (or all of them) to it.
struct RelatedVersesSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var suggestions: [TreasuryOfScripture.Suggestion]?
    @State private var filter = ""
    @AppStorage(AppModel.Key.section("relatedMinimum")) private var minimum = 1
    @State private var selection = Set<String>()

    private var shown: [TreasuryOfScripture.Suggestion] {
        let filter = filter.trimmingCharacters(in: .whitespaces)
        return (suggestions ?? []).filter { suggestion in
            suggestion.sources.count >= minimum
                && (filter.isEmpty || suggestion.reference.localizedStandardContains(filter) || suggestion.reason.localizedStandardContains(filter)
                    || suggestion.verses.contains { $0.text.localizedStandardContains(filter) })
        }
    }

    var body: some View {
        let shown = self.shown
        VStack(alignment: .leading, spacing: 10) {
            Text("Related Verses").font(.headline)
            Text("Verses that the *Treasury of Scripture Knowledge*, a classic cross-reference book, gives for the words of the verses in your list. Those linked from the most of your verses come first.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("Filter by reference, word or text", text: $filter)
                    .textFieldStyle(.roundedBorder)
                Picker("Show", selection: $minimum) {
                    Text("All").tag(1)
                    Text("Linked from 2+ of your verses").tag(2)
                    Text("Linked from 3+ of your verses").tag(3)
                }
                .fixedSize()
            }
            Text(summary(shown: shown)).font(.caption).foregroundStyle(.secondary)
            List(shown, selection: $selection) { suggestion in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(suggestion.reference).bold()
                        Text(suggestion.reason).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Text(suggestion.verses.map(\.text).joined(separator: " ")).lineLimit(2)
                }
                .padding(.vertical, 2)
            }
            .contextMenu(forSelectionType: String.self, menu: { _ in }, primaryAction: { add($0, from: shown) })
            .overlay {
                if suggestions == nil { ProgressView("Finding related verses…") }
            }
            HStack {
                Button("Select All") { selection = Set(shown.map(\.id)) }
                    .disabled(shown.isEmpty)
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(addTitle(shown: shown)) { add(selection, from: shown) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(shown.isEmpty)
                    .help("Add the selected verses, or all the verses listed when none are selected, to the end of the verse list. Edit → Undo takes them off again.")
            }
        }
        .padding()
        .frame(width: 640, height: 600)
        .task { suggestions = await model.relatedVerses() }
    }

    private func summary(shown: [TreasuryOfScripture.Suggestion]) -> String {
        guard let suggestions else { return " " }
        if suggestions.isEmpty { return model.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "The verse list is empty." : "The Treasury gives no other verses for these." }
        let count = shown.count
        return count == suggestions.count ? "\(count.formatted()) related \(count == 1 ? "reference" : "references")"
            : "\(count.formatted()) of \(suggestions.count.formatted()) related references"
    }

    private func addTitle(shown: [TreasuryOfScripture.Suggestion]) -> String {
        let count = selection.isEmpty ? shown.count : selection.count
        let noun = count == 1 ? "Reference" : "References"
        return selection.isEmpty && count > 1 ? "Add All \(count.formatted()) \(noun)" : "Add \(count.formatted()) \(noun)"
    }

    private func add(_ ids: Set<String>, from shown: [TreasuryOfScripture.Suggestion]) {
        let chosen = ids.isEmpty ? shown : shown.filter { ids.contains($0.id) }
        guard !chosen.isEmpty else { return }
        model.addToList(chosen.flatMap(\.verses))
        dismiss()
    }
}
