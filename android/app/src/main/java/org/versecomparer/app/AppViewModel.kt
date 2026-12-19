package org.versecomparer.app

import android.app.Application
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.util.Log
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.text.AnnotatedString
import androidx.core.content.edit
import androidx.documentfile.provider.DocumentFile
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import java.io.File
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.versecomparer.core.*
import org.versecomparer.core.AppDefaults
import org.versecomparer.core.AppFailure
import org.versecomparer.core.Bible
import org.versecomparer.core.BibleLoader
import org.versecomparer.core.CompareBy
import org.versecomparer.core.Comparer
import org.versecomparer.core.Comparison
import org.versecomparer.core.ComparisonUnit
import org.versecomparer.core.Documents
import org.versecomparer.core.Options
import org.versecomparer.core.OptionsJson
import org.versecomparer.core.VerseLimit
import org.versecomparer.core.WordList
import org.versecomparer.core.rawValueOf

/** The verse list as checked while typing: how many references and verses it selects, and lines that can't be read. */
data class ListCheck(val references: Int, val verses: Int, val duplicates: Int, val errors: List<String>, val lines: List<String> = emptyList())

/** App state. The verse list and settings are saved whenever they change, under the macOS app's names. */
class AppViewModel(application: Application) : AndroidViewModel(application) {
    private val context: Context get() = getApplication()
    private val prefs = application.getSharedPreferences("settings", Context.MODE_PRIVATE)
    val backgrounds = BackgroundStore(application)
    private val renderer = Renderer(application.cacheDir, backgrounds)
    private val previewFolder = File(application.cacheDir, "previews")

    private object Key {
        const val INPUT = "verseList"
        const val OPTIONS = "exportOptions"
        const val FORMAT = "exportFormat"
        const val FILENAME = "exportFilename"
        const val CONTENT = "exportContent"
        const val AUTO_COMPARE = "autoCompare"
        const val COMPARE_BY = "compareBy"
        const val LONGEST_PHRASE_MINIMUM = "longestPhraseMinimum"
        const val BUILT_IN_WORD_LISTS_ADDED = "builtInWordListsAdded"
        const val LIMIT_VERSES = "limitVerses"
        const val VERSE_LIMIT = "verseLimit"
        const val LIMIT_COMPARES_WHOLE_LIST = "limitComparesWholeList"
        const val BIBLE_FOLDER = "bibleFolder"
        /** Everything Restore Default Settings resets. The verse list is the user's content, so it is kept. */
        val resettable = listOf(OPTIONS, FORMAT, FILENAME, CONTENT, AUTO_COMPARE, COMPARE_BY, LONGEST_PHRASE_MINIMUM, LIMIT_VERSES, VERSE_LIMIT, LIMIT_COMPARES_WHOLE_LIST, BIBLE_FOLDER)
    }

    // Saved settings. Each setter saves and re-renders or re-compares as needed.

    var settingsTab: String
        get() = prefs.getString("tab", null) ?: "Export"
        set(value) { prefs.edit { putString("tab", value) } }
    private val advancedState = mutableStateOf(prefs.getBoolean("advanced", false))
    var advanced: Boolean
        get() = advancedState.value
        set(value) { advancedState.value = value; prefs.edit { putBoolean("advanced", value) } }

    private val inputState = mutableStateOf(prefs.getString(Key.INPUT, null) ?: AppDefaults.DEFAULT_INPUT)
    var input: String
        get() = inputState.value
        set(value) {
            if (value == inputState.value) return
            checkpoint("input")
            inputState.value = value
            schedulePersistence()
            inputChanged()
        }

    private val optionsState = mutableStateOf(loadOptions())
    var options: Options
        get() = optionsState.value
        set(value) {
            if (value == optionsState.value) return
            checkpoint("options")
            optionsState.value = value
            compareSettingsChanged()
            schedulePersistence()
            refresh()
        }
    fun updateOptions(transform: (Options) -> Options) { options = transform(options) }

    private val contentState = mutableStateOf(ExportContent.saved(prefs.getString(Key.CONTENT, null)))
    /** Switching content keeps the format when the new content offers it, otherwise uses its first format. */
    var content: ExportContent
        get() = contentState.value
        set(value) {
            if (value == contentState.value) return
            checkpoint("output")
            contentState.value = value
            prefs.edit { putString(Key.CONTENT, value.label) }
            // The renderers make a PDF into flash cards with this option, which follows the content.
            val cards = value == ExportContent.FLASHCARDS
            if (options.flashcards != cards) optionsState.value = options.copy(flashcards = cards)
            compareSettingsChanged()
            schedulePersistence()
            if (format in value.formats) refresh() else format = value.formats[0]
        }

    private val formatState = mutableStateOf(
        ExportKind.entries.firstOrNull { it.label == prefs.getString(Key.FORMAT, null) }?.takeIf { it in contentState.value.formats } ?: contentState.value.formats[0]
    )
    var format: ExportKind
        get() = formatState.value
        set(value) {
            if (value == formatState.value) return
            checkpoint("output")
            formatState.value = value
            prefs.edit { putString(Key.FORMAT, value.label) }
            refresh()
        }

    private val filenameState = mutableStateOf(prefs.getString(Key.FILENAME, null) ?: AppDefaults.DEFAULT_FILENAME)
    var filename: String
        get() = filenameState.value
        set(value) { checkpoint("name"); filenameState.value = value; prefs.edit { putString(Key.FILENAME, value) } }

    private val limitVersesState = mutableStateOf(prefs.getBoolean(Key.LIMIT_VERSES, false))
    /** Compare only the first [verseLimit] verses of the list (after duplicates are removed). */
    var limitVerses: Boolean
        get() = limitVersesState.value
        set(value) { checkpoint("limit"); limitVersesState.value = value; prefs.edit { putBoolean(Key.LIMIT_VERSES, value) }; compareSettingsChanged() }

