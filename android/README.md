# Bible Verse Comparer for Android

[Download the Android app (APK)](https://github.com/93Small/bible-verse-comparer/releases/download/android-v1.2.2/Bible-Verse-Comparer-Android.apk) · [Build an APK](#build-and-verification) · [Platform differences](#platform-differences)

Bible Verse Comparer works offline on Android 8.0 and newer. The four bundled translations are KJV, ASV, YLT, and BSB. On phones, switch between **Verses**, **Preview**, and **Settings**. Wide windows show all three panes together.

## Install on your phone

[Download version 1.2.2](https://github.com/93Small/bible-verse-comparer/releases/download/android-v1.2.2/Bible-Verse-Comparer-Android.apk), open the downloaded APK, and tap **Install**. Android may ask you to allow installations from your browser. The app works without a GitHub account or Android Studio.

## Choose your verses

- **Bible Quizzing 2027.** Tap **Verses → Lists** and choose Beginner (192 verses), Junior (288), Intermediate (429), or Experienced (530). Each opens an editable copy. **More → Undo** restores your previous verses.
- **Your own references.** Enter one reference or range per line, such as `John 3:16–17`, `Romans 5:8`, or `1 John 4:10`. Choose a translation and tap **Compare Verses**. To import a text file, use **More → Open verse list…**.
- **Search.** Try the exact phrase `Jesus wept` or the prefix `lov*`. You can also match all or any of your words. Select the results you want and tap **Add selected**.
- **Related passages and notes.** Tap **Related** for Treasury of Scripture Knowledge cross-references. Use **Notes** to attach a note to a verse across translations.

To include every verse in the preview and export, turn off the verse limit. To study a smaller set, turn it on and choose how many verses to show. **Compare with the whole list** includes the remaining verses in counts and cross-references while keeping them out of the export.

## Read the markings

Tap a word in **Preview** to see its count, occurrences, and available Strong’s definitions. **Key** explains the markings. Use **Find** to search the preview and **Go to** to jump to a reference.

In **Settings → Marking**, combine frequency colors, shared phrases, and opening or closing words. Choose exact spelling, word forms, or Strong’s numbers (built-in KJV only). In **Word lists**, choose a built-in list or import one to highlight selected words. Use **Find settings** to locate controls by name.

## Export and print

Choose **Contents** and **Format** in Preview, then tap the export arrow at the top right. For a preset, go to **Settings → Export → Quick setup**. Choose **Memorize** for PDF flash cards or **Anki deck** for an Anki package.

| Contents | Formats |
| --- | --- |
| Verses | HTML, PDF, RTF, PNG, SVG |
| Flash cards | PDF, Anki (`.apkg`), PNG, SVG |
| Word or shared phrase index | HTML, PDF, RTF, CSV, PNG, SVG |

Filtering an index also filters its export. For PNG or SVG, select a parent folder. The app creates a subfolder with one file per page or card side. For paper copies, use **More → Print…**.

## Move a study between Android and Mac

Use **More → Save study as…** to create a `.vstudy` file with references, notes for those verses, settings, lists, and backgrounds. Transfer the file to your other device and open it there. On Android, choose **More → Open study…**. If you used a custom Bible, select the matching Bible folder first.

Opening a study merges notes by reference. An incoming note replaces any existing note on the same verse. To transfer references alone, use **Save verse list as…** to create a UTF-8 text file.

## Build and verification

[Download the source ZIP](https://github.com/93Small/bible-verse-comparer/archive/refs/heads/android-port.zip) and extract it, or clone the branch.

```sh
git clone --branch android-port --single-branch https://github.com/93Small/bible-verse-comparer.git
```

Open the `android` directory in Android Studio. Keep the sibling `Resources` directory in place. Use Android Studio’s bundled JDK and Android SDK Platform 37.2. Gradle reads the shared resources directly, so you can build the app without Xcode. Select a connected device or emulator and click **Run**.

From the repository root on macOS or Linux, run the following commands. On Windows, use `gradlew.bat` in place of `./gradlew`.

```sh
cd android
./gradlew :core:test :app:assembleDebug
```

The debug APK is at `android/app/build/outputs/apk/debug/app-debug.apk` relative to the repository root. To install it on a connected test device, run `./gradlew :app:installDebug` from the `android` directory.

| Additional task from `android/` | Result |
| --- | --- |
| `./gradlew :app:assembleBenchmark` | Optimized APK signed with the local debug key for sideload testing |
| `./gradlew :app:connectedDebugAndroidTest` | Export and interactive workflow tests on a dedicated emulator |
| `./gradlew :app:bundleRelease` | Release bundle for signing with the publisher’s key |

### Signing a release

Published APKs must all be signed with the same release key, or Android refuses the update. Create the key once and keep it out of the repository:

```sh
keytool -genkeypair -v -keystore ~/keys/verse-comparer-release.jks -alias verse-comparer -keyalg RSA -keysize 4096 -validity 10000
```

Back up the `.jks` file and its password somewhere safe. If the key is lost, no later version can update installed copies. Then add these lines to `~/.gradle/gradle.properties`:

```properties
releaseStoreFile=/Users/you/keys/verse-comparer-release.jks
releaseStorePassword=…
releaseKeyAlias=verse-comparer
releaseKeyPassword=…
```

`./gradlew :app:assembleRelease` then writes the signed APK to `android/app/build/outputs/apk/release/app-release.apk`. Without those properties the release build is left unsigned.

The [core module](core/) handles reference parsing, comparison, search, study files, and page layout. Its `prepareBooks` task checks the packaged verse data against the original JSON and builds four offline search indexes. The [app module](app/) handles the Compose interface, file access, PDF and image drawing, printing, and Anki packaging. The study compatibility tests use a `swift-study.vstudy` fixture encoded with the Swift app’s Codable declarations.

## Platform differences

- The Android preview uses native styled text. Underline weights can look alike on screen. Exported documents distinguish single, double and thick underlines. PDF previews support tapping references. The exported Android PDF has no internal link annotations. Use HTML or RTF when links are needed.
- Android uses system fonts or locally imported TTF, TTC and OTF files. Missing fonts fall back to the Android serif family. Fonts do not travel inside studies. Backgrounds support Android-decodable photos and the first page of a PDF rendered to pixels. SVG backgrounds are unsupported. SVG output uses glyph paths. Transparent image pages are previewed on white.
- The Anki preview stacks card fronts and backs. Keyboard shortcuts, drag and drop, and menus differ from the Mac app.
- Android and Mac save preferences separately. Resetting Android settings keeps verse notes, lists, and saved marking styles.
- The automated tests check Anki package structure and database contents. Import in an external Anki client and physical printer output require separate testing.

## Data and licenses

The code follows the repository’s [MIT license](../LICENSE). The Bible texts, Treasury and KJV Strong’s alignment are public domain. The adapted Open Scriptures Strong’s dictionary is licensed separately under CC BY-SA 4.0. Full attribution and changes are in [the dictionary notice](../Resources/Strongs/ABOUT%20STRONG'S%20NUMBERS.txt). See also [translations](../Resources/Translations/ABOUT%20THESE%20TRANSLATIONS.txt) and [the Treasury](../Resources/TSK/ABOUT%20THE%20TREASURY.txt). The app includes the notices under Help and credits.
