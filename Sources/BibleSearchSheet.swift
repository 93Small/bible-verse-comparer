import SwiftUI

/// Verses → Search the Bible… (⇧⌘F): finds verses anywhere in the Bible by their words and adds the
/// chosen ones (or all of them) to the verse list.
struct BibleSearchSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppModel.Key.section("searchMatch")) private var match = BibleSearch.Match.allWords
    @AppStorage(AppModel.Key.section("searchWordForms")) private var wordForms = false
    @State private var query = ""
    @State private var scope = BibleSearch.Scope.wholeBible
    @State private var search: BibleSearch?
    @State private var result = BibleSearch.Result.empty
    @State private var selection = Set<String>()
    @State private var searching = false
    @State private var listed = Set<String>()
    @FocusState private var searchFocused: Bool
    @FocusState private var resultsFocused: Bool
    /// Set once the index has been asked for, so a missing Bible isn't shown as still preparing.
    @State private var prepared = false

    /// What a search depends on; a change searches again.
    private struct Request: Equatable { let query: String, match: BibleSearch.Match, scope: BibleSearch.Scope, wordForms: Bool, ready: Bool }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Search the Bible").font(.headline)
            TextField("Words or a phrase — e.g. living water", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($searchFocused)
                .onKeyPress(.downArrow) {
                    guard let first = result.hits.first else { return .ignored }
                    resultsFocused = true
                    selection = [first.id]
                    return .handled
                }
                .help("Case and punctuation are ignored. End a word with * to match every word starting that way: lov* finds love, loved, loveth….")
            HStack {
                Picker("Match", selection: $match) {
                    ForEach(BibleSearch.Match.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Toggle("Word forms", isOn: $wordForms)
                    .help("Match every form of each word: love also finds loved, loveth and loving; speak also finds spake and spoken.")
                Spacer()
                Picker("In", selection: $scope) {
                    Text("Whole Bible").tag(BibleSearch.Scope.wholeBible)
                    Text("Old Testament").tag(BibleSearch.Scope.oldTestament)
                    Text("New Testament").tag(BibleSearch.Scope.newTestament)
                    Divider()
                    ForEach(search?.books ?? [], id: \.key) { book in
                        Text(book.name).tag(BibleSearch.Scope.book(book.key))
                    }
                }
                .fixedSize()
            }
            HStack {
                Text(summary)
                Spacer()
                Text("\(selection.count) selected").monospacedDigit()
            }
            .font(.caption).foregroundStyle(.secondary)
            List(result.hits, selection: $selection) { hit in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(hit.verse.reference).bold()
                        if listed.contains(hit.id) {
                            Label("In study", systemImage: "checkmark.circle").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Text(Self.highlighted(hit)).lineLimit(3)
                }
                .padding(.vertical, 2)
            }
            .focused($resultsFocused)
            .contextMenu(forSelectionType: String.self, menu: { _ in }, primaryAction: { add($0) })
            .overlay {
                if search == nil {
                    if prepared { Text("The Bible hasn’t loaded yet.").foregroundStyle(.secondary) } else { ProgressView("Preparing the search…") }
                }
            }
            HStack {
                Button("Select All") { selection = Set(result.hits.map(\.id)) }
                    .disabled(result.hits.isEmpty || searching)
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add All Shown (\(result.hits.count))") {
                    add(Set(result.hits.map(\.id)))
                }
                .disabled(searching || result.hits.allSatisfy { listed.contains($0.id) })
                Button("Add Selected") { add(selection) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(searching || selection.isSubset(of: listed))
            }
        }
        .padding()
        .frame(minWidth: 600, idealWidth: 700, maxWidth: .infinity, minHeight: 400, idealHeight: 580, maxHeight: .infinity)
        .onAppear {
            searchFocused = true
            listed = Set(model.bible?.select(model.input).verses.map(\.reference) ?? [])
            query = model.bibleSearchQuery
            model.bibleSearchQuery = ""
        }
        .task { search = await model.bibleSearch(); prepared = true }
        .task(id: Request(query: query, match: match, scope: scope, wordForms: wordForms, ready: search != nil)) { await run() }
    }

    private var summary: String {
        if query.trimmingCharacters(in: .whitespaces).isEmpty { return "Type words to find the verses that use them." }
        if searching && result.total == 0 { return "Searching…" }
        switch result.total {
        case 0: return "No verses found."
        case 1: return "1 verse"
        case let total where total > result.hits.count:
            return "\(total.formatted()) verses — showing the first \(result.hits.count.formatted()). Narrow the search to see the rest."
        case let total: return "\(total.formatted()) verses"
        }
    }

    /// Searches a moment after typing stops, off the main thread.
    private func run() async {
        guard let search else { return }
        let query = query, match = match, scope = scope, wordForms = wordForms
        searching = true
        try? await Task.sleep(for: .milliseconds(200))
        guard !Task.isCancelled else { return }
        let found = await Task.detached(priority: .userInitiated) { search.search(query, match: match, scope: scope, wordForms: wordForms) }.value
        guard !Task.isCancelled else { return }
        searching = false
        result = found
        selection = selection.intersection(found.hits.map(\.id))
    }

    private func add(_ ids: Set<String>) {
        guard !searching, !ids.isEmpty else { return }
        let verses = result.hits.filter { ids.contains($0.id) }.map(\.verse)
        guard !verses.isEmpty else { return }
        model.addToList(verses)
        dismiss()
    }

    /// The verse's text with the matching words in bold and the accent color.
    static func highlighted(_ hit: BibleSearch.Hit) -> AttributedString {
        let text = hit.verse.text
        var attributed = AttributedString(text)
        for range in hit.matched {
            guard let stringRange = Range(range, in: text),
                  let lower = AttributedString.Index(stringRange.lowerBound, within: attributed),
                  let upper = AttributedString.Index(stringRange.upperBound, within: attributed) else { continue }
            attributed[lower..<upper].font = .body.bold()
            attributed[lower..<upper].foregroundColor = .accentColor
        }
        return attributed
    }
}