    private val verseLimitState = mutableIntStateOf(prefs.getInt(Key.VERSE_LIMIT, AppDefaults.DEFAULT_VERSE_LIMIT).takeIf { it in 1..AppDefaults.MAXIMUM_VERSE_LIMIT } ?: AppDefaults.DEFAULT_VERSE_LIMIT)
    var verseLimit: Int
        get() = verseLimitState.intValue
        set(value) {
            val clamped = value.coerceIn(1, AppDefaults.MAXIMUM_VERSE_LIMIT)
            if (clamped == verseLimitState.intValue) return
            checkpoint("limit")
            verseLimitState.intValue = clamped
            prefs.edit { putInt(Key.VERSE_LIMIT, clamped) }
            if (limitVerses) compareSettingsChanged()
        }

    private val limitComparesWholeListState = mutableStateOf(prefs.getBoolean(Key.LIMIT_COMPARES_WHOLE_LIST, false))
    /** With a limit on: compare every verse of the list but output only the first [verseLimit]. */
    var limitComparesWholeList: Boolean
        get() = limitComparesWholeListState.value
        set(value) {
            checkpoint("limit")
            limitComparesWholeListState.value = value
            prefs.edit { putBoolean(Key.LIMIT_COMPARES_WHOLE_LIST, value) }
            if (limitVerses) compareSettingsChanged()
        }

    private val autoCompareState = mutableStateOf(prefs.getBoolean(Key.AUTO_COMPARE, false))
    /** Re-compare shortly after the verse list stops changing. Off by default, so half-written references don't show errors. */
    var autoCompare: Boolean
        get() = autoCompareState.value
        set(value) {
            checkpoint("auto")
            autoCompareState.value = value
            prefs.edit { putBoolean(Key.AUTO_COMPARE, value) }
            // Turning it off brings back the last comparison's preview while the list differs.
            if (!value && input != comparedInput) refresh()
            scheduleAutoCompare()
        }

    private val longestPhraseMinimumState = mutableIntStateOf(prefs.getInt(Key.LONGEST_PHRASE_MINIMUM, 2).takeIf { it in ComparisonUnit.PHRASE_LENGTHS } ?: 2)
    /** The shortest shared run that counts when comparing longest phrases. */
    var longestPhraseMinimum: Int
        get() = longestPhraseMinimumState.intValue
        set(value) {
            val clamped = Comparison.clampedLength(value)
            if (clamped == longestPhraseMinimumState.intValue) return
            checkpoint("length")
            longestPhraseMinimumState.intValue = clamped
            prefs.edit { putInt(Key.LONGEST_PHRASE_MINIMUM, clamped) }
            compareSettingsChanged()
        }

    val activeUnit: ComparisonUnit get() = if (options.markPhrases == true ||
        content == ExportContent.FLASHCARDS && options.needsPhraseCards ||
        content == ExportContent.CONCORDANCE && options.concordanceOfPhrases == true)
        ComparisonUnit.LongestPhrases(longestPhraseMinimum) else ComparisonUnit.Words
    val activeLimit: VerseLimit? get() = if (limitVerses) VerseLimit(verseLimit, limitComparesWholeList) else null

    // Working state.

    var status by mutableStateOf("Loading the bundled KJV…")
        private set
    var error by mutableStateOf("")
        private set
    var warnings by mutableStateOf(emptyList<String>())
        private set
    var busy by mutableStateOf(false)
        private set
    var comparison by mutableStateOf<Comparison?>(null)
        private set
    var comparedInput by mutableStateOf("")
        private set
    private var comparedLimit by mutableStateOf<VerseLimit?>(null)
    private var comparedUnit by mutableStateOf<ComparisonUnit>(ComparisonUnit.Words)
    /** Bumped for every new comparison, so outputs rendered from an older one never match. */
    var comparisonId by mutableIntStateOf(0)
        private set
    /** How many verses the last comparison's list selected before the limit, for the slider's range. */
    var selectedCount by mutableIntStateOf(0)
        private set
    var listCheck by mutableStateOf<ListCheck?>(null)
        private set
    var preview by mutableStateOf<Preview?>(null)
        private set
    var bibleLabel by mutableStateOf("Loading…")
        private set
    var usingBundledBible by mutableStateOf(true)
        private set

    var bible by mutableStateOf<Bible?>(null)
        private set
    var translation by mutableStateOf(Translation.entries.find { it.name == prefs.getString("translation", null) } ?: Translation.KJV)
        private set
    val isKjv get() = usingBundledBible && translation == Translation.KJV
    val matching get() = options.wordMatching.takeIf { it != WordMatching.STRONGS || isKjv } ?: WordMatching.EXACT
    private fun asset(path: String) = context.assets.open(path).bufferedReader().use { it.readText() }
    val quizLists by lazy {
        listOf("Beginner", "Junior", "Intermediate", "Experienced").associateWith { level ->
            asset("Verse Lists/BQ 2027/$level.txt").trim()
        }
    }
    private val strongs by lazy { Strongs(asset("Strongs/KJV Strongs.json"), asset("Strongs/Strongs Lexicon.json")) }
    val treasury by lazy { Treasury(context.assets.open("TSK/TSK.bin").use { it.readBytes() }) }
    var search: Lazy<BibleSearch>? = null
        private set
    private var comparesAfterLoading = true

    val ready: Boolean get() = comparison != null && input == comparedInput && activeLimit == comparedLimit && activeUnit == comparedUnit && matching == comparison?.matching && !busy
    /** Whether the preview shows the last comparison. Without automatic comparing, edits keep it on screen until compared again. */
    val showsComparison: Boolean get() = comparison != null && (input == comparedInput || !autoCompare)
    /** Whether the list has been edited since it was compared, so the compared list can be put back. */
    val canRestoreComparedList: Boolean get() = comparison != null && input != comparedInput && !busy

