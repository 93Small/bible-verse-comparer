package org.versecomparer.app.ui

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.FormatBold
import androidx.compose.material.icons.filled.FormatItalic
import androidx.compose.material.icons.filled.FormatUnderlined
import androidx.compose.material3.Checkbox
import androidx.compose.material3.FilledIconToggleButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.util.Locale
import org.versecomparer.app.AppViewModel
import org.versecomparer.app.BackgroundStore
import org.versecomparer.app.ExportContent
import org.versecomparer.app.ExportKind
import org.versecomparer.core.BackgroundFit
import org.versecomparer.core.CardContent
import org.versecomparer.core.ColorStyle
import org.versecomparer.core.*
import androidx.compose.foundation.horizontalScroll
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Button
import androidx.compose.material3.AlertDialog
import androidx.compose.foundation.layout.FlowRow
import org.versecomparer.core.CountStyle
import org.versecomparer.core.FlashcardScaling
import org.versecomparer.core.FlashcardVerseColoring
import org.versecomparer.core.Options
import org.versecomparer.core.RgbColor
import org.versecomparer.core.ShadowColorMode

/** The settings, grouped by task. Each section only shows options that apply to what's being exported. */
@Composable
fun SettingsPane(model: AppViewModel, modifier: Modifier = Modifier) {
    val content = model.content
    val format = model.format
    var tab by rememberSaveable { mutableStateOf(model.settingsTab) }
    var query by rememberSaveable { mutableStateOf("") }
    val advanced = model.advanced
    val o = model.options
    val detail = advanced || query.isNotBlank()
    fun matches(page: String, keywords: String) = if (query.isBlank()) tab == page else
        query.trim().split(Regex("\\s+")).all { "$page $keywords".contains(it, true) }
    val scroll = rememberScrollState()
    androidx.compose.runtime.LaunchedEffect(tab, query) { scroll.scrollTo(0) }
    Column(modifier.verticalScroll(scroll).padding(horizontal = 12.dp, vertical = 8.dp)) {
        OutlinedTextField(query, { query = it }, Modifier.fillMaxWidth(), label = { Text("Find settings") }, singleLine = true,
            trailingIcon = { if (query.isNotEmpty()) TextButton(onClick = { query = "" }) { Text("Clear") } })
        if (query.isBlank()) Segmented(tab, listOf("Export", "Marking", "Word lists"), { it }, Modifier.fillMaxWidth()) { tab = it; model.settingsTab = it }
        if (query.isNotBlank()) Note("Showing matching sections. Clear the search to return to all settings.")
        if (matches("Export", "quick setup print memorize anki study")) SettingsSection("Quick setup") {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                listOf("Study", "Memorize ¹²³", "Memorize", "Anki deck", "Print").forEach { name ->
                    TextButton(onClick = {
                        val cards = name.startsWith("Memorize") || name == "Anki deck"
                        model.content = if (cards) ExportContent.FLASHCARDS else ExportContent.VERSES
                        model.format = if (name == "Anki deck") ExportKind.ANKI else ExportKind.PDF
                        val style = if (name in listOf("Print", "Memorize ¹²³")) "Print" else "Standard"
                        val preset = model.options.withMarking(builtInStyles.getValue(style))
                        model.options = if (name == "Memorize ¹²³") preset.copy(cardFrontContent = CardContent.VERSE_REFERENCE, cardBackContent = CardContent.VERSE_TEXT) else preset
                    }) { Text(name) }
                }
            }
        }
        if (matches("Export", "format contents PDF PNG SVG CSV HTML RTF Anki flash cards word index file name deck text sizes page breaks font title key")) {
            SettingsSection("Contents and format") {
                OutputChoices(model)
                FormatSection(model)
                if (content.showsVerses) {
                    SwitchRow(if (o.flashcards) "Title card with key" else "Title page with key", o.titlePage) { model.options = o.copy(titlePage = it) }
                    if (o.titlePage) Field("Title", o.title) { model.options = o.copy(title = it) }
                } else IndexControls(model)
            }
        }
        if (matches("Export", "references numbering book names abbreviations letter limit Psalm notes bold numbers links")) SettingsSection("References and numbering") {
            if (content.showsVerses) {
                SwitchRow("Include verse notes", o.includeNotes) { model.options = o.copy(includeNotes = it) }
                SwitchRow("Number verses and cards", o.numberVerses) { model.options = o.copy(numberVerses = it) }
                if (o.numberVerses) CheckboxRow("Bold numbers", o.boldNumbers) { model.options = o.copy(boldNumbers = it) }
            }
            SwitchRow("Use singular Psalm", o.singularPsalm) { model.options = o.copy(singularPsalm = it) }
            Dropdown("Book name style", o.bookNameDisplay, BookName.entries, { it.rawValue }) { model.options = o.copy(bookNameDisplay = it) }
            if (o.bookNameDisplay == BookName.LIMIT) NumberStepper("Letters", o.bookNameMaxLetters.toDouble(), 1.0..30.0, "") { model.options = o.copy(bookNameMaxLetters = it.toInt()) }
            if (format == ExportKind.HTML) SwitchRow("Link references in HTML", o.htmlLinks) { model.options = o.copy(htmlLinks = it) }
            if (format == ExportKind.RTF) SwitchRow("Link references in RTF", o.rtfLinks) { model.options = o.copy(rtfLinks = it) }
        }
        if (matches("Export", "flash cards sides front back phrase shortest rare words scale center")) {
            if (o.flashcards) SettingsSection("Flash cards") { FlashcardSection(model) }
            else Note("Choose Flash cards under Contents for card settings.")
        }
        if (matches("Export", "page design background images transparent outline text transparency softness resolution thickness shadow contrast color")) {
            if (format.paged) SettingsSection("Page design") { PageDesignSection(model) }
            else Note("Choose PDF, PNG or SVG for page design.")
        }
        if (matches("Marking", "style preset use colors same word forms exact spelling strong’s strongs original language")) SettingsSection("Marking style") {
            StyleChooser(model)
            SwitchRow("Use colors", o.useColors) { model.options = o.copy(useColors = it) }
            Dropdown("Same word", model.matching, WordMatching.entries.filter { model.isKjv || it != WordMatching.STRONGS }, { it.label }) { model.options = o.copy(wordMatching = it) }
            if (!model.isKjv) Note("Strong’s numbers are available with the built-in KJV.")
            model.markingSample()?.let { Text(it, color = Color.Black, modifier = Modifier.fillMaxWidth().background(Color.White, RoundedCornerShape(6.dp)).padding(8.dp)) }
        }
        for (phrase in listOf(false, true)) {
            val label = if (phrase) "Shared phrases" else "Word frequency"
            if (matches("Marking", "$label count color shortest text background highlight opacity bold italic underline markers numbers letters superscript subscript bookends list other verses cross references"))
                SettingsSection(label) { CountSection(model, phrase, detail) }
        }
        if (matches("Marking", "unique verse sections opening closing words divider underline bold italic color")) SettingsSection("Unique verse sections") {
            Edge(model, true)
            Edge(model, false)
        }
        if (matches("Marking", "priority order rank separate cross references direction placement earlier later end verses")) SettingsSection("References and priority") {
            SwitchRow("Gather other verses at the end", o.endReferences) { model.options = o.copy(endReferences = it) }
            SwitchRow("Show earlier and later marks", o.directions) { model.options = o.copy(directions = it) }
            if (detail || o.splitCountPriorities || o.priorityOrder != priorityGroups) Priority(model)
        }
        if (matches("Word lists", "import restore new edit highlighting color opacity markers bookends")) SettingsSection("Word lists") { WordListsSection(model) }
        if (tab != "Word lists" && query.isBlank()) SwitchRow("Show advanced settings", advanced) { model.advanced = it }
    }
}

