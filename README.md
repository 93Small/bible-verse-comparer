# Bible Verse Comparer for Android

Find words and phrases that Bible passages have in common, then turn the results into flash cards or printable study sheets. The app runs offline on **Android 8.0 or newer**.

[Download Android source (ZIP)](https://github.com/93Small/bible-verse-comparer/archive/refs/heads/android-port.zip) · [Android guide](android/README.md) · [Mac edition](https://github.com/93Small/bible-verse-comparer/tree/main)

## Run the Android app

GitHub Releases currently offers the Mac app. To install the Android version, build it from the `android-port` branch.

1. Download and unzip the **Android source** above, or clone the branch with the command below.
2. In Android Studio, open the **android** folder. Keep **Resources** beside it so Gradle can package the Bible texts and verse lists.
3. Let Gradle sync, select a connected phone or emulator, and click **Run**.

```sh
git clone --branch android-port --single-branch https://github.com/93Small/bible-verse-comparer.git
```

To build an APK for another device, follow the [APK build instructions](android/README.md#build-and-verification).

## Bible Quizzing 2027

Open **Verses → Lists** and choose a level under **Bible Quizzing 2027**. All four lists cover Psalms. Each link below opens the original sequence of ranges as plain text.

| List | Ranges | Verses |
| --- | ---: | ---: |
| [Beginner](Resources/Verse%20Lists/BQ%202027/Beginner.txt) | 13 | 192 |
| [Junior](Resources/Verse%20Lists/BQ%202027/Junior.txt) | 20 | 288 |
| [Intermediate](Resources/Verse%20Lists/BQ%202027/Intermediate.txt) | 29 | 429 |
| [Experienced](Resources/Verse%20Lists/BQ%202027/Experienced.txt) | 37 | 530 |

Choosing a list replaces the verses in the editor. You can edit your copy freely or tap **More → Undo** to bring back your previous list.

**Practice in smaller sets.** Limit the display to the first 10 verses and turn on **Compare with the whole list**. The app shows and exports just those 10 verses while counting shared words across your entire division.

## Try a comparison

On **Verses**, choose the King James Version (KJV). Paste these references into the editor and tap **Compare Verses**.

```text
Psalms 24:1-2
Psalms 95:4-5
Psalms 96:11-12
```

In **Preview**, tap *earth* to see where it appears. Open **Key** to read the markings. Under **Settings → Marking**, choose how to match words, highlight shared phrases, or mark distinctive beginnings and endings. The KJV also supports matching by Strong’s numbers.

Switch translations to try the same passages in the American Standard Version (ASV), Young’s Literal Translation (YLT), or Berean Standard Bible (BSB).

## Make study materials

- **Flash cards.** Open **Settings → Export → Quick setup** and choose **Memorize** for printable cards or **Anki deck** for an `.apkg` file.
- **Word and phrase indexes.** Find recurring words or shared phrases and export the results as a document, image, or CSV spreadsheet.
- **Studies.** Use **More → Save study as…** to carry references, notes, and settings between Android and Mac. To share just the references, choose **Save verse list as…**.

See the [Android guide](android/README.md) for search tips, export formats, build commands, platform differences, and [data licenses](android/README.md#data-and-licenses).

---

<details>
<summary><strong>Mac edition • Download, usage, and developer notes</strong></summary>

## macOS

A Mac app that compares Bible verses (the King James Version, American Standard Version, Young's Literal Translation and Berean Standard Bible are built in): it marks the words and phrases the verses share and what sets each verse apart, and exports them as HTML, PDF or RTF, flash cards (PDF or an Anki deck), a word index, or PNG and SVG images. It works entirely offline. It needs macOS 14 or later, on Apple Silicon or Intel Macs. Importing its Anki decks into Anki itself hasn't been verified.

## Download

1. Download **Bible-Verse-Comparer-1.1.1.zip** from the [latest release](https://github.com/93Small/bible-verse-comparer/releases/latest) and double-click it to unzip.
2. Drag **Bible Verse Comparer** into your **Applications** folder.
3. Open it. The first time, macOS says it can't verify the app, because it isn't signed with a paid Apple developer certificate. Click **Done** (not Move to Trash), then open **System Settings → Privacy & Security**, scroll down to the message about Bible Verse Comparer and click **Open Anyway**, then confirm. You only do this once; after that it opens normally.

The app is sandboxed and never connects to the internet: it only reads the Bible text it comes with, and files you choose.

## How to…

**Compare verses.** Type references in the verse list on the left, one per line (`John 3:16`, `Ps 23`, `1 Cor 13:4-7`). The preview marks what each verse shares with the others and what sets it apart. To find verses by their words, use **Verses → Search the Bible…** (⇧⌘F).

**Make printable flash cards.** Click **Memorize** (or **Memorize ¹²³** for count numbers instead of colors) under **Quick setup** at the top of the Export tab, then **Export…** (⌘E). Each card is a front page and a back page; print at actual size and test one card first to check your printer's duplex direction.

**Make an Anki deck.** Click **Anki deck** under Quick setup, set the **Deck name**, then **Export…**. Import the `.apkg` file into Anki.

**Print a black-and-white quiz sheet.** Click **Print** under Quick setup. Counts show as small numbers and shared phrases in parentheses instead of colors. Then **File → Print…** (⌘P) or export the PDF.

**Make images for slides or social media.** Choose **PNG** or **SVG** from the format menu in the toolbar. Pages are saved as a folder of images, transparent by default; under **Page design → Background**, choose **Image** to put a picture behind the text. Turn on **Show advanced settings** for a text outline that keeps words readable on busy pictures.

**Make a word or phrase index.** Choose **Word index** in the toolbar. On the Export tab, **Index entries** switches between words and shared phrases. Export as HTML, PDF, RTF, CSV (for Excel or Numbers), PNG or SVG.

**Highlight your own words.** On the **Word Lists** tab, switch on a built-in list (Place Names, Names of People, Animals…) or click **Import Lists…** to load a text file with one word or phrase per line.

**Change how words are marked.** Pick a look from the **Style** menu at the top of the Marking tab (Standard, Easy reading, Highlighter, Print…), then adjust Word frequency, Shared phrases and Unique verse sections below it. If you change a style, the menu says which one you started from and what changed; choose it again to go back. **Save Current Marking as a Style…** keeps your own.

**Save your work.** **File → Save Study** (⌘S) keeps the verse list, notes and all settings in one `.vstudy` file. **Save Verse List** keeps just the references, as text.

## Using the app

### The window

- One window with three parts: the **verse list** on the left, the **preview** in the middle and the **settings** on the right. Show or hide either side with its toolbar button or the View menu (Show/Hide Settings ⌃⌘I); the app remembers which are shown.
- **View → Zoom In / Zoom Out / Actual Size** (⌘=, ⌘−, ⌘0) change the preview on screen only; exports keep their own text sizes.
- In a narrow window the settings, then the verse list, hide by themselves and come back when there's room.
- The window's subtitle names the list (its file name, the title page's title, or how many references it has) and what the comparison found, such as "2 references · 2 verses compared".
- **The key** above the preview explains the markings in use. **The status bar** at the bottom appears while the app is working and for errors and notices.
- Closing the window keeps the app open; **Window → Bible Verse Comparer** brings it back.

### The verse list

- **Entering references.** One per line, or several on a line separated by `;`. Common abbreviations work: `Jn 3:16`, `Ps 23`, `Psalm 23`, `1 Cor 13`, `II Kings 2`, `First John 4`, `Song of Songs 2`, `Phil 4:13`. The **?** button next to "Verses" lists every accepted form.
- **Checking as you type.** Each line shows what it selects at its right end ("4 verses", "already listed", "1 new of 3") or, in red, why it can't be read. An abbreviation shared by several books (such as `Jo`) lists the possibilities instead of guessing. Press **Tab** after part of a book name to complete it ("1 Jo" → 1 John).
- **Comparing.** **Compare automatically** (under **Options** below the list, or Verses → Compare Automatically) is on by default: the list is compared a moment after you stop typing. Turn it off to compare only when you click **Compare Verses** or press ⌘↩. While it's off, the preview keeps the last comparison, with a **Compare Now** button and **Restore Compared List** to undo your edits.
- **Dropping files.** Drop text files of references onto the list to insert their lines (⌘Z undoes it).
- **Only the first verses.** **Only use the first verses of the list** (under Options) compares just the first N verses, in your order. Turn on **Count all verses, show only the first N** to count every verse but show and export only the first ones.
- **Saving.** **File → Save Study** (⌘S) keeps the list with its notes and settings. **Save Verse List** and **Save Verse List As…** write just the references to a text file. **File → Open Study or Verse List…** (⌘O) opens either. **Open Recent Verse List** remembers the last 8.
- The list you had open is compared again when the app starts. Before the first comparison, the preview shows Genesis 1:1 and John 1:1 as an example.

### Getting around

- **Go → Go to Verse…** (⌘L) jumps to a compared verse (type a book or reference to narrow the list). For Anki decks it scrolls to that verse's card.
- Click a reference after a shared word (like [John 3:16]) to jump to that verse; **Go → Back** (⌘[) returns.
- **Click a word** in the preview to see how often the list uses it and where.
- **Edit → Find in Preview…** (⌘F) finds text in the preview, ignoring case and accents (⌘G next, ⇧⌘G previous, Esc closes).
- **View → Export / Marking / Word Lists Settings** (⌘1, ⌘2, ⌘3) switch the settings tab. The **Output** menu picks the contents (⌥⌘1–3) and the format (⌃⌘1–4).

### What gets marked

The Marking tab has three groups, each with a switch in its title row. Any combination can be on.

- **Word frequency** (on by default) marks each word by how many times it occurs in the list: blue once, green twice, red three times. Words used four or more times stay unmarked.
- **Shared phrases** finds the longest run of words each verse shares with another and marks it by how often it's shared: peach twice, teal three times, lavender four times (as highlights by default). These colors are never used for word counts, so a phrase never looks like a repeated word. **Shortest phrase** (2–32 words, default 2) sets the shortest run that counts.
- **Unique verse sections** marks each verse's **Opening words** and **Closing words**: the shortest beginning and ending no other compared verse shares, worked out word by word, ignoring case and punctuation. Each side can be switched off separately, with its own **B** *I* U, color and **Divider** ("/" by default, or any text up to 8 characters). **Same style as opening words** (on by default) styles the closing words like the opening ones.
- **Same word** (above the groups) decides what counts as one word: exact spelling, every **word form** (love, loved, loveth…), or, with the KJV, the **Strong's number** behind it.

### How words are marked

Each count (once, twice, three times; for phrases twice, three and four times) has a row:

- **Color.** A checkbox and color well. **Color: Text / Background** colors the words themselves or puts them on a highlighter color. Highlights have an **Opacity** slider (10–100%), or one per color with **Set each highlight's opacity separately**; PDFs use real transparency, so a background image shows through.
- **B** *I* U (shown with **Show advanced settings**, or whenever one is on). Word underlines are double and phrase underlines thick, so they differ from the single underline of opening and closing words.
- **Markers ()**: bookends such as ( and ) around each word or phrase (phrase bookends surround the whole phrase), and your own superscript or subscript after it. They show with or without colors and occurrence markers.

Below the rows:

- **Occurrence markers** add the count after each marked word or phrase as a number (¹ ² ³) or letter (A B C D), raised or lowered, so it can be read without color. HTML, RTF and PDF verses also get a one-line key.
- **Show cross-references** lists the other compared verses that share the word or phrase, like [John 3:16]. Its ⋯ button (advanced) can put them at the end of each verse, add earlier (<) and later (>) marks, make them clickable, or leave out uncolored counts.
- **Use colors** (top of the tab) turns every color off at once for black-and-white output; bold, italics, underlines, markers and references stay, and your colors come back when it's on again.
- **Marking priority** (advanced, at the bottom) ranks every kind of marking. Where two land on the same word, the higher one's text color, underline, count marker and references show; backgrounds blend with the higher on top; bold and italics combine. **Rank each count separately** gives each count its own row.
- **Styles.** The **Style** menu switches the whole marking at once:
  - **Standard**, the default.
  - **Easy reading**, with no references or dividers.
  - **Other verses at the end of each verse**.
  - **Highlighter**, with backgrounds instead of text colors.
  - **Print**: black and white, with count numbers and shared phrases in parentheses.

  **Save Current Marking as a Style…** keeps your own. A changed marking shows the nearest style and what changed, such as "Standard, with changed occurrence markers".

### Word lists

- Highlight your own words and phrases, each list in its own color. **Import Lists…** loads text files (one word or phrase per line, or separated by commas, semicolons or tabs; up to 5 MB each); **New List** starts an empty one.
- Each list has an on/off switch, a color, a button to highlight its words or color the text, and a ⋯ menu with **Edit Words, Phrases & Markers…**, **Color** (share another list's color) and **Remove List**. Lists can have their own bookends, superscript and subscript too.
- Matching ignores case and punctuation; a multi-word entry matches that phrase. A word in several lists takes the highest list's color, and **Marking priority** decides between a list's color and a count's.
- **Built-in lists** come switched off: **Place Names**, **Nouns**, **Proper Nouns**, **Verbs**, **Names of People**, **Names of Things**, **Body Parts** and **Animals**. They were made from the KJV with Apple's NaturalLanguage tagger plus KJV phrasing, with Body Parts and Animals chosen by hand. **Restore Built-in Lists** brings back any you've removed; `xcrun swift Tools/make-word-lists.swift` regenerates them.
- **One color for several lists**: ⋯ → **Color** → **Same Color as "…"** (or tick **Highlight all chosen lists in one color** when importing several files).

### Exporting

Pick the **Contents** in the middle of the toolbar and the format in the menu beside it, then click **Export…** (⌘E). **Quick setup** at the top of the Export tab sets up a common job in one click.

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
- **Anki** exports a native `.apkg`; re-exported verses update their earlier notes.
- **Word index**: every word of the compared verses, alphabetically, in its count color, with its count and verses (`loved (3): John 3:16; 1 John 4:10 (×2)`). **Index entries: Shared phrases** lists the shared phrases instead. A filter above the preview narrows it, and A–Z letters jump between sections.
- **Print** (⌘P) prints whatever is shown, laid out as its PDF.

### Flash cards

- Choose what goes on the **front** and **back**: the reference, the verse, the verse with its reference, its opening or closing words, rare words, or shared phrases.
- A **Rare words** side makes a card for each word used a chosen number of times (**1× 2× 3×**). A **Shared phrases** side makes a card for each phrase used **2×** to **8×** times.
- **Shared phrases on verse sides: Show / Hide** sets whether verse sides show phrase marking.
- Cards can be centered and their text scaled to fit, on their own page size. An optional **title card** carries the key on its back.

### Settings

- Three tabs: **Export**, **Marking** and **Word Lists**. Sections that don't apply to the chosen contents and format are hidden, and a note at the bottom says how to show them.
- **Show advanced settings** (at the end of the Export and Marking tabs) shows the fine controls: B I U per count, separate opacities, cross-reference options, marking priority, bold numbers, book name styles, page breaks and the text outline. A setting that's in use stays visible either way.
- **Find a setting** (top of the panel) searches every setting by name and opens its section.
- **Edit → Undo** (⌘Z) undoes settings changes. **Bible Verse Comparer → Reset All Settings…** resets everything except your verse list, notes, word lists and saved styles; Undo brings the settings back.

### Bibles

- The KJV, ASV (1901), YLT (1898) and BSB are built in; choose with **File → Translation** or the Bible menu under the verse list.
- **File → Choose Bible Folder…** (⇧⌘O) loads a folder of book JSON files instead; **File → Use Built-in KJV** goes back.

## New since 1.1.1

- **Search the Bible** (Verses → Search the Bible…, ⇧⌘F, or the magnifier above the verse list): find verses anywhere by their words — all words, an exact phrase or any word, `lov*` for prefixes, optionally every form of each word — in the whole Bible, a testament or one book, and add the chosen ones to the list. Verses already listed are skipped, consecutive verses become ranges, and Edit → Undo takes them off.
- **Related Verses** (Verses → Related Verses…, ⇧⌘R): cross-references for the verses in your list from the public-domain *Treasury of Scripture Knowledge*, which points from the words of each verse to other verses on the same subject. Each suggestion says which of your verses links to it and through which word ("Linked from “loved” in John 3:16"); verses linked from several of yours come first. Filter, pick and add them.
- **Verse notes** (Verses → Verse Notes…, ⌥⌘N, or the note button above the verse list): a note for any verse, shown in gray italics under it in HTML, RTF and PDF and on the back of its flash cards (PDF and Anki). Notes are kept by reference, so they follow the verse into other lists and translations, and survive Reset All Settings; *Show verse notes* (Export → References & Numbering) leaves them out without losing them.
- **Settings search** now finds individual settings ("underline", "opacity", "softness", "Strong's"), matches every word typed in any order, opens the first result on Return, and scrolls to and outlines the section.
- **Translations** (File → Translation, or the Bible menu under the verse list): KJV, ASV (1901), YLT (1898) and BSB, all public domain. The choice is remembered; Reset All Settings returns to the KJV. See `Resources/Translations/ABOUT THESE TRANSLATIONS.txt` (the ASV and BSB leave out 16 verses).
- **Same word** (Marking tab): count words by exact spelling (as before), by **word forms** (love, loved, loveth, loving and spake/spoken/speak are one word, with the KJV's -eth/-est endings handled), or — with the KJV — by **Strong's number**, the Hebrew or Greek word behind the English ("lovest" in John 21:15 is G25, in 21:17 G5368; "charity" and "love" are both G26). Word-index entries then list every spelling, with the number and original word: `love, charity (G26 ἀγάπη agápē)`, and clicking a word shows Strong's definition. Shared phrases follow the same setting: with word forms "he loved the world" and "he loveth the world" are one phrase, and with Strong's numbers so are "faith and love" (1 Thessalonians 5:8) and "faith and charity" (1 Timothy 2:15). Word lists still match spellings.
  The Strong's dictionary is adapted from [Open Scriptures](https://github.com/openscriptures/strongs) and, unlike the rest of the bundled data, is licensed **CC-BY-SA 4.0** (the app's code stays MIT); see `Resources/Strongs/ABOUT STRONG'S NUMBERS.txt`.

## New in 1.1

- **Print** (File → Print…, ⌘P) whatever is shown, laid out as its PDF; the print dialog's PDF menu also saves it.
- **Click a word** in the preview to see how many times the list uses it and the verses it's in (each one a link), with **Find in Preview** to step through it.
- **Undo and redo settings** (Edit → Undo, ⌘Z), including Reset All Settings; a slider drag is one step.
- **Marking styles**: a Style menu at the top of the Marking tab switches the whole marking at once (Standard, Easy reading, Other verses at the end of each verse, Highlighter, Print — black and white with count numbers and shared phrases in parentheses, the same style as Quick setup's Print button), and saves your own. A changed marking shows the nearest style and what changed from it (for example "Standard, with changed occurrence markers").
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

The tests check all 66 books / 31,102 verses; reference ranges, duplicate removal, book abbreviations and very large chapter numbers; comparison fixtures generated by the existing JavaScript version; HTML escaping and HTML/RTF anchors; PDF sizes, card pairing, overflow and override; three consecutive Anki exports and a 288-verse Anki export; saved settings; and the compare-and-preview flow.

To time the heavy work (loading, search, comparing, indexes, Related Verses and exports) in an optimized build, with the memory each loaded part keeps, run `Tools/benchmark.sh`. The tests and Xcode's debug builds run 10–30 times slower, so time changes there rather than in the tests.


## Native implementation

- `Comparison.swift`, `ComparisonEngine.swift`, `WordForms.swift`, `Strongs.swift`: reference parsing, word counts, shared phrases and the unique opening and closing words.
- `Documents.swift`, `DocumentExport.swift`, `PDFRenderer.swift`, `Concordance.swift`: styled text runs and the HTML, RTF, PDF, PNG and SVG output, and the word index.
- `ExportOptions.swift`, `MarkingStyle.swift`, `WordList.swift`, `PreferencesStore.swift`, `StudyFile.swift`: settings, marking styles, word lists and how they're saved.
- `Anki.swift`: system SQLite3 database plus a small built-in ZIP writer for Anki packages (no external tools).
- `AppModel.swift` and its extensions: app state (`@Observable`), async comparing, rendering and exporting, with stale work cancelled.
- `ContentView.swift`, `SettingsInspector.swift`, `OutputSettingsTab.swift`, `MarkingSettingsTab.swift`, `SettingsViews.swift`, `PreviewViews.swift`, `Previews.swift`: the SwiftUI interface and the PDF and rich-text previews.
- `VerseComparerTests/`: Swift Testing regression suite.

Speed on long lists: each verse's marking is worked out once and reused while only output settings change (format, text size, font, page, background), so switching formats or resizing text redraws in a fraction of the time; neighboring pieces of text that look alike are written as one, which keeps HTML and RTF small; a phrase comparison keeps the repeated runs it found, so moving the **Shortest phrase** slider only filters them, and the last few comparisons are kept, so turning Shared phrases off and back on (or returning to an earlier slider value) is instant; a list of more than 120 verses shows its first 40 at once, with a note, while the rest of the preview renders. Word lists are saved apart from the other settings (they're nearly all of the saved size), so a settings change doesn't rewrite them. The tests delete the settings files they create, and clear any left from earlier runs.

Compared with the browser edition, the interface is a native split view rather than an identical pixel-for-pixel copy. Flashcards are generated as PDF pages directly rather than through a browser print window. The verse list, export format, filename, all settings, which panels are shown, and which settings groups are expanded are remembered between launches. The original browser build remains available separately.

## App icon

The approved burgundy open-book icon with gold on the left and purple on the right, simple page blocks, and a transparent background is the AppIcon set in Resources/Assets.xcassets, which Xcode and build.command (when Xcode is installed) compile into the app and Info.plist names as its icon. Rebuild once to add it to the application, then replace the older app in Applications. Artwork/Book-Venn-Icon.png contains the original generated artwork. If the Dock keeps an older icon, quit the app, remove its old Dock shortcut, and drag the rebuilt app into the Dock.

## Settings labels follow the comparison

Labels describe what each option actually does: the Marking tab shows a Word frequency group and a Shared phrases group, each with its own count rows, count numbers and other-verse options, and their help tips and VoiceOver labels say which group they belong to.

## Privacy

The app collects no data and does no tracking; everything stays on the Mac. `Resources/PrivacyInfo.xcprivacy` declares this for the App Store, along with the app's use of UserDefaults for its own settings (reason CA92.1).

</details>
