import SwiftUI

/// Verses → Verse Notes… (⌥⌘N): a short note for each verse of the list, shown under the verse in the
/// exports and on the backs of its flash cards. Notes are kept by reference, so one follows its verse
/// into other lists and translations.
struct NotesSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var verses = [Verse]()
    @State private var drafts = [String: String]()
    @State private var include = true
    @State private var filter = ""

    private var shown: [Verse] {
        let filter = filter.trimmingCharacters(in: .whitespaces)
        guard !filter.isEmpty else { return verses }
        return verses.filter {
            $0.reference.localizedStandardContains(filter) || $0.text.localizedStandardContains(filter)
                || (drafts[$0.reference] ?? "").localizedStandardContains(filter)
        }
    }

    /// Notes kept for verses that aren't in this list.
    private var elsewhere: Int {
        let here = Set(verses.map(\.reference))
        return drafts.filter { !here.contains($0.key) && !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Verse Notes").font(.headline)
            Text("A note shows in gray under its verse in HTML, RTF and PDF exports, and on the back of the verse's flash cards. Study files include only notes for the listed verses. Notes in an opened study are separate from your personal notes.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if verses.count > 8 {
                TextField("Filter by reference, verse or note", text: $filter)
                    .textFieldStyle(.roundedBorder)
            }
            List(shown, id: \.reference) { verse in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(verse.reference).bold()
                        Text(verse.text).foregroundStyle(.secondary).lineLimit(1)
                    }
                    TextField("Note", text: binding(for: verse.reference), axis: .vertical)
                        .lineLimit(1...6)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Note for \(verse.reference)")
                }
                .padding(.vertical, 3)
            }
            .overlay {
                if verses.isEmpty {
                    ContentUnavailableView("No Verses", systemImage: "note.text", description: Text("Add verses to the list to write notes for them."))
                } else if shown.isEmpty {
                    ContentUnavailableView.search(text: filter)
                }
            }
            HStack {
                Toggle("Show notes in exports", isOn: $include)
                    .help("Off keeps the notes but leaves them out of the exports and previews.")
                if elsewhere > 0 {
                    Text("Also kept: notes for \(elsewhere) \(elsewhere == 1 ? "verse" : "verses") not in this list.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    model.setNotes(drafts, include: include)
                    dismiss()
                }
                .keyboardShortcut(.return, modifiers: .command)
                .help("Save the notes (⌘Return)")
            }
        }
        .padding()
        .frame(minWidth: 560, idealWidth: 620, minHeight: 420, idealHeight: 540)
        .onAppear {
            verses = model.listVerses()
            drafts = model.options.verseNotes
            include = model.options.includeNotes
        }
    }

    private func binding(for reference: String) -> Binding<String> {
        Binding(get: { drafts[reference] ?? "" }, set: { drafts[reference] = $0 })
    }
}