    private var operationJob: Job? = null
    private var renderJob: Job? = null
    private var listCheckJob: Job? = null
    private var autoCompareJob: Job? = null
    private var limitJob: Job? = null
    private var persistenceJob: Job? = null

    private fun loadOptions(): Options {
        val saved = prefs.getString(Key.OPTIONS, null)?.let(OptionsJson::decodingWithDefaults) ?: Options()
        val oldPhrases = prefs.getString(Key.COMPARE_BY, null) == CompareBy.LONGEST_PHRASES.rawValue
        return saved.copy(markWords = if (saved.markPhrases == null && oldPhrases) false else saved.markWords,
            markPhrases = saved.markPhrases ?: oldPhrases, concordanceOfPhrases = saved.concordanceOfPhrases ?: oldPhrases,
            flashcards = ExportContent.saved(prefs.getString(Key.CONTENT, null)) == ExportContent.FLASHCARDS)
    }

    // Bible

    /**
     * Loads the bundled KJV (`folder` null) or a chosen folder. A chosen folder is remembered only once it
     * loads; a remembered one that no longer loads is forgotten in favor of the bundled KJV.
     */
    private fun load(folder: Uri?, remembered: Boolean = false, statusPrefix: String = "") {
        operationJob?.cancel()
        renderJob?.cancel()
        busy = true
        error = ""
        warnings = emptyList()
        search = null
        sampleComparison = null
        bible = null
        listCheckJob?.cancel()
        listCheck = null
        comparison = null
        comparedInput = ""
        clearOutput()
        status = if (folder == null) "Loading ${translation.name}…" else "Loading the Bible folder…"
        operationJob = viewModelScope.launch {
            val started = System.nanoTime()
            val result = withContext(Dispatchers.Default) {
                runCatching { if (folder == null) BibleFiles.bundled(context, translation) else BibleLoader.load(BibleFiles.folder(context, folder)) }
            }
            Log.i(TAG, "Bible loaded in ${(System.nanoTime() - started) / 1_000_000} ms")
            ensureActive()
            busy = false
            result.onSuccess { loaded ->
                val edition = translation
                search = lazy {
                    if (folder == null) context.assets.open("${edition.name}.search").buffered().let { java.io.DataInputStream(it) }.use { BibleSearch(loaded, it) }
                    else BibleSearch(loaded)
                }
                bible = loaded
                usingBundledBible = folder == null
                bibleLabel = if (folder == null) translation.name else BibleFiles.folderName(context, folder)
                if (folder != null && !remembered) rememberBibleFolder(folder)
                status = statusPrefix + "${loaded.verses.size} verses · ${loaded.books.size} books · offline"
                scheduleListCheck()
                if (comparesAfterLoading) {
                    comparesAfterLoading = false
                    if (input.isNotBlank()) compare()
                }
            }.onFailure { failure ->
                if (folder != null) forgetBibleFolder(folder)
                if (folder != null && remembered) {
                    load(null, statusPrefix = UNAVAILABLE_NOTE)
                    return@launch
                }
                error = message(failure)
                status = "Bible loading failed."
                bibleLabel = "Choose Bible folder…"
            }
        }
    }

