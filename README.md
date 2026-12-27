# Bible Verse Comparer — native Swift macOS edition

A Mac app that compares Bible verses (the King James Version, American Standard Version, Young's Literal Translation and Berean Standard Bible are built in): it marks the words and phrases the verses share and what sets each verse apart, and exports them as HTML, PDF or RTF, flash cards (PDF or an Anki deck), a word index, or PNG and SVG images. It works entirely offline. It needs macOS 14 or later, on Apple Silicon or Intel Macs. Importing its Anki decks into Anki itself hasn't been verified.

## Download

1. Download **Bible-Verse-Comparer-1.3.zip** from the [latest release](https://github.com/93Small/bible-verse-comparer/releases/latest) and double-click it to unzip.
2. Drag **Bible Verse Comparer** into your **Applications** folder.
3. Open it. The first time, macOS says it can't verify the app, because it isn't signed with a paid Apple developer certificate. Click **Done** (not Move to Trash), then open **System Settings → Privacy & Security**, scroll down to the message about Bible Verse Comparer and click **Open Anyway**, then confirm. You only do this once; after that it opens normally.

The app is sandboxed and never connects to the internet: it only reads the Bible text it comes with, and files you choose.

## How to…

**Compare verses.** Type references in the verse list on the left, one per line (`John 3:16`, `Ps 23`, `1 Cor 13:4-7`), or compare whole books, a testament or the whole Bible (`Genesis`, `Matthew–John`, `Bible`, or **Verses → Whole Books**). The preview marks what each verse shares with the others and what sets it apart. To find verses by their words, use **Verses → Search the Bible…** (⇧⌘F).

**Make printable flash cards.** Click **Memorize** (or **Memorize ¹²³** for count numbers instead of colors) under **Start from** at the top of the Output tab, then **Export…** (⌘E). Each card is a front page and a back page; print at actual size and test one card first to check your printer's duplex direction.

**Make an Anki deck.** Click **Anki deck** under Start from, set the **Deck name**, then **Export…**. Import the `.apkg` file into Anki.

**Print a black-and-white quiz sheet.** Click **Print** under Start from. Counts show as small numbers and shared phrases in square brackets instead of colors. Then **File → Print…** (⌘P) or export the PDF.

**Make images for slides or social media.** Choose **PNG** or **SVG** from the format menu in the toolbar. Pages are saved as a folder of images, transparent by default; under **Page design → Background**, choose **Image** to put a picture behind the text. Turn on **Show advanced settings** for a text outline that keeps words readable on busy pictures.

**Make a word or phrase index.** Choose **Word index** in the toolbar. On the Output tab, **Index entries** switches between words, shared phrases and word lists. Export as HTML, PDF, RTF, CSV (for Excel or Numbers), PNG or SVG.

**Highlight your own words.** On the **Compare** tab, under **Word lists**, switch on a built-in list (Place Names, Names of People, Animals…) or click **Import Lists…** to load a text file with one word or phrase per line.

**Change how words are marked.** Choose what's marked on the **Compare** tab (Word frequency, Shared phrases, Unique verse sections, word lists). Then pick a look from the **Preset** menu at the top of the **Style** tab (Standard, Easy reading, Highlighter, Print…) and adjust each kind of marking below it. If you change a preset, the menu says which one you started from and what changed; choose it again to go back. **Save Current Marking as a Preset…** keeps your own.

**Save your work.** **File → Save Study** (⌘S) keeps the verse list, notes and all settings in one `.vstudy` file. **Save Verse List** keeps just the references, as text.

## Using the app

### The window

- One window with three parts: the **verse list** on the left, the **preview** in the middle and the **settings** on the right. Show or hide either side with its toolbar button or the View menu (Show/Hide Settings ⌃⌘I); the app remembers which are shown.
- **View → Zoom In / Zoom Out / Actual Size** (⌘=, ⌘−, ⌘0) change the preview on screen only; exports keep their own text sizes.
- In a narrow window the settings, then the verse list, hide by themselves and come back when there's room.
- The window's subtitle names the list (its file name, the title page's title, or how many references it has) and what the comparison found, such as "2 references · 2 verses compared".
- **The key** above the preview explains the markings in use. Its switches (**Words**, **Phrases**, **Unique**, **Lists**) turn each kind of marking on or off while you watch; the Compare and Style tabs have the details. **The status bar** at the bottom appears while the app is working and for errors and notices.
- Closing the window keeps the app open; **Window → Bible Verse Comparer** brings it back.

### The verse list

- **Entering references.** One per line, or several on a line separated by `;`. Common abbreviations work: `Jn 3:16`, `Ps 23`, `Psalm 23`, `1 Cor 13`, `II Kings 2`, `First John 4`, `Song of Songs 2`, `Phil 4:13`. Whole books and spans of them work too: `Genesis`, `Matthew–John`, `Isaiah 40–Malachi 4`, `Old Testament` (`OT`), `New Testament` (`NT`) and `Bible` for all 66 books. The **?** button next to "Verses" lists every accepted form.
- **Checking as you type.** Each line shows what it selects at its right end ("4 verses", "already listed", "1 new of 3") or, in red, why it can't be read. An abbreviation shared by several books (such as `Jo`) lists the possibilities instead of guessing. Press **Tab** after part of a book name to complete it ("1 Jo" → 1 John).
- **Comparing.** **Compare automatically** (under **Options** below the list, or Verses → Compare Automatically) is on by default: the list is compared a moment after you stop typing. Turn it off to compare only when you click **Compare Verses** or press ⌘↩. While it's off, the preview keeps the last comparison, with a **Compare Now** button and **Restore Compared List** to undo your edits.
- **Dropping files.** Drop text files of references onto the list to insert their lines (⌘Z undoes it).
- **Only the first verses.** **Use first N verses** (under Options) compares just the first N verses, in your order. Turn on **Compare all verses but export only the first N** to count every verse but show and export only the first ones.
- **Saving.** **File → Save Study** (⌘S) keeps the list with its notes and settings. **Save Verse List** and **Save Verse List As…** write just the references to a text file. **File → Open Study or Verse List…** (⌘O) opens either. **File → Open Recent** remembers the last 8.
- The list you had open is compared again when the app starts. Before the first comparison, the preview shows Genesis 1:1 and John 1:1 as an example.

### Getting around

- **View → Go to Verse…** (⌘L) jumps to a compared verse (type a book or reference to narrow the list). For Anki decks it scrolls to that verse's card.
- Click a reference after a shared word (like [John 3:16]) to jump to that verse; **View → Back** (⌘[) returns.
- **Click a word** in the preview to see how often the list uses it and where.
- **Edit → Find in Preview…** (⌘F) finds text in the preview, ignoring case and accents (⌘G next, ⇧⌘G previous, Esc closes).
- **View → Compare / Style / Output Settings** (⌘1, ⌘2, ⌘3) switch the settings tab. The **Output** menu picks the contents (⌥⌘1–3) and the format (⌃⌘1 and up, in the order of the format menu).

### What gets marked

The **Compare** tab chooses what's marked. Each group has a switch in its title row, and any combination can be on.

- **Word frequency** (on by default) marks each word by how many times it occurs in the list: blue once, green twice, red three times. Words used four or more times stay unmarked. **Mark words used: Once / Twice / 3 times** chooses which counts are marked; an unchecked count is left plain (no color, style, markers or cross-references).
- **Shared phrases** finds the longest run of words each verse shares with another and marks it by how often it's shared. By default each phrase is in square brackets with its occurrence number at both ends, and has no color; its color checkboxes add peach (twice), teal (three times) or lavender (four times) highlights. **Mark phrases used: Twice / 3 times / 4 times** chooses which are marked. These colors are never used for word counts, so a phrase never looks like a repeated word. **Shortest shared phrase** (2–32 words, default 2) sets the shortest run that counts.
- **Unique verse sections** marks each verse's **Opening words** and **Closing words**: the shortest beginning and ending no other compared verse shares, worked out word by word, ignoring case and punctuation. Each side can be switched off separately; on the Style tab each has its own **B** *I* U, color and **Divider** ("/" by default, or any text up to 8 characters). **Same style as opening words** (on by default) styles the closing words like the opening ones.
- **Show cross-references** (in Word frequency and Shared phrases) lists the other compared verses that share the word or phrase, like [John 3:16]. Its ⋯ button (advanced) can put them at the end of each verse, add earlier (<) and later (>) marks, make them clickable, or leave out uncolored counts.
- **Word lists** are switched on and off here too (see below).
- **Compare:** (top of the Compare tab) decides what counts as one word: exact spelling, every **word form** (love, loved, loveth…), or, with the KJV, the **Strong's number** behind it.

### How words are marked

The **Style** tab sets how everything chosen on the Compare tab looks. A kind of marking that's off says so, with a pointer back to Compare. Each marked count (once, twice, three times; for phrases twice, three and four times) has a row:

- **Color.** A checkbox and color well. **Color: Text / Background** colors the words themselves or puts them on a highlighter color. Highlights have an **Opacity** slider (10–100%), or one per color with **Set each highlight's opacity separately**; PDFs use real transparency, so a background image shows through.
- **B** *I* U (shown with **Show advanced settings**, or whenever one is on). Word underlines are double and phrase underlines thick, so they differ from the single underline of opening and closing words.
- **Markers []**: bookends such as [ and ] around each word or phrase (phrase bookends surround the whole phrase), and your own superscript or subscript after it. They show with or without colors and occurrence markers.
- **Overlapping phrases**: a word can be in several shared phrases. With **Show overlapping phrases** on (Compare tab, under Shared phrases; on by default) each phrase gets its own bookends and occurrence number, longest opened first: `For [God so [[loved the world]³]², that he gave his]²`. **Number both ends of each phrase** (Style tab, with the phrase occurrence markers; on by default) puts the number at the start too: `²[God so ²[³[loved the world]³]², …]²`. Colors follow each word's longest phrase; with the switch off, only that phrase gets bookends and a number.

Below the rows:

- **Occurrence markers** add the count after each marked word or phrase as a number (¹ ² ³) or letter (A B C D), raised or lowered, so it can be read without color. HTML, RTF and PDF verses also get a one-line key.
- **Use colors** (top of the tab) turns every color off at once for black-and-white output; bold, italics, underlines, markers and references stay, and your colors come back when it's on again.
- **Marking priority** (advanced, at the bottom) ranks every kind of marking. Where two land on the same word, the higher one's text color, underline and references show; both count markers show, the higher one first; backgrounds blend with the higher on top; bold and italics combine. **Rank each count separately** gives each count its own row.
- **Presets.** The **Preset** menu switches the whole marking at once:
  - **Standard**, the default.
  - **Easy reading**, with no references or dividers.
  - **Other verses at the end of each verse**.
  - **Highlighter**, with backgrounds instead of text colors.
  - **Print**: black and white, with count numbers and shared phrases in square brackets.

  **Save Current Marking as a Preset…** keeps your own. A changed marking shows the nearest preset and what changed, such as "Standard, with changed occurrence markers".

### Word lists

- Highlight your own words and phrases, each list in its own color. **Import Lists…** loads text files (one word or phrase per line, or separated by commas, semicolons or tabs; up to 5 MB each); **New List** starts an empty one.
- On the **Compare** tab each list has an on/off switch, **[ref]** (its words' other verses, placed like the counts' cross-references), and a ⋯ menu with **Edit Words & Phrases…**, **Match Word Forms**, **Style Only**, **Color** (share another list's color) and **Remove List**.
- On the **Style** tab each list that's on has a row like a count's: a color checkbox (unchecked, the list still marks its words with its other buttons), its color, **B I U** (the underline is dotted, told apart from the counts' underlines), **Markers []** (bookends, superscript, subscript), **¹²³** (how many times each word or phrase occurs in the verses, in the occurrence markers' style) and **Color: Text / Background**. They show with colors off too.
- **Match Word Forms** (in a list's ⋯ menu or editor, Compare tab) makes that list mark every form of its words: `love` also marks loved, loveth and loving. It's off for new lists and set per list, so name lists can stay exact. The list's numbers, references, word index and flash cards count the forms together.
- Matching ignores case and punctuation; a multi-word entry is a phrase, matched when its words come in a row (`grace and peace` finds "Grace, and peace"). Since commas, semicolons and tabs separate entries, leave them out of a phrase. Phrases work everywhere words do: highlighting, the word-list index and Word lists flash cards. A word in several lists takes the highest list's color, and **Marking priority** decides between a list's color and a count's.
- **Built-in lists** come switched off: **Place Names**, **Nouns**, **Proper Nouns**, **Verbs**, **Names of People**, **Names of Things**, **Body Parts** and **Animals**. They were made from the KJV with Apple's NaturalLanguage tagger plus KJV phrasing, with Body Parts and Animals chosen by hand. **Restore Built-in Lists** brings back any you've removed; `xcrun swift Tools/make-word-lists.swift` regenerates them.
- A list that's on is also in the word index (with **Index entries: Word lists**) and **Word lists** flash cards, unless it's set to **Style Only** in its ⋯ menu: then it only styles its words in the verses. Several lists make one A–Z index titled with their names together ("Faith words and Place Names Index"); a word in two lists is listed once. The Output tab shows the lists used with a **Change…** button that comes here.
- **One color for several lists**: ⋯ → **Color** → **Same Color as "…"** (or tick **Highlight all chosen lists in one color** when importing several files).

### Exporting

Pick the **Contents** in the middle of the toolbar and the format in the menu beside it, then click **Export…** (⌘E). The **Start from** buttons at the top of the Output tab set up a common job in one click.

| Contents | Formats |
|---|---|
| Verses | HTML, PDF, RTF, PNG, SVG |
| Flash cards | PDF, Anki deck, PNG, SVG |
| Word index | HTML, PDF, RTF, CSV, PNG, SVG |

- **PDF** pages are Letter size or custom (2–24 inches each). A verse that fits on one page stays together; turn on **Let long verses continue onto the next page** for longer ones. Flash-card PDFs alternate a front page and a back page for each card.
- **PDF font**: the **Font** menu lists suggested book fonts, then every installed family. **Load Font…** uses a font file that isn't installed (.ttf, .otf or .ttc) for PDF, PNG and SVG pages only. PDFs embed their fonts, so check a font's license before sharing.
- **PNG** saves each page or card side as a 300 ppi image in a new folder (`Name 01.png`…, or `Name 01 front.png`, `Name 01 back.png`…). **SVG** saves the same pages as vector drawings with the letters drawn as shapes, so they stay sharp and need no fonts, though they can't be edited as text.
- **Backgrounds** (Page design): one background image is shared by PDF, PNG and SVG. The PDF always uses it; PNG and SVG use it when **Background** is set to **Image** (each is **Transparent** by default). Photos, PDF and SVG images all work. **Image size** is **Actual size**, **Scale to fit**, **Fit width** or **Fit height**, always centered. Flash cards can have a different back image. SVG pages embed the image in every page file (a PDF image as a 300 ppi picture).
- **Text outline** (Page design, advanced) puts a border of color around every letter so text stays readable over a picture. Set its **Transparency**, **Thickness**, **Softness** and color (**Custom color**, or **Contrast with text** for black or white, whichever stands out more). Flash-card backs can have their own outline.
- **Anki** exports a native `.apkg`; re-exporting a deck under the same deck name updates its earlier notes, even after changing how references are written. Decks with different names keep separate notes and title cards.
- **Word index**: every word of the compared verses, alphabetically, in its count color, with its count and verses (`loved (3): John 3:16; 1 John 4:10 (×2)`). **Index entries: Shared phrases** lists the shared phrases instead. **Word lists** lists, in one combined index, the words of the lists that are on (except **Style Only** ones) that occur in the verses, with where each is found (`faith (2): Romans 5:1; Ephesians 2:8`); words not in the verses are left out. Compare: applies, so with word forms `love` also finds `loved`. A filter above the preview narrows it, and A–Z letters jump between sections.
- **Print** (⌘P) prints whatever is shown, laid out as its PDF.

### Flash cards

- Choose what goes on the **front** and **back**: the reference, the verse, the verse with its reference, its opening or closing words, rare words, or shared phrases.
- A **Rare words** side makes a card for each word used a chosen number of times (**1× 2× 3×**). A **Shared phrases** side makes a card for each phrase used **2×** to **8×** times. A **Word lists** side makes a card for each word of the word lists you tick that's in your verses, listing every verse it's in (Compare: decides what counts as the same word).
- **Mark shared phrases on verse sides: Show / Hide** sets whether verse sides show phrase marking.
- Cards can be centered and their text scaled to fit, on their own page size. An optional **title card** carries the key on its back.

### Settings

- Three tabs: **Compare** (how words are matched and what's marked: Compare:, counts, phrases, shortest phrase, unique sections, word lists, cross-references), **Style** (how it looks: style, colors, each marking's look, priority) and **Output** (format, labels, flash cards, word index, page design). Sections that don't apply to the chosen contents and format are hidden, and a note at the bottom says how to show them.
- **Show advanced settings** (at the end of each tab) shows the fine controls: B I U per count, separate opacities, cross-reference options, marking priority, bold numbers, book name styles, page breaks and the text outline. A setting that's in use stays visible either way.
- **Find a setting** (top of the panel) searches every setting by name and opens its section.
- **Edit → Undo** (⌘Z) undoes settings changes. **Bible Verse Comparer → Reset All Settings…** resets everything except your verse list, notes, word lists and saved presets; Undo brings the settings back.

### Bibles

- The KJV, ASV (1901), YLT (1898) and BSB are built in; choose with **Verses → Translation** or the Bible menu under the verse list.
- **File → Choose Bible Folder…** (⇧⌘O) loads a folder of book JSON files instead; choosing a translation goes back to the built-in Bibles.

## Since 1.3

Not yet in a release; build from source to try them.

- **Compare the whole Bible**: a verse list line can name a whole book (`Genesis`), a range across books (`Matthew–John`, `Isaiah 40–Malachi 4`), a testament (`Old Testament`, `NT`) or the whole Bible (`Bible`, `Genesis–Revelation`). **Verses → Whole Books** (and **Compare Whole Books** on the start screen) fills in the whole Bible, a testament, the Law, the Gospels or Paul's letters in one click. The whole Bible compares in about a second counting words, and in about three seconds finding shared phrases.
- **Anki decks fixed for re-exports**: changing the Psalm wording or book-name length no longer adds every card again, and importing a second deck that shares verses with another no longer leaves it empty or overwrites the first deck's cards. Each deck name now has its own notes, so a deck exported with an earlier version is added again once on its next re-import (delete the old deck first to avoid duplicates).
- **Compare:** (the setting called Same word in 1.3) is now at the top of the **Compare** tab, and **Shortest shared phrase** is inside **Shared phrases** there: what counts as the same word and what's found sit with what's compared.

## New in 1.3

- **Settings in three tabs**: **Compare** (what's marked), **Style** (how it looks, with the **Preset** menu, formerly Style) and **Output** (format, flash cards, word index and page). **Start from** at the top of the Output tab replaces Quick setup.
- **Word lists, verse by verse**: click a word in the preview to **Unmark in This Verse** where a list's word means something else, or **Mark as List Word Here** to mark a word as a list's in that verse only. The word index and Word lists flash cards follow, and the marks are kept by verse, like notes.
- **Word lists mark like counts**: each list has **B I U**, **Markers []**, occurrence numbers (**¹²³**), cross-references (**[ref]**) and **Color: Text / Background**, can be on with its color off, and can **Match Word Forms**.
- **Word lists in the word index and flash cards**: **Index entries: Word lists** lists the lists' words found in the verses, and a **Word lists** card side makes a card per word. **Style Only** (a list's ⋯ menu) keeps a list out of both.
- **Shared phrases** are marked with square brackets and their occurrence number at both ends by default, without color; tick a count's color checkbox for the highlights. Settings and studies saved with an earlier version keep their old look (colored, no brackets); choose **Preset → Standard** on the Style tab, or **Reset All Settings**, to switch to the new one.
- **Overlapping phrases**: a word in several shared phrases gets every phrase's bookends and number (**Show overlapping phrases**, on by default). Only whole phrases are bookended.
- **Bookends** default to [ and ]. Where a word's and its phrase's count markers meet, both show, the higher priority first.
- The flash-card settings come first on the Output tab when making cards, with a bar above the card preview that opens them.
- Shared phrases are found about 20% faster and HTML exports are about 2.5 times faster on long lists.

## New in 1.2

- **Search the Bible** (Verses → Search the Bible…, ⇧⌘F, or the magnifier above the verse list): find verses anywhere by their words — all words, an exact phrase or any word, `lov*` for prefixes, optionally every form of each word — in the whole Bible, a testament or one book, and add the chosen ones to the list. Verses already listed are skipped, consecutive verses become ranges, and Edit → Undo takes them off.
- **Related Verses** (Verses → Related Verses…, ⇧⌘R): cross-references for the verses in your list from the public-domain *Treasury of Scripture Knowledge*, which points from the words of each verse to other verses on the same subject. Each suggestion says which of your verses links to it and through which word ("Linked from “loved” in John 3:16"); verses linked from several of yours come first. Filter, pick and add them.
- **Verse notes** (Verses → Verse Notes…, ⌥⌘N, or the note button above the verse list): a note for any verse, shown in gray italics under it in HTML, RTF and PDF and on the back of its flash cards (PDF and Anki). Notes are kept by reference, so they follow the verse into other lists and translations, and survive Reset All Settings; *Show verse notes* (Output tab → References & Numbering) leaves them out without losing them.
- **Settings search** now finds individual settings ("underline", "opacity", "softness", "Strong's"), matches every word typed in any order, opens the first result on Return, and scrolls to and outlines the section.
- **Translations** (Verses → Translation, or the Bible menu under the verse list): KJV, ASV (1901), YLT (1898) and BSB, all public domain. The choice is remembered; Reset All Settings returns to the KJV. See `Resources/Translations/ABOUT THESE TRANSLATIONS.txt` (the ASV and BSB leave out 16 verses).
- **Compare:** (Compare tab, formerly Same word): count words by exact spelling (as before), by **word forms** (love, loved, loveth, loving and spake/spoken/speak are one word, with the KJV's -eth/-est endings handled; so are the words made from a word — judge/judgment, baptize/baptism/Baptist, keep/keeper, righteous/righteousness, great/greater, seven/seventh), or — with the KJV — by **Strong's number**, the Hebrew or Greek word behind the English ("lovest" in John 21:15 is G25, in 21:17 G5368; "charity" and "love" are both G26). Word-index entries then list every spelling, with the number and original word: `love, charity (G26 ἀγάπη agápē)`, and clicking a word shows Strong's definition. Shared phrases follow the same setting: with word forms "he loved the world" and "he loveth the world" are one phrase, and with Strong's numbers so are "faith and love" (1 Thessalonians 5:8) and "faith and charity" (1 Timothy 2:15). Word lists still match spellings.
  The Strong's dictionary is adapted from [Open Scriptures](https://github.com/openscriptures/strongs) and, unlike the rest of the bundled data, is licensed **CC-BY-SA 4.0** (the app's code stays MIT); see `Resources/Strongs/ABOUT STRONG'S NUMBERS.txt`.
- **PNG and SVG images**: verses, flash cards and word indexes can be saved as a folder of 300 ppi PNG images or SVG drawings, transparent by default, with an optional background image (Page design → Background).
- **Quick setup** (top of the Output tab): one click for Memorize, Memorize ¹²³, Anki deck or a black-and-white Print sheet.
- **Study files** (File → Save Study, ⌘S): the verse list, notes and all settings in one `.vstudy` file. **Help → Take a Tour** walks through the window.
- **Bookends** (Marking → Markers): ( and ) or your own marks around each counted word or shared phrase, with the count just outside. (Since 1.3 the default is [ and ].)
- Smaller things: **Load Font…** uses a font file that isn't installed (PDF, PNG and SVG); word lists can color the text instead of highlighting it, and shared phrases have their own colors; an **Animals** word list; Anki decks preview as a grid of cards; previews keep your place when a setting changes; search, Related Verses and the word index are several times faster.

## New in 1.1

- **Print** (File → Print…, ⌘P) whatever is shown, laid out as its PDF; the print dialog's PDF menu also saves it.
- **Click a word** in the preview to see how many times the list uses it and the verses it's in (each one a link), with **Find in Preview** to step through it.
- **Undo and redo settings** (Edit → Undo, ⌘Z), including Reset All Settings; a slider drag is one step.
- **Marking presets**: a Preset menu at the top of the Style tab switches the whole marking at once (Standard, Easy reading, Other verses at the end of each verse, Highlighter, Print — black and white with count numbers and shared phrases in square brackets, the same preset as Quick setup's Print button), and saves your own. A changed marking shows the nearest preset and what changed from it (for example "Standard, with changed occurrence markers").
- **Other verses at the end of each verse**: the ⋯ button next to "List other verses" can gather a verse's cross-references after it, labeled with their word or phrase, so the verse reads without interruption.
- **Title page (or title card) with a key**: an optional first page with your title, the verses covered and a key to every color, underline and reference; flash cards get a title card with the key on its back (PDF and Anki).
- **Help** (Help → Bible Verse Comparer Help, ⌘?) and **example lists** (Verses → Examples, and in the empty preview).
- **The verse list** completes book names with Tab and shows each line's result at its end.
- **The word index** has a bar above it: a filter (“Show words containing…”, which also narrows exports), A–Z letters to jump between sections, and clickable references that open their verse (HTML and RTF previews).
- **Book name style** (References & Numbering): full names, standard abbreviations, or a maximum number of letters; flash cards have their own page size; a **Body Parts** built-in word list.
- Smaller things: the key's names match the settings (Opening words, Closing words, Word frequency) and its example reference comes from your list; menus and settings have symbols; PDF flash cards now keep line breaks (several verses on a card's back were run together).

## Build it yourself

### With Xcode

1. Download or clone this repository.
2. Open `VerseComparer.xcodeproj` in Xcode 15 or later.
3. Choose the **VerseComparer** scheme and **My Mac** destination.
4. Press **Command-R** to build and run.

The app uses local ad-hoc signing. No paid developer membership or external Swift packages are needed for running it on your own Mac.

### Without opening Xcode

Install Apple's Command Line Tools if needed (`xcode-select --install`). Double-click `build.command`, or run `bash build.command` from this folder in Terminal. It builds `Build/Bible Verse Comparer.app`, signs it locally, and opens it. You can move that finished app to Applications. No tools are needed to run the finished app.

## Tests

The `VerseComparerTests` target uses Swift Testing. In Xcode press **Command-U**, or from Terminal run (requires Xcode, not just the Command Line Tools):

```sh
bash build.command --test
```

The tests check all 66 books / 31,102 verses; reference ranges, duplicate removal, book abbreviations and very large chapter numbers; comparison fixtures generated by the existing JavaScript version; HTML escaping and HTML/RTF anchors; PDF sizes, card pairing, overflow and override; three consecutive Anki exports and a 288-verse Anki export; saved settings; and the compare-and-preview flow. The tests delete the settings files they create, and clear any left from earlier runs.

To time the heavy work (loading, search, comparing, indexes, Related Verses and exports) in an optimized build, with the memory each loaded part keeps, run `Tools/benchmark.sh`. The tests and Xcode's debug builds run 10–30 times slower, so time changes there rather than in the tests.

## Native implementation

- `Comparison.swift`, `ComparisonEngine.swift`, `WordForms.swift`, `Strongs.swift`: reference parsing, word counts, shared phrases and the unique opening and closing words.
- `Documents.swift`, `DocumentExport.swift`, `PDFRenderer.swift`, `Concordance.swift`: styled text runs and the HTML, RTF, PDF, PNG and SVG output, and the word index.
- `ExportOptions.swift`, `MarkingStyle.swift`, `WordList.swift`, `PreferencesStore.swift`, `StudyFile.swift`: settings, marking presets, word lists and how they're saved. Word lists are saved apart from the other settings (they're nearly all of the saved size), so a settings change doesn't rewrite them.
- `Anki.swift`: system SQLite3 database plus a small built-in ZIP writer for Anki packages (no external tools).
- `AppModel.swift` and its extensions: app state (`@Observable`), async comparing, rendering and exporting, with stale work cancelled.
- `ContentView.swift`, `SettingsInspector.swift`, `OutputSettingsTab.swift`, `MarkingSettingsTab.swift`, `SettingsViews.swift`, `PreviewViews.swift`, `Previews.swift`: the SwiftUI interface and the PDF and rich-text previews.
- `VerseComparerTests/`: Swift Testing regression suite.

## Privacy

The app collects no data and does no tracking; everything stays on the Mac. `Resources/PrivacyInfo.xcprivacy` declares this for the App Store, along with the app's use of UserDefaults for its own settings (reason CA92.1).
