import SwiftUI

/// Help → Bible Verse Comparer Help (⌘?): how to use the app, in one scrolling window, with the topics
/// listed down the side.
struct HelpView: View {
    private struct Topic: Identifiable {
        let title: String, symbol: String
        let paragraphs: [String]
        var id: String { title }
    }

    private static let topics: [Topic] = [
        Topic(title: "Getting started", symbol: "sparkles", paragraphs: [
            "Type or paste Bible references into the verse list on the left, one per line, then choose Compare Verses (⌘↩). The middle of the window shows the verses, marked by how their words compare.",
            "To see it work at once, choose an example from Verses → Examples. Edit → Undo puts your own list back.",
        ]),
        Topic(title: "Writing verse lists", symbol: "list.bullet", paragraphs: [
            "Each line can hold one verse (John 3:16), a range (John 3:16–18), a range across chapters (John 3:36–4:2) or a whole chapter (Ps 23). Put several on one line with “;”. Bullets and numbering at the start of a line are ignored.",
            "Book names can be abbreviated (Jn, Rom, 1 Cor, II Kings, First John). Press Tab after part of a name to complete it; if several books fit, a list of them appears.",
            "Problems are listed under the verse list, by line. File → Open Verse List… (⌘O) and Save Verse List (⌘S) keep lists as text files, and you can drop text files onto the list.",
            "A moment after you stop typing, each line shows at its right end how many verses it selects (or that they're already listed), or in red why it can't be read.",
        ]),
        Topic(title: "What the marking means", symbol: "paintpalette", paragraphs: [
            "Word frequency: words used once, twice or three times in the whole list are colored (blue, green, red by default). Words used four or more times stay black.",
            "Opening and closing words: the words at the start and end of each verse that no other verse in the list shares are underlined, with a “/” where they end or begin. They tell verses that start or end alike apart.",
            "Cross-references: after a word used two or three times, the other verses it's in are listed in small gray type, like [Psalm 8:1]. Click one to go there, and ⌘[ to come back. To keep the verses easier to read, the ⋯ button next to “Show cross-references” can gather them at the end of each verse instead.",
            "The key above the preview always shows what the current colors and styles mean.",
        ]),
        Topic(title: "Studying a word", symbol: "text.magnifyingglass", paragraphs: [
            "Click any word in the preview to see how many times the list uses it and which verses it's in. Click a verse to go to it, or Find in Preview to step through the word (⌘G for the next). Esc closes the bar.",
            "Find in Preview (⌘F) searches the preview's text, and Go to Verse (⌘L) jumps to any compared verse.",
        ]),
        Topic(title: "Shared phrases", symbol: "text.quote", paragraphs: [
            "Turn on Shared phrases in the Marking settings to find the longest runs of words that verses have in common, highlighted by how many times they occur (twice to four times). Raise Shortest phrase to see only longer passages.",
            "Words and phrases can be marked at the same time. Where they want the same color or underline, Marking priority decides which shows.",
        ]),
        Topic(title: "Marking styles and undo", symbol: "wand.and.stars", paragraphs: [
            "The Style menu at the top of the Marking settings switches the whole marking at once: Standard, Easy reading (no references or dividers), other verses at the end of each verse, Highlighter, or Black and white with count numbers for printing.",
            "Save Current Marking as a Style… keeps your own settings under a name, to use again from the same menu.",
            "Every settings change can be undone with Edit → Undo (⌘Z), including choosing a style and Reset All Settings.",
        ]),
        Topic(title: "Flash cards and the word index", symbol: "rectangle.on.rectangle.angled", paragraphs: [
            "Choose Flash cards at the top of the window to make cards: one per verse, or one per rare word or shared phrase. Make them as a PDF to print and cut, or as an Anki deck to study on a computer or phone. The Export settings choose what goes on each side.",
            "Word index lists every word (or every shared phrase) of the list with its count and where it occurs, as a page or a spreadsheet (CSV). The bar above it narrows the index to entries containing what you type (exports too), and in the HTML and RTF previews its letters jump to each section and a click on a reference shows that verse.",
        ]),
        Topic(title: "Printing and exporting", symbol: "printer", paragraphs: [
            "File → Print… (⌘P) prints what's shown, laid out as its PDF. In the print dialog, the PDF menu also saves it as a PDF or opens it in Preview.",
            "Export (⌘E) saves the preview as HTML, PDF, RTF, an Anki deck or CSV, depending on what's shown. Choose the format in the toolbar.",
            "Turn on “Title page with a key” in the Export settings to start with a page of its own: your title, the verses covered, and a key to what every color, underline and reference means. Flash cards get a title card instead, with the key on its back.",
        ]),
        Topic(title: "Keyboard shortcuts", symbol: "keyboard", paragraphs: [
            "⌘↩ Compare · ⌘P Print · ⌘E Export · ⌘O Open verse list · ⌘S Save verse list",
            "⌘F Find · ⌘G / ⇧⌘G Next / previous match · ⌘L Go to verse · ⌘[ Back",
            "⌘1 – ⌘3 Settings tabs · ⌃⌘I Show or hide settings · ⌥⌘1 – ⌥⌘3 Verses, flash cards, word index · ⌃⌘1 – ⌃⌘4 Formats",
            "⌘= / ⌘- Zoom the preview · ⌘0 Actual size · ⌘Z / ⇧⌘Z Undo / redo settings",
        ]),
    ]

    @State private var selection: String? = HelpView.topics.first?.id

    var body: some View {
        NavigationSplitView {
            List(Self.topics, selection: $selection) { topic in
                Label(topic.title, systemImage: topic.symbol).tag(topic.id)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220)
        } detail: {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        ForEach(Self.topics) { topic in
                            VStack(alignment: .leading, spacing: 10) {
                                Label(topic.title, systemImage: topic.symbol).font(.title2.bold())
                                ForEach(topic.paragraphs, id: \.self) { paragraph in
                                    Text(paragraph).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .id(topic.id)
                        }
                    }
                    .textSelection(.enabled)
                    .frame(maxWidth: 620, alignment: .leading)
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: selection) { if let selection { withAnimation { proxy.scrollTo(selection, anchor: .top) } } }
            }
        }
        .frame(minWidth: 640, minHeight: 420)
    }
}