@Composable
fun Field(label: String, text: String, set: (String) -> Unit) {
    OutlinedTextField(text, set, Modifier.fillMaxWidth(), singleLine = true, label = { Text(label) })
}

@Composable
fun OutputChoices(model: AppViewModel) {
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Dropdown("Contents", model.content, ExportContent.entries, { it.label }) { model.content = it }
        Dropdown("Format", model.format, model.content.formats, { it.label }) { model.format = it }
    }
}

@Composable
fun IndexControls(model: AppViewModel) {
    val o = model.options
    Dropdown("Index entries", o.concordanceOfPhrases == true, listOf(false, true), { if (it) "Shared phrases" else "Words" }) { model.options = o.copy(concordanceOfPhrases = it) }
    if (o.concordanceOfPhrases == true) Minimum(model)
    Field("Filter index and exports", o.concordanceFilter) { model.options = o.copy(concordanceFilter = it) }
}

@Composable
fun Minimum(model: AppViewModel) {
    LabeledSlider("Shortest phrase", model.longestPhraseMinimum.toFloat(), 2f..32f, "${model.longestPhraseMinimum} words", 29) { model.longestPhraseMinimum = Math.round(it) }
}

@Composable
private fun FormatSection(model: AppViewModel) {
    val options = model.options
    val phrases = options.concordanceOfPhrases == true
    val cards = model.content == ExportContent.FLASHCARDS
    OutlinedTextField(
        value = model.filename,
        onValueChange = { model.filename = it },
        label = { Text("File name") },
        singleLine = true,
        modifier = Modifier.fillMaxWidth(),
    )

    val sizes = Options.TEXT_SIZE_RANGE
    when (model.format) {
        ExportKind.HTML -> NumberStepper("Text size", options.htmlSize, sizes) { v -> model.updateOptions { it.copy(htmlSize = v) } }
        ExportKind.CSV -> Note(if (phrases) "A spreadsheet of the phrases, their counts and their verses." else "A spreadsheet of every word, its count and its verses.")
        ExportKind.PNG, ExportKind.SVG, ExportKind.PDF -> if (cards) {
            NumberStepper("Front text size", options.pdfFrontSize, sizes) { v -> model.updateOptions { it.copy(pdfFrontSize = v) } }
            NumberStepper("Back text size", options.pdfBackSize, sizes) { v -> model.updateOptions { it.copy(pdfBackSize = v) } }
        } else {
            NumberStepper("Text size", options.pdfSize, sizes) { v -> model.updateOptions { it.copy(pdfSize = v) } }
        }
        ExportKind.RTF -> NumberStepper("Text size", options.rtfSize, sizes) { v -> model.updateOptions { it.copy(rtfSize = v) } }
        ExportKind.ANKI -> {
            NumberStepper("Front text size", options.ankiFrontSize, sizes) { v -> model.updateOptions { it.copy(ankiFrontSize = v) } }
            NumberStepper("Back text size", options.ankiBackSize, sizes) { v -> model.updateOptions { it.copy(ankiBackSize = v) } }
        }
    }
    if (model.format.paged) {
        FontControls(model)
        Dropdown("Page size", options.usesCustomPage, listOf(false, true), { if (it) "Custom" else "Letter" }) { v ->
            model.updateOptions { if (cards) it.copy(flashcardCustomPage = v) else it.copy(customPage = v) }
        }
        if (options.usesCustomPage) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                InchesField("Width", options.width) { v -> model.updateOptions { it.copy(width = v) } }
                Text("×")
                InchesField("Height", options.height) { v -> model.updateOptions { it.copy(height = v) } }
            }
            Note("From 2 to 24 inches.")
        }
        // A concordance is always one running list; flash cards are always one card per page.
        if (model.content == ExportContent.VERSES) {
            SwitchRow("Let long verses continue onto the next page", options.allowBreaks) { v -> model.updateOptions { it.copy(allowBreaks = v) } }
        }
    }
}