    /** Loads a folder chosen with the system picker; the comparison is redone with it if there was one. */
    fun chooseBibleFolder(tree: Uri) {
        // Keeps access across restarts; a provider that doesn't offer it still works until then.
        try {
            context.contentResolver.takePersistableUriPermission(tree, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } catch (_: SecurityException) {
        }
        comparesAfterLoading = true
        load(tree)
    }

    /** Goes back to the bundled KJV from a chosen folder, which is then no longer remembered. */
    fun useBundledBible() = changeTranslation(Translation.KJV)
    fun changeTranslation(value: Translation) {
        if (usingBundledBible && translation == value && bible != null) return
        translation = value
        prefs.edit { putString("translation", value.name) }
        prefs.getString(Key.BIBLE_FOLDER, null)?.let { forgetBibleFolder(Uri.parse(it)) }
        comparesAfterLoading = true
        load(null)
    }

    private fun rememberBibleFolder(folder: Uri) {
        val previous = prefs.getString(Key.BIBLE_FOLDER, null)
        if (previous != null && previous != folder.toString()) releasePermission(Uri.parse(previous))
        prefs.edit { putString(Key.BIBLE_FOLDER, folder.toString()) }
    }

    private fun forgetBibleFolder(folder: Uri) {
        if (prefs.getString(Key.BIBLE_FOLDER, null) == folder.toString()) prefs.edit { remove(Key.BIBLE_FOLDER) }
        releasePermission(folder)
    }

    private fun releasePermission(folder: Uri) {
        try {
            context.contentResolver.releasePersistableUriPermission(folder, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } catch (_: SecurityException) {
        }
    }

    // Comparing

    /** Checks the list a moment after typing stops, off the main thread. */
    private fun scheduleListCheck() {
        listCheckJob?.cancel()
        val bible = bible ?: run { listCheck = null; return }
        val source = input
        listCheckJob = viewModelScope.launch {
            delay(300)
            val checked = withContext(Dispatchers.Default) {
                val selection = bible.select(source)
                val seen = hashSetOf<String>()
                val lines = source.lineSequence().take(200).mapIndexedNotNull { i, line ->
                    if (line.isBlank()) return@mapIndexedNotNull null
                    val row = bible.select(line)
                    val total = row.verses.size
                    val added = row.verses.count { seen.add(it.reference) }
                    val label = when {
                        row.errors.isNotEmpty() -> row.errors.first().substringAfter(": ")
                        added == 0 -> "already listed"
                        added < total -> "$added new of $total"
                        added == 1 -> "1 verse"
                        else -> "$total verses"
                    }
                    "${i+1}. ${line.take(50)} · $label"
                }.toList()
                ListCheck(selection.references, selection.verses.size, selection.duplicates, selection.errors, lines)
            }
            if (input == source) listCheck = checked
        }
    }

    fun compare() = compareInput(input)

    private fun compareInput(source: String) {
        val bible = bible ?: return
        if (busy) return
        operationJob?.cancel()
        val current = input
        val mode = matching
        val limit = activeLimit
        val unit = activeUnit
        busy = true
        error = ""
        warnings = emptyList()
        status = "Comparing…"
        operationJob = viewModelScope.launch {
            val result = try {
                withContext(Dispatchers.Default) {
                    Comparer.compare(bible, source, limit, unit, mode, if (mode == WordMatching.STRONGS) strongs else null)
                }
            } catch (e: Exception) {
                ensureActive()
                busy = false
                error = message(e)
                return@launch
            }
            busy = false
            if (input != current) {
                status = if (autoCompare) "Comparing…" else "Input changed. Compare again."
                scheduleAutoCompare()
                return@launch
            }
            val compared = result.comparison
            if (compared == null) {
                error = result.error.orEmpty()
                return@launch
            }
            clearOutput()
            comparison = compared
            comparisonId++
            comparedInput = source
            comparedLimit = limit
            comparedUnit = unit
            selectedCount = result.selection.verses.size
            status = result.status
            refresh()
            // The limit may have changed while this compare ran.
            compareSettingsChanged()
        }
    }

    /** Puts back the verse list as it was last compared, discarding edits since. */
    fun restoreComparedList() {
        if (canRestoreComparedList) input = comparedInput
    }

    /** Re-compares with a new verse limit or comparison unit, once the slider settles. */
    private fun compareSettingsChanged() {
        limitJob?.cancel()
        if (comparison == null || (activeLimit == comparedLimit && activeUnit == comparedUnit && matching == comparison?.matching)) return
        limitJob = viewModelScope.launch {
            delay(250)
            while (busy) delay(100)
            if (comparison != null) compareInput(if (autoCompare) input else comparedInput)
        }
    }

    private fun inputChanged() {
        scheduleListCheck()
        if (input == comparedInput) { autoCompareJob?.cancel(); refresh(); return }
        if (error.isNotEmpty()) error = ""
        // Without automatic comparing the last comparison's preview (and its page warnings) stays up.
        if (!autoCompare) return
        renderJob?.cancel()
        if (warnings.isNotEmpty()) warnings = emptyList()
        scheduleAutoCompare()
    }

    private fun scheduleAutoCompare() {
        autoCompareJob?.cancel()
        if (!autoCompare || input == comparedInput) return
        autoCompareJob = viewModelScope.launch {
            delay(700)
            // Wait out a Bible load, export or earlier compare, which compare() would otherwise skip.
            while (busy) delay(150)
            if (input != comparedInput) compare()
        }
    }

    // Previews

    private data class Slot(val content: ExportContent, val format: ExportKind)
    private data class RenderKey(val comparison: Int, val options: Options, val slot: Slot)
    private class Cached(val key: RenderKey, val output: RenderOutput)
    /** Each content and format's last output, so switching back, or undoing an edit, reuses it. */
    private val cachedPreviews = LinkedHashMap<Slot, Cached>()
    private var previewCounter = 0

    /** Re-renders the preview for the current format, debounced so rapid setting changes render once. */
    fun refresh() {
        renderJob?.cancel()
        if (error.isNotEmpty()) error = ""
        val comparison = comparison ?: return
        if (!showsComparison || !validOptions() || comparison.unit != activeUnit || comparison.matching != matching) return
        val slot = Slot(content, format)
        val key = RenderKey(comparisonId, options, slot)
        cachedPreviews[slot]?.takeIf { it.key == key }?.let { show(it.output); return }
        val options = options
        renderJob = viewModelScope.launch {
            delay(200)
            // A new file per render, so a PDF the preview still has open is never overwritten.
            val file = File(previewFolder, "preview-${++previewCounter}.pdf")
            val result = withContext(Dispatchers.Default) {
                val job = coroutineContext.job
                runCatching { renderer.preview(comparison, options, slot.content, slot.format, file) { !job.isActive } }
            }
            ensureActive()
            result.onSuccess { output ->
                if (cachedPreviews.size >= 3 && slot !in cachedPreviews) cachedPreviews.remove(cachedPreviews.keys.first())
                cachedPreviews[slot] = Cached(key, output)
                show(output)
                deleteUnusedPreviews()
            }.onFailure { preview = null; error = message(it) }
        }
    }

    private fun show(output: RenderOutput) {
        if (preview != output.preview) preview = output.preview
        warnings = output.overflowing
    }

    /** Drops every format's output; used when the comparison itself changes. */
    private fun clearOutput() {
        cachedPreviews.clear()
        preview = null
        deleteUnusedPreviews()
    }

    private fun deleteUnusedPreviews() {
        val kept = cachedPreviews.values.mapNotNull { (it.output.preview as? Preview.Pdf)?.file }.toSet()
        previewFolder.listFiles()?.filter { it !in kept }?.forEach { it.delete() }
    }

    private fun validOptions(): Boolean {
        val sizes = when (format) {
            ExportKind.HTML -> listOf(options.htmlSize)
            ExportKind.PNG, ExportKind.SVG, ExportKind.PDF -> if (content == ExportContent.FLASHCARDS) listOf(options.pdfFrontSize, options.pdfBackSize) else listOf(options.pdfSize)
            ExportKind.RTF -> listOf(options.rtfSize)
            ExportKind.ANKI -> listOf(options.ankiFrontSize, options.ankiBackSize)
            ExportKind.CSV -> emptyList()
        }
        if (sizes.all { it.isFinite() && it in Options.TEXT_SIZE_RANGE }) return true
        error = "Text sizes must be between 6 and 576 points."
        return false
    }

    private var sampleComparison: Triple<ComparisonUnit, Bible, Comparison>? = null
    /**
     * John 1:1 compared with Genesis 1:1 (so it has words used once, twice and three times, and a shared
     * phrase), marked with the current settings by the same code as the exports. Null when the loaded
     * Bible lacks those verses.
     */
    fun markingSample(): AnnotatedString? {
        val bible = bible ?: return null
        val unit = activeUnit
        val comparison = sampleComparison?.takeIf { it.first == unit && it.second === bible }?.third ?: run {
            val verses = bible.select(AppDefaults.SAMPLE_REFERENCES).verses
            if (verses.size != 2) return null
            Comparison(verses, unit = unit).also { sampleComparison = Triple(unit, bible, it) }
        }
        val documents = Documents(comparison, options)
        return StyledText.runs(documents, documents.verse(1), 14.0)
    }

    // Export

    /** The suggested file name; a concordance adds " Concordance". */
    val exportFileName: String get() {
        val name = deckName
        return (if (content == ExportContent.CONCORDANCE) if (options.concordanceOfPhrases == true) "$name Phrase Index" else "$name Word Index" else name) + "." + format.extension
    }
    private val deckName: String get() = filename.trim().ifEmpty { AppDefaults.DEFAULT_FILENAME }

    /** Saves the current content and format to a file the user chose with the system's save dialog. */
    fun export(destination: Uri) {
        val comparison = comparison ?: return
        if (!ready || !validOptions()) return
        val selectedContent = content
        val selected = format
        val options = options
        val deckName = deckName
        val key = RenderKey(comparisonId, options, Slot(selectedContent, selected))
        val cached = cachedPreviews[key.slot]?.takeIf { it.key == key }?.output
        busy = true
        error = ""
        status = "Creating ${selected.label}…"
        viewModelScope.launch {
            val result = withContext(Dispatchers.IO) {
                runCatching {
                    val (bytes, overflow) = cached?.bytes?.let { it to cached.overflowing }
                        ?: renderer.export(comparison, options, selectedContent, selected, deckName)
                    context.contentResolver.openOutputStream(destination, "wt")?.use { it.write(bytes) } ?: throw AppFailure("The file can't be written.")
                    overflow
                }
            }
            busy = false
            result.onSuccess { overflow ->
                warnings = overflow
                status = "Saved ${DocumentFile.fromSingleUri(context, destination)?.name ?: exportFileName}"
            }.onFailure {
                error = message(it)
                status = "Export failed. Adjust settings and retry."
            }
        }
    }

    fun exportPages(tree: Uri) {
        val source = comparison ?: return
        if (!ready || !format.images) return
        val target = format
        val settings = options
        val kind = content
        val name = exportFileName.substringBeforeLast('.').replace('/', '_').take(120)
        busy = true
        status = "Creating ${target.label} pages…"
        viewModelScope.launch {
            val result = withContext(Dispatchers.IO) {
                runCatching {
                    val painter = renderer.painter(source, settings, kind, target)
                    val root = DocumentFile.fromTreeUri(context, tree) ?: throw AppFailure("Choose a writable folder.")
                    var subfolder = name
                    var n = 2
                    while (root.findFile(subfolder) != null) subfolder = "$name (${n++})"
                    val folder = root.createDirectory(subfolder) ?: throw AppFailure("Cannot create folder.")
                    for (i in painter.layout.pages.indices) {
                        val page = folder.createFile(target.mimeType, painter.name(name, i, target))
                            ?: throw AppFailure("Cannot create page ${i+1}.")
                        context.contentResolver.openOutputStream(page.uri, "wt")?.use { painter.image(i, target, it) }
                            ?: throw AppFailure("Could not write page ${i+1}.")
                    }
                    "Saved ${painter.layout.pages.size} images in $subfolder"
                }
            }
            busy = false
            result.onSuccess { status = it }.onFailure { error = message(it); status = "Image export failed." }
        }
    }

    fun print(activity: android.app.Activity) {
        val source = comparison ?: return
        if (!ready) return
        val kind = content
        val settings = options
        val name = deckName
        busy = true
        viewModelScope.launch {
            val result = withContext(Dispatchers.Default) { runCatching { renderer.painter(source, settings, kind, ExportKind.PDF) } }
            busy = false
            result.onSuccess {
                if (!activity.isFinishing && !activity.isDestroyed) printPages(activity, name, it)
            }.onFailure { error = message(it) }
        }
    }

    // Word lists

    private fun nextColor(lists: List<WordList>) = WordList.defaultColors[lists.size % WordList.defaultColors.size]

    private fun missingBuiltInLists(present: List<WordList>): List<WordList> {
        val names = present.mapNotNull { it.builtIn }.toSet()
        val added = mutableListOf<WordList>()
        for (name in WordList.builtInNames) {
            if (name in names) continue
            BuiltInWordLists.load(context, name, nextColor(present + added))?.let(added::add)
        }
        return added
    }

    val missingBuiltInWordLists: Boolean get() = !options.wordLists.mapNotNull { it.builtIn }.toSet().containsAll(WordList.builtInNames)

    /** Adds the built-in lists (switched off), skipping any already present. */
    fun addBuiltInWordLists() = updateOptions { it.copy(wordLists = it.wordLists + missingBuiltInLists(it.wordLists)) }

    /** Adds a list, in the next standard highlighter color. */
    fun addWordList(name: String, entries: List<String> = emptyList()): String {
        val list = WordList(name, entries, nextColor(options.wordLists))
        updateOptions { it.copy(wordLists = it.wordLists + list) }
        return list.id
    }

    fun updateWordList(id: String, transform: (WordList) -> WordList) =
        updateOptions { options -> options.copy(wordLists = options.wordLists.map { if (it.id == id) transform(it) else it }) }

    /** Adds each text file as a list named after it; with `sharingOneColor`, every list after the first shares the first's color. */
    fun addWordLists(files: List<Uri>, sharingOneColor: Boolean) {
        viewModelScope.launch {
            var leader: String? = null
            for (file in files) {
                val result = withContext(Dispatchers.IO) { runCatching { readWordList(file) } }
                result.onSuccess { (name, entries) ->
                    val id = addWordList(name, entries)
                    leader?.let { if (sharingOneColor) shareColor(id, it) }
                    if (leader == null) leader = id
                }.onFailure { error = message(it) }
            }
        }
    }

    private fun readWordList(file: Uri): Pair<String, List<String>> {
        val document = DocumentFile.fromSingleUri(context, file)
        val fileName = document?.name ?: "Word list"
        if ((document?.length() ?: 0) > WordList.MAXIMUM_FILE_SIZE) throw AppFailure("“$fileName” is larger than 5 MB, too big for a word list.")
        val bytes = context.contentResolver.openInputStream(file)?.use { it.readLimited(WordList.MAXIMUM_FILE_SIZE) } ?: throw AppFailure("“$fileName” can't be read.")
        // UTF-8, or Latin-1 for older text files.
        val text = try {
            Charsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(bytes)).toString()
        } catch (_: CharacterCodingException) {
            String(bytes, Charsets.ISO_8859_1)
        }
        val entries = WordList.entries(text)
        if (entries.isEmpty()) throw AppFailure("“$fileName” has no words in it.")
        return fileName.substringBeforeLast('.') to entries
    }

    /** Makes list `id` highlight in `leader`'s color; lists already sharing `id`'s color follow, so links never chain. */
    fun shareColor(id: String, leader: String) {
        if (id == leader) return
        val leaderList = options.wordLists.firstOrNull { it.id == leader } ?: return
        val root = leaderList.sharesColorWith ?: leader
        updateOptions { options ->
            options.copy(wordLists = options.wordLists.map { list ->
                if (list.id == id || list.sharesColorWith == id) list.copy(sharesColorWith = if (list.id == root) null else root) else list
            })
        }
    }

    /** Gives list `id` its own color again, starting from the shared one. */
    fun useOwnColor(id: String) {
        val index = options.wordLists.indexOfFirst { it.id == id }
        if (index < 0) return
        val (color, opacity) = options.highlightColor(index)
        updateWordList(id) { it.copy(color = color, opacity = opacity, colorStyle = options.listLeader(index).colorStyle, sharesColorWith = null) }
    }

    /** Removes a list; lists that shared its color keep that color as their own. */
    fun removeWordList(id: String) {
        val removed = options.wordLists.firstOrNull { it.id == id } ?: return
        updateOptions { options ->
            options.copy(wordLists = options.wordLists.filter { it.id != id }.map {
                if (it.sharesColorWith == id) it.copy(color = removed.color, opacity = removed.opacity, colorStyle = removed.colorStyle, sharesColorWith = null) else it
            })
        }
    }

    // Backgrounds

    fun setBackground(image: Uri, back: Boolean) {
        viewModelScope.launch {
            val result = withContext(Dispatchers.IO) { runCatching { backgrounds.import(context, image) } }
            result.onSuccess { name ->
                updateOptions { if (back) it.copy(backBackgroundImage = name) else it.copy(backgroundImage = name) }

            }.onFailure { error = message(it) }
        }
    }

    fun removeBackground(back: Boolean) {
        updateOptions { if (back) it.copy(backBackgroundImage = null) else it.copy(backgroundImage = null) }

    }

    // Settings

    /** Restores every setting to its default, including the bundled KJV; the verse list and word lists are kept. */
    fun restoreDefaults() {
        checkpoint("defaults")
        advanced = false
        settingsTab = "Export"
        val lists = options.wordLists
        prefs.getString(Key.BIBLE_FOLDER, null)?.let { releasePermission(Uri.parse(it)) }
        prefs.edit { Key.resettable.forEach(::remove) }
        optionsState.value = Options(wordLists = lists, verseNotes = options.verseNotes, markPhrases = false, concordanceOfPhrases = false)
        contentState.value = ExportContent.VERSES
        formatState.value = ExportKind.HTML
        filenameState.value = AppDefaults.DEFAULT_FILENAME
        limitVersesState.value = false
        verseLimitState.intValue = AppDefaults.DEFAULT_VERSE_LIMIT
        limitComparesWholeListState.value = false
        autoCompareState.value = false
        prefs.edit { remove("translation") }
        longestPhraseMinimumState.intValue = 2
        schedulePersistence()
        if (!isKjv) {
            translation = Translation.KJV
            comparesAfterLoading = true
            load(null, statusPrefix = "Settings restored to defaults · ")
        } else {
            status = "Settings restored to defaults."
            compareSettingsChanged()
            refresh()
        }
    }

    /** Coalesces rapid typing and slider moves into one settings write. */
    private fun schedulePersistence() {
        persistenceJob?.cancel()
        persistenceJob = viewModelScope.launch {
            delay(350)
            save()
        }
    }

    private fun save() {
        val json = OptionsJson.encode(options)
        prefs.edit { putString(Key.INPUT, input); putString(Key.OPTIONS, json) }
    }

    override fun onCleared() {
        save()
        super.onCleared()
    }

    private data class Snapshot(val input: String, val options: Options, val content: ExportContent, val format: ExportKind,
        val filename: String, val limit: Boolean, val count: Int, val whole: Boolean, val minimum: Int, val automatic: Boolean)
    private fun snapshot() = Snapshot(input, options, content, format, filename, limitVerses, verseLimit,
        limitComparesWholeList, longestPhraseMinimum, autoCompare)
    private val past = androidx.compose.runtime.mutableStateListOf<Snapshot>()
    private val future = androidx.compose.runtime.mutableStateListOf<Snapshot>()
    val canUndo get() = past.isNotEmpty()
    val canRedo get() = future.isNotEmpty()
    private var restoring = false
    private var previousEdit = ""
    private var editTime = 0L
    private fun checkpoint(edit: String) {
        if (restoring) return
        val now = android.os.SystemClock.elapsedRealtime()
        if (edit != previousEdit || now - editTime > 450) {
            if (past.size >= 40) past.removeAt(0)
            past.add(snapshot())
        }
        future.clear()
        previousEdit = edit
        editTime = now
    }

    fun undo(redo: Boolean = false) {
        val source = if (redo) future else past
        if (source.isEmpty() || busy) return
        (if (redo) past else future).add(snapshot())
        val state = source.removeAt(source.lastIndex)
        val changed = input != state.input
        previousEdit = ""
        restoring = true
        try {
            input = state.input
            content = state.content
            format = state.format
            options = state.options
            filename = state.filename
            limitVerses = state.limit
            verseLimit = state.count
            limitComparesWholeList = state.whole
            longestPhraseMinimum = state.minimum
            autoCompare = state.automatic
        } finally { restoring = false }
        if (changed && input.isNotBlank() && input != comparedInput) compare()
    }

    fun replaceList(text: String) {
        previousEdit = ""
        input = text
        previousEdit = ""
        if (text.isNotBlank()) compare()
    }

    fun note(reference: String, text: String) {
        val next = if (text.isBlank()) options.verseNotes - reference else options.verseNotes + (reference to text.trim())
        options = options.copy(verseNotes = next)
    }

    val styles = androidx.compose.runtime.mutableStateMapOf<String, Options>().apply {
        prefs.all.filterKeys { it.startsWith("style/") }.forEach { (k, v) ->
            OptionsJson.decodingWithDefaults(v.toString())?.let { put(k.removePrefix("style/"), it) }
        }
    }
    fun saveStyle(name: String) {
        val style = Options().withMarking(options)
        styles[name] = style
        prefs.edit { putString("style/$name", OptionsJson.encode(style)) }
    }
    fun deleteStyle(name: String) {
        styles.remove(name)
        prefs.edit { remove("style/$name") }
    }

    var recent by mutableStateOf(prefs.getString("recent", "").orEmpty().lines().filter { it.isNotBlank() })
        private set
    var listFile by mutableStateOf<Uri?>(null)
        private set
    fun listFileReset() { listFile = null; studyUri = null; studyCreated = null }
    fun clearRecent() { recent = emptyList(); prefs.edit { remove("recent") } }
    fun listDocument(uri: Uri, write: Boolean) {
        if (busy) return
        busy = true
        val text = input
        viewModelScope.launch {
            val result = withContext(Dispatchers.IO) {
                runCatching {
                    val resolver = context.contentResolver
                    val name = DocumentFile.fromSingleUri(context, uri)?.name ?: "Verse list"
                    val opened = if (write) {
                        resolver.openOutputStream(uri, "wt")?.use { it.write(text.toByteArray()) } ?: throw AppFailure("Cannot write $name")
                        null
                    } else {
                        resolver.openInputStream(uri)?.use { it.readLimited(5_000_000).decodeToString(throwOnInvalidSequence = true).removePrefix("\uFEFF") }
                            ?: throw AppFailure("Cannot read $name")
                    }
                    try {
                        resolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                    } catch (_: SecurityException) {
                        try { resolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION) } catch (_: SecurityException) {}
                    }
                    name to opened
                }
            }
            busy = false
            result.onSuccess { (name, opened) ->
                listFileReset()
                listFile = uri
                recent = (listOf("$uri\t$name") + recent.filterNot { it.substringBefore('\t') == uri.toString() }).take(8)
                if (opened != null) replaceList(opened) else status = "Saved $name"
            }.onFailure { e ->
                error = message(e)
                if (!write) recent = recent.filterNot { it.substringBefore('\t') == uri.toString() }
            }
            prefs.edit { putString("recent", recent.joinToString("\n")) }
        }
    }

