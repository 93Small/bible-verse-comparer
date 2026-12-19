# Bible Verse Comparer for Android

Open the **android** folder in Android Studio. Keep the sibling **Resources** folder beside it. Gradle uses the supplied data directly and does not need the Swift project. The app runs offline on Android 8.0 or newer. It uses the system file picker for documents, fonts, backgrounds and custom Bible folders.

## Using the app

- Open **Verses → Lists → Bible Quizzing 2027** and choose Beginner (192 verses), Junior (288), Intermediate (429) or Experienced (530). The app loads an editable copy, leaving the built-in list unchanged. Use **Undo** to recover your previous verses. Turn off **Only the first** to compare the full list.
- On **Verses**, enter one reference or range per line, choose KJV, ASV, YLT or BSB, then tap **Compare Verses**. Search accepts all words, any word, an exact phrase and prefixes such as “lov*”. Use **Related** to see Treasury cross-references. Tap **Notes** to annotate a reference across translations.
- On **Preview**, choose the contents and format. Tap a word for counts, occurrences and available Strong’s definitions. Use Find, Go to, Back, Key and the zoom controls. A filtered word index also narrows the exported index.
- In **Settings**, choose a quick setup or a marking style. The Marking tab lets you combine word frequency, shared phrases, opening and closing words, and choose the matching rule. Strong’s numbers are available for the built-in KJV. Advanced settings include marker text and priority.
- Use the top-right export button to save output. PNG and SVG exports ask for a parent folder and create a new subfolder with one file per page or card side. In the overflow menu, **Print** opens Android printing. **Save study as** creates a Mac-compatible binary property list (.vstudy) with references, notes for those verses, settings, lists and backgrounds. **Save verse list as** creates plain UTF-8 text. Select a matching custom Bible folder before opening a study that uses one.

| Contents | Export formats |
| --- | --- |
| Verses | HTML, PDF, RTF, PNG, SVG |
| Flash cards | PDF, Anki (.apkg), PNG, SVG |
| Word or phrase index | HTML, PDF, RTF, CSV, PNG, SVG |

## Build and verification

Use Android Studio's bundled JDK, Android SDK 37.2, and the Gradle wrapper in this directory.

| Command | Result |
| --- | --- |
| ./gradlew :core:test | JVM engine and interoperability tests |
| ./gradlew :app:assembleDebug | Debug APK in app/build/outputs/apk/debug |
| ./gradlew :app:assembleBenchmark | Optimized APK signed with the local Android debug key for sideload testing |
| ./gradlew :app:connectedDebugAndroidTest | Device tests on a dedicated test emulator, including the interactive study workflow |
| ./gradlew :app:bundleRelease | Release bundle for signing with the publisher's key |

The core module contains the JSON loader, comparison and search engines, document model, study codec and layout. Its prepareBooks task checks the packaged verse data against the original JSON and precomputes four offline search indexes. The app module provides the Compose interface, system file handling, PDF and image drawing, printing and Anki SQLite packaging. The test fixture swift-study.vstudy was encoded with the Swift app's Codable declarations.

## Platform differences

- The Android preview uses native styled text. Underline weights can look alike on screen. Exported documents distinguish single, double and thick underlines. PDF previews support tapping references. The exported Android PDF has no internal link annotations. Use HTML or RTF when links are needed.
- Android uses system fonts or locally imported TTF, TTC and OTF files. Missing fonts fall back to the Android serif family. Fonts do not travel inside studies. Backgrounds support Android-decodable photos and the first page of a PDF rendered to pixels. SVG backgrounds are unsupported. SVG output uses glyph paths. Transparent image pages are previewed on white.
- Phone navigation uses tabs, book suggestions and an expandable line summary. The Anki preview stacks fronts and backs. Wide windows show three panes. The Mac keyboard shortcuts, drag and drop and menu structure differ.
- Android and Mac use separate preference stores. Use a study file to transfer settings. Opening a study merges its notes by reference. A study's note replaces a local note for the same verse. Reset keeps verse notes, lists and saved marking styles.
- The automated tests check Anki package structure and database contents. Import in an external Anki client and physical printer output require separate testing.

## Data and licenses

The code follows the repository's MIT license. The Bible texts, Treasury and KJV Strong’s alignment are public domain. The adapted Open Scriptures Strong’s dictionary is licensed separately under CC BY-SA 4.0. Full attribution and changes are in [the dictionary notice](../Resources/Strongs/ABOUT%20STRONG'S%20NUMBERS.txt). See also [translations](../Resources/Translations/ABOUT%20THESE%20TRANSLATIONS.txt) and [the Treasury](../Resources/TSK/ABOUT%20THE%20TREASURY.txt). The app includes the notices under Help and credits.