@Composable
private fun InchesField(label: String, value: Double, onChange: (Double) -> Unit) {
    var text by remember(value) { mutableStateOf(if (value == Math.floor(value)) value.toLong().toString() else value.toString()) }
    OutlinedTextField(
        value = text,
        onValueChange = { typed -> text = typed; typed.toDoubleOrNull()?.let { if (it in 2.0..24.0) onChange(it) } },
        label = { Text(label) },
        suffix = { Text("in") },
        singleLine = true,
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
        modifier = Modifier.width(120.dp),
    )
}

@Composable
private fun FlashcardSection(model: AppViewModel) {
    val options = model.options
    val sides = listOf(CardContent.VERSE_REFERENCE, CardContent.VERSE_TEXT, CardContent.WHOLE_VERSE,
        CardContent.UNIQUE_BEGINNING, CardContent.UNIQUE_ENDING, CardContent.RARE, CardContent.SHARED)
    Dropdown("Front", options.cardFrontContent, sides, { it.rawValue }) { model.options = options.copy(cardFrontContent = it) }
    Dropdown("Back", options.cardBackContent, sides, { it.rawValue }) { model.options = options.copy(cardBackContent = it) }
    for (phrase in listOf(false, true)) {
        val side = if (phrase) CardContent.SHARED else CardContent.RARE
        if (side !in listOf(options.cardFrontContent, options.cardBackContent)) continue
        Text(if (phrase) "Create cards for phrases used" else "Create cards for words used")
        val selected = if (phrase) options.cardPhraseCounts else options.cardWordCounts
        FlowRow(horizontalArrangement = Arrangement.spacedBy(5.dp)) {
            for (n in if (phrase) 2..8 else 1..3) FilterChip(n in selected, {
                val next = if (n in selected) selected - n else selected + n
                model.options = if (phrase) options.copy(cardPhraseCounts = next) else options.copy(cardWordCounts = next)
            }, { Text("${n}×") })
        }
        if (phrase) Minimum(model)
    }
    if (options.markPhrases == true) Dropdown("Shared phrases on verse sides", options.flashcardVerseColoring,
        FlashcardVerseColoring.entries, { if (it == FlashcardVerseColoring.WORDS) "Hide" else "Show" }) { model.options = options.copy(flashcardVerseColoring = it) }
    if (model.format.paged) {
        SwitchRow("Center text on each card", options.centerFlashcards) { v -> model.updateOptions { it.copy(centerFlashcards = v) } }
        Dropdown("Scale text to fit", options.flashcardScaling, FlashcardScaling.entries, { it.rawValue }) { v -> model.updateOptions { it.copy(flashcardScaling = v) } }
        if (options.flashcardScaling != FlashcardScaling.OFF) {
            SwitchRow("Ignore the text sizes when scaling", options.ignoreSizesWhenScaling) { v -> model.updateOptions { it.copy(ignoreSizesWhenScaling = v) } }
            Note("On: every card's text grows or shrinks to fill the card. Off: only text that doesn't fit is shrunk.")
        }
    }
}