    fun report(message: String) { error = message }

    private var studyCreated: java.util.Date? = null
    var studyUri by mutableStateOf<Uri?>(null)
        private set
    fun studyDocument(uri: Uri, write: Boolean) {
        if (busy) return
        val loaded = bible ?: return
        val state = snapshot()
        val source = if (usingBundledBible) translation.name else null
        val folder = if (source == null) bibleLabel else null
        busy = true
        error = ""
        status = if (write) "Saving study…" else "Opening study…"
        viewModelScope.launch {
            val result = withContext(Dispatchers.IO) {
                runCatching {
                    val resolver = context.contentResolver
                    if (write) {
                        val refs = loaded.select(state.input).verses.mapTo(hashSetOf()) { it.reference }
                        val o = state.options.copy(verseNotes = state.options.verseNotes.filterKeys { it in refs })
                        val images = listOfNotNull(o.backgroundImage, o.backBackgroundImage).associateWith {
                            backgrounds.file(it)?.readBytes() ?: throw AppFailure("Missing background image.")
                        }
                        val file = StudyFile(state.input, source, folder, o,
                            if (state.content == ExportContent.CONCORDANCE) "Word index (concordance)" else state.content.label,
                            if (state.format == ExportKind.ANKI) "Anki deck" else state.format.label, state.filename,
                            state.limit, state.count, state.whole, state.minimum, images, studyCreated ?: java.util.Date())
                        val bytes = file.encode()
                        resolver.openOutputStream(uri, "wt")?.use { it.write(bytes) } ?: throw AppFailure("Unable to save study.")
                        file
                    } else {
                        val bytes = resolver.openInputStream(uri)?.use { it.readLimited(115_000_000) } ?: throw AppFailure("Cannot read study.")
                        val file = StudyFile.read(bytes)
                        if (file.translation == null && (folder == null || folder != file.customFolder))
                            throw AppFailure("Choose the custom Bible folder “${file.customFolder}” before opening this study.")
                        if (file.translation != null && Translation.entries.none { it.name == file.translation })
                            throw AppFailure("Missing translation ${file.translation}.")
                        val content = ExportContent.entries.firstOrNull { it.label == file.content.substringBefore(" (") }
                            ?: throw AppFailure("Unsupported study contents.")
                        if (content.formats.none { it.label == file.format.removeSuffix(" deck") }) throw AppFailure("Unsupported study format.")
                        val o = file.options
                        val restored = listOfNotNull(o.backgroundImage, o.backBackgroundImage).distinct().associateWith { key ->
                            backgrounds.restore(key, file.backgrounds.getValue(key))
                        }
                        file.copy(options = o.copy(backgroundImage = restored[o.backgroundImage], backBackgroundImage = restored[o.backBackgroundImage]))
                    }
                }
            }
            busy = false
            result.onSuccess { file ->
                studyCreated = file.created
                studyUri = uri
                listFile = null
                if (write) status = "Study saved."
                else {
                    restoring = true
                    try {
                        input = file.references
                        content = ExportContent.saved(file.content.substringBefore(" ("))
                        format = content.formats.first { it.label == file.format.removeSuffix(" deck") }
                        options = file.options.copy(flashcards = content == ExportContent.FLASHCARDS,
                            markPhrases = file.options.markPhrases == true, concordanceOfPhrases = file.options.concordanceOfPhrases == true,
                            verseNotes = options.verseNotes + file.options.verseNotes)
                        filename = file.filename
                        limitVerses = file.limitVerses
                        verseLimit = file.verseLimit
                        limitComparesWholeList = file.limitComparesWholeList
                        longestPhraseMinimum = file.longestPhraseMinimum
                        past.clear()
                        future.clear()
                    } finally { restoring = false }
                    val target = Translation.entries.find { it.name == file.translation }
                    if (target != null && (!usingBundledBible || translation != target)) changeTranslation(target) else compare()
                }
            }.onFailure { error = message(it); status = "Study could not be ${if (write) "saved" else "opened"}." }
        }
    }

