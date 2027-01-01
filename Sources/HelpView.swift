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
            "Choose Help → Take a Tour for a walkthrough. Enter references on the left, one per line. The preview updates automatically unless you switch off Compare Automatically, in which case press ⌘↩. Click a word or choose Verses → Study a Word… (⌃⌘W). Enter a verse reference to study a specific occurrence. Open Key and select a sample to adjust its settings.",
            "To see it work at once, choose an example from Verses → Examples. Edit → Undo puts your own list back.",
            "After comparing, click the book in the toolbar or press ⌘R for Reading Mode. The preview fills the window. Use the magnifiers to zoom, or click the percentage to reset. Press ⌘R again to restore the panels. Reading Mode and zoom leave your exports unchanged.",
        ]),
        Topic(title: "How to…", symbol: "checklist", paragraphs: [
            "Print flash cards: choose Output → Quick Setup → Memorize, then Export (⌘E). Print one card first to check your printer's duplex direction.",
            "Make an Anki deck: choose Output → Quick Setup → Anki deck, set the Deck name, then Export.",
            "Print a black-and-white sheet: choose Output → Quick Setup → Print. Counts show as small numbers and shared phrases in square brackets. Then File → Print (⌘P).",
            "Make images for slides or social media: choose PNG or SVG in the toolbar's format menu. Pages are saved transparent; set Page design → Background to Image to put a picture behind the text.",
            "Make a word index: choose Word index in the toolbar. Index entries (Output settings) switches between words, shared phrases and word lists.",
            "Highlight your own words: on the Compare tab, under Word lists, switch on a built-in list or import a text file with one word or phrase per line.",
            "Go back to a standard look: choose one from the Preset menu at the top of the Style settings. A changed marking shows which preset it started from.",
        ]),
        Topic(title: "Writing verse lists", symbol: "list.bullet", paragraphs: [
            "Each line can hold one verse (John 3:16), a range (John 3:16–18), a range across chapters (John 3:36–4:2), a whole chapter (Ps 23), a whole book (Genesis), a range across books (Matthew–John, Isaiah 40–Malachi 4) or a testament or the whole Bible (Old Testament or OT, New Testament or NT, Bible). Verses → Whole Books puts the whole Bible, a testament or a group of books in the list in one click. Put several on one line with “;”.",
            "The whole Bible compares in about a second counting words, and in about ten seconds finding shared phrases; the preview shows the first verses while the rest are prepared. A PDF of the whole Bible takes longest to make, so HTML or RTF is quicker for looking through it. Bullets and numbering at the start of a line are ignored.",
            "Book names can be abbreviated (Jn, Rom, 1 Cor, II Kings, First John). Press Tab after part of a name to complete it; if several books fit, a list of them appears.",
            "Click a problem below the verse list to select the line that needs correcting. File → Save Verse List saves just the references as text. You can drop text files onto the list.",
            "File → Save Study (⌘S) saves a .vstudy file with references, translation, marking, layout, flash cards, export settings, backgrounds, all current word lists and notes for the listed verses. Save Study As… (⇧⌘S) makes a copy. Save changes before switching files or quitting.",
            "Open a study or text list with ⌘O. An opened study has its own notes and word lists. Opening a text list brings back your personal notes and lists. Custom fonts must be installed separately. For a custom Bible, choose its folder before opening the study.",
            "A moment after you stop typing, each line shows at its right end how many verses it selects (or that they're already listed), or in red why it can't be read.",
        ]),
        Topic(title: "Finding verses", symbol: "magnifyingglass", paragraphs: [
            "Choose + → Search the Bible… (⇧⌘F) to find all your words, an exact phrase or any one word. End a word with * to match words starting that way (lov* finds love, loved, loveth), or turn on Word forms. Limit the search to a testament or book. Select results and press Return to add them, or choose Add All Shown to add every displayed result.",
            "Verses → Related Verses… (⇧⌘R) lists cross-references for the verses in your list from the Treasury of Scripture Knowledge, a classic reference book that, for each verse, points to other verses on the same words and subjects. Each one says which of your verses links to it, and through which word (Linked from “loved” in John 3:16). A verse that several of your verses link to comes first.",
            "Verses already in the list are skipped, verses in a row become one range, and Edit → Undo takes added verses off again.",
        ]),
        Topic(title: "Verse notes", symbol: "note.text", paragraphs: [
            "Verses → Verse Notes… (⌥⌘N), or Verse Options → Verse Notes… above the verse list, gives each verse of the list a note. It shows in gray italics under the verse in HTML, RTF and PDF, and on the back of the verse’s flash cards.",
            "Notes are kept by reference, so a note on John 3:16 shows up in any list with John 3:16, in any translation. Reset All Settings keeps them. To leave them out of an export without losing them, turn off Show verse notes under References & Numbering.",
        ]),
        Topic(title: "Translations and the same word", symbol: "character.book.closed", paragraphs: [
            "Verses → Translation, or the Bible menu at the bottom of the verse list, switches between the King James Version, the American Standard Version (1901), Young’s Literal Translation (1898) and the Berean Standard Bible, all public domain. The list is compared again in the new translation.",
            "Match words, at the top of the Compare settings (for a word index, also on the Output tab by Index entries), decides what counts as one word: the exact spelling, every form of it (love, loved, loveth and loving are one word, and so are the words made from it: judge and judgment, baptize and Baptist, holy and holiness, great and greater, seven and seventh), or with the KJV the Hebrew or Greek word it translates, by Strong’s number. In John 21:15–17, “lovest” is two different Greek words; in 1 Corinthians 13 and 1 John 4, “charity” and “love” are one. Clicking a word shows its Hebrew or Greek word and Strong’s definition, and the word index names it: love, charity (G26 ἀγάπη agápē).",
        ]),
        Topic(title: "What the marking means", symbol: "paintpalette", paragraphs: [
            "The settings have three tabs. Compare chooses what counts as the same word and what's marked: Match words (exact spelling, word forms or Strong's), Word frequency and Shared phrases (with which counts, whether to show cross-references and the shortest shared phrase), Unique verse sections, and word lists. Style sets how it looks: the Preset menu, colors, then each marking's colors, B I U and markers. Output sets the format, labels, flash cards, word index and page.",
            "Word frequency: words used once, twice or three times in the whole list are colored (blue, green, red by default). Words used four or more times stay black.",
            "Opening and closing words: the words at the start and end of each verse that no other verse in the list shares are underlined, with a “/” where they end or begin. They tell verses that start or end alike apart.",
            "Cross-references: after a word used two or three times, the other verses it's in are listed in small gray type, like [Psalm 8:1]. Click one to go there, and ⌘[ to come back. To keep the verses easier to read, the ⋯ button next to “Show cross-references” can gather them at the end of each verse instead.",
            "The key above the preview always shows what the current colors and styles mean. Its Words, Phrases, Unique and Lists switches turn each kind of marking on or off while you watch the preview.",
        ]),
        Topic(title: "Studying a word", symbol: "text.magnifyingglass", paragraphs: [
            "Click any word in the preview to see how many times the list uses it and which verses it's in. Click a verse to go to it, or Find in Preview to step through the word (⌘G for the next). Esc closes the bar.",
            "Find in Preview (⌘F) searches the preview's text, and View → Go to Verse (⌘L) jumps to any compared verse; View → Back (⌘[) returns.",
        ]),
        Topic(title: "Shared phrases", symbol: "text.quote", paragraphs: [
            "Turn on Shared phrases in the Compare settings to find the longest runs of words that verses have in common, marked by how many times they occur (twice to four times). By default each is in square brackets with its occurrence number at both ends; tick a count's color checkbox to highlight it too. Raise Shortest phrase to see only longer passages.",
            "Phrases follow the Compare: setting: with Word forms, “he loved the world” and “he loveth the world” are one phrase; with Strong’s numbers (KJV), so are “faith and love” and “faith and charity”.",
            "Words and phrases can be marked at the same time. Where they want the same color or underline, Marking priority decides which shows; where both have a count marker, both show, the higher priority first.",
        ]),
        Topic(title: "Markers, presets and undo", symbol: "wand.and.stars", paragraphs: [
            "In Style, Occurrence markers under Word frequency or Shared phrases number each word or phrase by its count (on by default for shared phrases). Choose Numbers or Letters, raised or lowered. A means once, B twice, C three times and D four times.",
            "Each count also has a markers button, [], after B I U: bookends such as [ and ] around those words or phrases, and your own superscript or subscript after them. Phrase bookends surround the whole phrase. They show with or without occurrence markers.",
            "A word can be in several shared phrases: “God so loved the world” and “loved the world, that he gave his” overlap, and “loved the world” may be in more verses than either. With Show overlapping phrases on (Compare tab, under Shared phrases), each one gets its own bookends and occurrence number: For [God so [[loved the world]³]², that he gave his]² … Number both ends of each phrase (Style tab, with the phrase occurrence markers; on by default) puts the number at the start too, ²[ … ]², so the ends can be matched. The colors always follow each word's longest phrase. Off, only the longest phrase gets bookends and a number.",
            "The Preset menu at the top of the Style settings switches the whole marking at once: Standard, Easy reading (no references or dividers), other verses at the end of each verse, Highlighter, or Print (black and white, with count numbers, and shared phrases in square brackets). The Print option in Quick Setup uses the same preset. A changed marking shows which preset it started from and what changed.",
            "High Contrast uses black text, count numbers, bold and underlining. Minimal Markings highlights words used twice. Memorization emphasizes the distinctive opening and closing words of each verse.",
            "Save Current Marking as a Preset… keeps your own settings under a name, to use again from the same menu.",
            "Every settings change can be undone with Edit → Undo (⌘Z), including choosing a preset and Reset All Settings.",
        ]),
        Topic(title: "Word lists", symbol: "list.bullet.rectangle", paragraphs: [
            "Word lists (on the Compare tab) highlight your own words and phrases, each list in its own color. Switch on a built-in list (Place Names, Names of People, Animals…), or import text files with one word or phrase per line.",
            "An entry of several words is a phrase. It matches when its words come in a row in a verse, ignoring capitals and punctuation, so “grace and peace” finds “Grace, and peace”. Commas, semicolons and tabs separate entries, so leave them out of a phrase. Phrases are highlighted whole, listed in the word-list index and get their own Word lists flash cards.",
            "A list that's on is also in the word index and Word lists flash cards. To only style a list's words in the verses, leaving it out of both, choose Style Only in its ⋯ menu. With several lists, the index lists all their words as one A–Z index, titled with their names together (“Faith words and Place Names Index”).",
            "On the Compare tab, each list's switch turns the whole list on or off, and [ref] adds the other verses each of its words or phrases is in, placed like the counts' cross-references. On the Style tab, each list that's on has a color checkbox, like a count's: unchecked, the list still marks its words with the buttons beside it, uncolored. Color: Text colors the words themselves (a pale color is darkened to read on white); Background highlights them.",
            "On the Style tab each list's row works like a count's row: B I U bold, italicize or underline its words (the underline is dotted, to tell it from the counts' underlines). The markers button, [], adds bookends around each match and your own superscript or subscript after it. ¹²³ adds how many times each word or phrase occurs in the verses, in the occurrence markers' style (numbers or letters). Color: Text or Background sets whether its color is the text or a highlight. All of these show with colors off too.",
            "To change a list's words, open its ⋯ menu and choose Edit Words & Phrases….",
            "Where the context changes what a word means, set it verse by verse: click the word in the preview. If a list marks it there (“bear” in “bear fruit” with the Animals list on), choose Unmark in This Verse. If no list marks it, choose Mark as List Word Here and a list, to mark it as that list's in that verse only. The word index and Word lists flash cards count it the same way. These marks are kept by verse, like notes, and survive Reset All Settings; the Word lists settings list them, with Clear to drop them all, and Edit → Undo takes back the last.",
            "A list marks only the spellings it lists, unless you turn on Match Word Forms in its ⋯ menu (or its editor). Then “love” also marks loved, loveth and loving, and a listed phrase matches its words in any form. The list's occurrence numbers, references, word index and flash cards count the forms together. It's set for each list, so a list of names can stay exact.",
        ]),
        Topic(title: "Flash cards and the word index", symbol: "rectangle.on.rectangle.angled", paragraphs: [
            "Choose Flash cards at the top of the window to make cards: one per verse, or one per rare word, shared phrase or word-list word. Make them as a PDF to print and cut, or as an Anki deck to study on a computer or phone. The Output settings choose what goes on each side.",
            "Word index lists every word (or every shared phrase, or the words of the chosen word lists that are in the verses) of the list with its count and where it occurs, as a page or a spreadsheet (CSV). The bar above it narrows the index to entries containing what you type (exports too), and in the HTML and RTF previews its letters jump to each section and a click on a reference shows that verse.",
        ]),
        Topic(title: "Printing and exporting", symbol: "printer", paragraphs: [
            "File → Print… (⌘P) prints what's shown, laid out as its PDF. In the print dialog, the PDF menu also saves it as a PDF or opens it in Preview.",
            "After an export finishes, click Show in Finder to select the file or image folder. You can also choose File → Show Last Export in Finder until you close the window.",
            "Export (⌘E) saves the preview as HTML, PDF, RTF, an Anki deck, CSV, PNG or SVG, depending on what's shown. Choose the format from the menu in the toolbar, or choose Quick Setup in Output. PNG and SVG save each page or card side as an image with a transparent background, in a folder (Page design → Background → Image adds a background image instead), for GIMP, Photoshop, Canva and other image tools. SVG draws the letters as shapes, so they stay sharp at any size.",
            "Turn on “Title page with a key” in the Output settings to start with a page of its own: your title, the verses covered, and a key to what every color, underline and reference means. Flash cards get a title card instead, with the key on its back.",
        ]),
        Topic(title: "Keyboard shortcuts", symbol: "keyboard", paragraphs: [
            "⇧⌘F Search the Bible · ⇧⌘R Related verses · ⌥⌘N Verse notes",
            "⌘↩ Compare · ⌘P Print · ⌘E Export · ⌘O Open study or verse list · ⌘S Save study · ⇧⌘S Save study as · ⇧⌘O Choose Bible folder",
            "⌘F Find · ⌘G / ⇧⌘G Next / previous match · ⌘L Go to verse · ⌘[ Back",
            "⌘1 – ⌘3 Settings tabs · ⌃⌘I Show or hide settings · ⌥⌘1 – ⌥⌘3 Verses, flash cards, word index · ⌃⌘1 and up Formats, in menu order",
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