@Composable
private fun PageDesignSection(model: AppViewModel) {
    val options = model.options
    val cards = model.content == ExportContent.FLASHCARDS
    if (model.format.images) {
        val png = model.format == ExportKind.PNG
        SwitchRow("Use image behind text", if (png) options.pngBackground else options.svgBackground) {
            model.options = if (png) options.copy(pngBackground = it) else options.copy(svgBackground = it)
        }
        Note("Otherwise pages have a transparent background.")
    }
    BackgroundRow(model, if (cards) (if (options.sameBackgroundBothSides) "Background (both sides)" else "Front background") else "Background image", back = false)
    if (cards) {
        SwitchRow("Same background image on both sides", options.sameBackgroundBothSides) { v -> model.updateOptions { it.copy(sameBackgroundBothSides = v) } }
        if (!options.sameBackgroundBothSides) BackgroundRow(model, "Back background", back = true)
    }
    if (options.backgroundImage != null || (cards && !options.sameBackgroundBothSides && options.backBackgroundImage != null)) {
        Dropdown("Image size", options.backgroundFit, BackgroundFit.entries, { it.rawValue }) { v -> model.updateOptions { it.copy(backgroundFit = v) } }
        Note(fitDescription(options.backgroundFit))
    }
    OutlineControls(model, false)
    if (cards) {
        SwitchRow("Same outline on both sides", options.sameOutlineBothSides) {
            model.options = options.copy(sameOutlineBothSides = it, backTextOutline = options.textShadow,
                backTransparency = options.shadowTransparency, backThickness = options.shadowSize,
                backSoftness = options.shadowFade, backColorMode = options.shadowColorMode,
                backColor = options.shadowColor, backResolution = options.outlineResolution)
        }
        if (!options.sameOutlineBothSides) OutlineControls(model, true)
    }
}

@Composable
private fun BackgroundRow(model: AppViewModel, title: String, back: Boolean) {
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri -> uri?.let { model.setBackground(it, back) } }
    val name = if (back) model.options.backBackgroundImage else model.options.backgroundImage
    Column {
        Text(title, style = MaterialTheme.typography.bodyMedium)
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (name != null) {
                Text(BackgroundStore.displayName(name), Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                TextButton(onClick = { launcher.launch(arrayOf("image/*", "application/pdf")) }) { Text("Change") }
                TextButton(onClick = { model.removeBackground(back) }) { Text("Remove") }
            } else {
                TextButton(onClick = { launcher.launch(arrayOf("image/*", "application/pdf")) }) { Text("Choose Image…") }
            }
        }
    }
}