    private val fontDir = File(context.filesDir, "fonts")
    val fonts = androidx.compose.runtime.mutableStateListOf<String>().apply { addAll(fontDir.list().orEmpty().sorted()) }
    fun loadFont(uri: Uri) {
        viewModelScope.launch {
            val result = withContext(Dispatchers.IO) {
                runCatching {
                    val name = DocumentFile.fromSingleUri(context, uri)?.name?.substringAfterLast('/') ?: "Custom.ttf"
                    if (name.substringAfterLast('.').lowercase() !in setOf("ttf", "otf", "ttc")) throw AppFailure("Choose a TTF, TTC or OTF font.")
                    fontDir.mkdirs()
                    val file = File(fontDir, name)
                    if (file.exists()) throw AppFailure("A font named $name is already loaded.")
                    val bytes = context.contentResolver.openInputStream(uri)?.use { it.readLimited(32_000_000) } ?: throw AppFailure("Cannot read font.")
                    file.writeBytes(bytes)
                    if (android.graphics.Typeface.Builder(file).build() == null) {
                        file.delete()
                        throw AppFailure("Android could not open this font.")
                    }
                    name
                }
            }
            result.onSuccess { fonts.add(it); options = options.copy(pdfFont = it) }.onFailure { report(message(it)) }
        }
    }
    fun removeFont() {
        val name = options.pdfFont
        if (name in fonts && File(fontDir, name).delete()) {
            fonts.remove(name)
            options = options.copy(pdfFont = "serif")
        }
    }