private fun fitDescription(fit: BackgroundFit) = when (fit) {
    BackgroundFit.ACTUAL_SIZE -> "Centered at its real size (one pixel per point); a large image is cropped by the page edges."
    BackgroundFit.SCALE_TO_FIT -> "As large as possible with the whole image showing; proportions kept."
    BackgroundFit.STRETCH_TO_FIT -> "Fills the page exactly; the image is distorted if its shape differs from the page."
    BackgroundFit.FIT_WIDTH -> "Spans the page's width; proportions kept, so the top and bottom may be cropped."
    BackgroundFit.FIT_HEIGHT -> "Spans the page's height; proportions kept, so the sides may be cropped."
}

@Composable
private fun StyleChooser(model: AppViewModel) {
    val styles = builtInStyles + model.styles
    val o = model.options
    val current = styles.entries.firstOrNull { o.withMarking(it.value) == o }?.key
    var saving by remember { mutableStateOf(false) }
    Dropdown(null, current ?: "Custom", styles.keys.toList(), { it }) { model.options = o.withMarking(styles.getValue(it)) }
    Row {
        TextButton(onClick = { saving = true }) { Text("Save style…") }
        if (current != null && current in model.styles.keys) TextButton(onClick = { model.deleteStyle(current) }) { Text("Delete style") }
    }
    if (saving) {
        var name by remember { mutableStateOf("") }
        AlertDialog(onDismissRequest = { saving = false }, title = { Text("Save marking style") },
            text = { Field("New style name", name) { name = it } },
            confirmButton = { TextButton(enabled = name.isNotBlank() && name.trim() !in styles, onClick = {
                model.saveStyle(name.trim()); saving = false
            }) { Text("Save") } })
    }
}

@Composable
private fun Mode(mode: ColorStyle, change: (ColorStyle) -> Unit) {
    Segmented(mode, ColorStyle.entries, { if (it == ColorStyle.TEXT) "Text" else "Background" }, Modifier.fillMaxWidth(), change)
}

@Composable
private fun CountSection(model: AppViewModel, phrase: Boolean, advanced: Boolean) {
    val o = model.options
    val on = if (phrase) o.markPhrases == true else o.markWords
    SwitchRow(if (phrase) "Mark shared phrases" else "Mark word frequency", on) {
        model.options = if (phrase) o.copy(markPhrases = it) else o.copy(markWords = it)
    }
    if (!on) return
    if (phrase) Minimum(model)
    val mode = if (phrase) o.phraseColorStyle else o.colorStyle
    val separate = if (phrase) o.separatePhraseOpacity else o.separateHighlightOpacities
    val highlight = mode == ColorStyle.HIGHLIGHT
    if (o.useColors) Mode(mode) { model.options = if (phrase) o.copy(phraseColorStyle = it) else o.copy(colorStyle = it) }
    for (n in if (phrase) 2..4 else 1..3) {
        val m = o.countMark(n, phrase)
        val title = "${n}×"
        fun update(next: CountMark) { model.options = o.withCount(n, phrase, next) }
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (o.useColors) Checkbox(m.enabled, { update(m.copy(enabled = it)) })
            Text(title, Modifier.width(36.dp))
            if (o.useColors) ColorWell(title, if (highlight) m.fill else m.ink, enabled = m.enabled) {
                update(if (highlight) m.copy(fill = it) else m.copy(ink = it))
            }
            if (advanced || m.style != CountStyle.PLAIN) Emphasis(m.style) { update(m.copy(style = it)) }
        }
        if (advanced || m.style != CountStyle.PLAIN) Markers(m.style, title) { update(m.copy(style = it)) }
        if (highlight && separate && o.useColors) Opacity(m.opacity) { update(m.copy(opacity = it)) }
    }
    if (highlight && o.useColors) {
        val opacity = if (phrase) o.phraseOpacity else o.highlightOpacity
        if (!separate) Opacity(opacity) { model.options = if (phrase) o.copy(phraseOpacity = it) else o.copy(highlightOpacity = it) }
        if (advanced || separate) CheckboxRow("Separate opacities", separate) {
            model.options = if (phrase) o.copy(separatePhraseOpacity = it, phraseTwoOpacity = opacity, phraseThreeOpacity = opacity, phraseFourOpacity = opacity)
                else o.copy(separateHighlightOpacities = it, highlightOnceOpacity = opacity, highlightTwiceOpacity = opacity, highlightThreeTimesOpacity = opacity)
        }
    }
    val markers = if (phrase) o.phraseMarkers else o.countMarkers
    SwitchRow("Occurrence markers", markers) { model.options = if (phrase) o.copy(phraseMarkers = it) else o.copy(countMarkers = it) }
    if (markers) {
        CheckboxRow("Letters instead of numbers", if (phrase) o.phraseLetters else o.markerLetters) {
            model.options = if (phrase) o.copy(phraseLetters = it) else o.copy(markerLetters = it)
        }
        CheckboxRow("Subscript", if (phrase) o.phraseBelow else o.markerBelow) {
            model.options = if (phrase) o.copy(phraseBelow = it) else o.copy(markerBelow = it)
        }
    }
    val refs = if (phrase) o.phraseReferences else o.showWordReferences
    SwitchRow("List other verses", refs) { model.options = if (phrase) o.copy(phraseReferences = it) else o.copy(showWordReferences = it) }
    if (refs) CheckboxRow("Only for enabled colors", if (phrase) o.phraseColoredOnly else o.referencesOnlyForColoredWords) {
        model.options = if (phrase) o.copy(phraseColoredOnly = it) else o.copy(referencesOnlyForColoredWords = it)
    }
}

@Composable
private fun Opacity(value: Double, set: (Double) -> Unit) {
    LabeledSlider("Opacity", value.toFloat(), .1f..1f, percent(value)) { set(it.toDouble()) }
}

@Composable
private fun Emphasis(s: CountStyle, set: (CountStyle) -> Unit) {
    @Composable fun Toggle(icon: ImageVector, label: String, value: Boolean, onChange: (Boolean) -> Unit) {
        FilledIconToggleButton(checked = value, onCheckedChange = onChange) { Icon(icon, contentDescription = label) }
    }
    Toggle(Icons.Default.FormatBold, "Bold", s.bold) { set(s.copy(bold = it)) }
    Toggle(Icons.Default.FormatItalic, "Italic", s.italic) { set(s.copy(italic = it)) }
    Toggle(Icons.Default.FormatUnderlined, "Underline", s.underline) { set(s.copy(underline = it)) }
}

@Composable
fun Markers(s: CountStyle, label: String, set: (CountStyle) -> Unit) {
    var editing by remember { mutableStateOf(false) }
    TextButton(onClick = { editing = true }) {
        Text("${if (s.bookends) s.opening + "…" + s.closing else "( )"}  $label markers")
    }
    if (editing) AlertDialog(onDismissRequest = { editing = false }, title = { Text("Markers · $label") },
        text = { Column(Modifier.verticalScroll(rememberScrollState())) {
            CheckboxRow("Bookends", s.bookends) { set(s.copy(bookends = it)) }
            if (s.bookends) {
                Field("Opening", s.opening) { set(s.copy(opening = it)) }
                Field("Closing", s.closing) { set(s.copy(closing = it)) }
            }
            Field("Superscript", s.superscript) { set(s.copy(superscript = it)) }
            Field("Subscript", s.subscript) { set(s.copy(subscript = it)) }
        } }, confirmButton = { TextButton(onClick = { editing = false }) { Text("Done") } })
}

@Composable
private fun Edge(model: AppViewModel, first: Boolean) {
    val o = model.options
    val enabled = if (first) o.underlineUniqueBeginnings else o.underlineUniqueEndings
    SwitchRow(if (first) "Opening words" else "Closing words", enabled) {
        model.options = if (first) o.copy(underlineUniqueBeginnings = it) else o.copy(underlineUniqueEndings = it)
    }
    if (!enabled) return
    if (!first) {
        CheckboxRow("Same style as opening words", o.uniqueEndingMatchesBeginning) { model.options = o.copy(uniqueEndingMatchesBeginning = it) }
        if (o.uniqueEndingMatchesBeginning) return
    }
    val colored = if (first) o.openingColored else o.closingColored
    Row(verticalAlignment = Alignment.CenterVertically) {
        Checkbox(colored, { model.options = if (first) o.copy(openingColored = it) else o.copy(closingColored = it) })
        ColorWell("Color", if (first) o.openingColor else o.closingColor, colored) {
            model.options = if (first) o.copy(openingColor = it) else o.copy(closingColor = it)
        }
        Emphasis(if (first) o.openingStyle else o.closingStyle) {
            model.options = if (first) o.copy(openingStyle = it) else o.copy(closingStyle = it)
        }
    }
    if (colored) Mode(if (first) o.openingMode else o.closingMode) {
        model.options = if (first) o.copy(openingMode = it) else o.copy(closingMode = it)
    }
    Field("Divider (leave blank to hide)", if (first) o.openingDivider else o.closingDivider) {
        model.options = if (first) o.copy(openingDivider = it.take(8)) else o.copy(closingDivider = it.take(8))
    }
}