    // Last in the class: Kotlin runs initializers in order, so everything above must exist before loading starts.
    init {
        if (!prefs.getBoolean(Key.BUILT_IN_WORD_LISTS_ADDED, false)) {
            optionsState.value = options.copy(wordLists = options.wordLists + missingBuiltInLists(options.wordLists))
            prefs.edit { putBoolean(Key.BUILT_IN_WORD_LISTS_ADDED, true) }
            schedulePersistence()
        }
        if (!prefs.getBoolean("listsV2", false)) {
            val cleaned = options.wordLists.map { list ->
                val stray = when (list.builtIn) { "Place Names", "Proper Nouns" -> "I."; "Nouns" -> "O"; else -> null }
                if (stray == null) list else list.copy(entries = list.entries.filterNot { it == stray })
            }
            optionsState.value = options.copy(wordLists = cleaned + missingBuiltInLists(cleaned).filter { it.builtIn in WordList.builtInNames.takeLast(2) })
            save()
            prefs.edit { putBoolean("listsV2", true) }
        }
        backgrounds.removeUnused(setOf(options.backgroundImage, options.backBackgroundImage))
        val remembered = prefs.getString(Key.BIBLE_FOLDER, null)?.let(Uri::parse)
        if (remembered != null) load(remembered, remembered = true) else load(null)
    }

    companion object {
        private const val TAG = "VerseComparer"
        const val UNAVAILABLE_NOTE = "Saved Bible folder unavailable; using bundled KJV · "
        fun message(failure: Throwable): String = failure.message ?: failure.toString()
    }
}