@Composable
private fun Priority(model: AppViewModel) {
    val o = model.options
    val order = o.priority
    SwitchRow("Rank each count separately", o.splitCountPriorities) { model.options = o.copy(splitCountPriorities = it) }
    Note("Higher rows take priority.")
    order.forEachIndexed { i, item ->
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(item, Modifier.weight(1f))
            for (d in listOf(-1, 1)) TextButton(onClick = {
                val next = order.toMutableList().apply { add(i + d, removeAt(i)) }
                model.options = if (o.splitCountPriorities) o.copy(detailedPriorityOrder = next) else o.copy(priorityOrder = next)
            }, enabled = i + d in order.indices) { Text(if (d < 0) "↑" else "↓") }
        }
    }
    TextButton(onClick = { model.options = o.copy(priorityOrder = priorityGroups, detailedPriorityOrder = emptyList()) }) { Text("Restore default order") }
}

@Composable
private fun OutlineControls(model: AppViewModel, back: Boolean) {
    val o = model.options
    val on = if (back) o.backTextOutline else o.textShadow
    SwitchRow(if (back) "Outline text on backs" else "Outline text", on) {
        model.options = if (back) o.copy(backTextOutline = it) else o.copy(textShadow = it)
    }
    if (!on) return
    val mode = if (back) o.backColorMode else o.shadowColorMode
    Dropdown("Outline color", mode, ShadowColorMode.entries, { it.rawValue }) {
        model.options = if (back) o.copy(backColorMode = it) else o.copy(shadowColorMode = it)
    }
    if (mode == ShadowColorMode.CUSTOM) ColorWell("Outline", if (back) o.backColor else o.shadowColor) {
        model.options = if (back) o.copy(backColor = it) else o.copy(shadowColor = it)
    }
    val alpha = if (back) o.backTransparency else o.shadowTransparency
    val size = if (back) o.backThickness else o.shadowSize
    val fade = if (back) o.backSoftness else o.shadowFade
    val resolution = if (back) o.backResolution else o.outlineResolution
    LabeledSlider("Transparency", alpha.toFloat(), 0f..1f, percent(alpha)) {
        model.options = if (back) o.copy(backTransparency = it.toDouble()) else o.copy(shadowTransparency = it.toDouble())
    }
    LabeledSlider("Thickness", size.toFloat(), 0f..10f, "%.1f pt".format(size)) {
        model.options = if (back) o.copy(backThickness = it.toDouble()) else o.copy(shadowSize = it.toDouble())
    }
    LabeledSlider("Softness", fade.toFloat(), 0f..32f, "%.1f pt".format(fade)) {
        model.options = if (back) o.copy(backSoftness = it.toDouble()) else o.copy(shadowFade = it.toDouble())
    }
    if (fade > 0) LabeledSlider("Resolution", resolution.toFloat(), .5f..8f, "${Math.ceil(fade * resolution).toInt().coerceIn(1,128)} rings") {
        model.options = if (back) o.copy(backResolution = it.toDouble()) else o.copy(outlineResolution = it.toDouble())
    }
}

@Composable
private fun FontControls(model: AppViewModel) {
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { it?.let(model::loadFont) }
    val fonts = listOf("serif", "sans-serif", "monospace", "sans-serif-condensed", "cursive") + model.fonts
    Dropdown("Page font", model.options.pdfFont, fonts, { it }) { model.options = model.options.copy(pdfFont = it) }
    Row {
        TextButton(onClick = { picker.launch(arrayOf("*/*")) }) { Text("Load font…") }
        if (model.options.pdfFont in model.fonts) TextButton(onClick = model::removeFont) { Text("Remove font") }
    }
}
