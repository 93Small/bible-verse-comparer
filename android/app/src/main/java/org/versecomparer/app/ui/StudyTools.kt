package org.versecomparer.app.ui

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import org.versecomparer.app.AppViewModel
import org.versecomparer.core.*

private val examples = mapOf(
    "God’s love" to "John 3:16\n1 John 4:9-10\nRomans 5:8\nEphesians 2:4-5",
    "Creation" to "Genesis 1:1\nJohn 1:1-3\nColossians 1:16-17\nHebrews 11:3\nPs 33:6",
    "The Good Shepherd" to "Ps 23\nJohn 10:11-16\nEzekiel 34:11-16\n1 Peter 2:25\nHebrews 13:20",
    "Faith" to "Hebrews 11:1-6\nRomans 10:17\nEphesians 2:8-9\nJames 2:17-18"
)

@Composable
fun StudyTools(model: AppViewModel) {
    var sheet by rememberSaveable { mutableStateOf("") }
    val bible = model.bible
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        for (action in listOf("Search", "Related", "Notes", "Lists")) {
            OutlinedButton(onClick = { sheet = action }, enabled = !model.busy && bible != null, contentPadding = PaddingValues(horizontal = 12.dp)) { Text(action) }
        }
    }
    if (sheet == "Lists" && bible != null) {
        VerseLists(bible, model.quizLists, dismiss = { sheet = "" }) { text ->
            sheet = ""
            model.listFileReset()
            model.replaceList(text)
        }
    } else if (sheet.isNotEmpty() && bible != null) StudySheet(model, bible, sheet) { sheet = "" }
}

@Composable
private fun VerseLists(bible: Bible, quizLists: Map<String, String>, dismiss: () -> Unit, choose: (String) -> Unit) {
    AlertDialog(
        onDismissRequest = dismiss,
        title = { Text("Built-in verse lists") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                Note("Choosing a list replaces your current verses. Use Undo to restore them.")
                Text("Bible Quizzing 2027", Modifier.padding(top = 16.dp), style = MaterialTheme.typography.titleMedium)
                quizLists.forEach { (level, text) ->
                    val selection = remember(bible, text) { bible.select(text) }
                    TextButton(onClick = { choose(text) }, modifier = Modifier.fillMaxWidth()) {
                        Text(level, Modifier.weight(1f))
                        Note(if (selection.errors.isEmpty()) "${selection.verses.size} verses" else "${selection.references} ranges")
                    }
                }
                HorizontalDivider()
                Text("Examples", Modifier.padding(top = 12.dp), style = MaterialTheme.typography.titleMedium)
                examples.forEach { (title, text) ->
                    TextButton(onClick = { choose(text) }, modifier = Modifier.fillMaxWidth()) {
                        Text(title, Modifier.fillMaxWidth())
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = dismiss) { Text("Cancel") } }
    )
}

private data class Choice(val label: String, val verses: List<Verse>, val reason: String = "", val matches: List<IntRange> = emptyList())

@Composable
private fun StudySheet(model: AppViewModel, bible: Bible, tool: String, dismiss: () -> Unit) {
    var query by rememberSaveable { mutableStateOf("") }
    var match by rememberSaveable { mutableStateOf(SearchMatch.ALL) }
    var scope by rememberSaveable { mutableStateOf("") }
    var forms by rememberSaveable { mutableStateOf(false) }
    var rows by remember { mutableStateOf(emptyList<Choice>()) }
    var summary by remember { mutableStateOf("") }
    val selected = remember { mutableStateMapOf<String, Choice>() }
    val listed = remember(model.input, bible) { bible.select(model.input).verses }
    val existing = remember(listed) { listed.mapTo(hashSetOf()) { it.reference } }
    var editing by rememberSaveable { mutableStateOf<String?>(null) }
    val search = tool == "Search"
    val notes = tool == "Notes"
    val searchIndex = model.search
    LaunchedEffect(query, scope, match, forms, model.options.verseNotes) {
        rows = emptyList()
        summary = if (search && query.isBlank()) "Try “Jesus wept” or lov* for words starting with lov." else "Looking up verses…"
        if (search && query.isBlank()) return@LaunchedEffect
        delay(220)
        val q = query.trim()
        try {
            val result = withContext(Dispatchers.Default) {
                when {
                    search -> {
                        val hits = searchIndex!!.value.search(q, match, scope, forms)
                        hits.hits.map { Choice(it.verse.reference, listOf(it.verse), matches = it.matched) } to
                            "${hits.total} matches" + if (hits.hits.size < hits.total) " · first ${hits.hits.size} shown" else ""
                    }
                    notes -> {
                        val sought = bible.select(q).verses.toSet()
                        val refs = (listed + sought + model.options.verseNotes.keys.flatMap { bible.select(it).verses }).distinctBy { it.reference }
                        val choices = refs.map { Choice(it.reference, listOf(it), model.options.verseNotes[it.reference].orEmpty()) }
                            .filter { q.isEmpty() || it.label.contains(q, true) || it.reason.contains(q, true) || it.verses.first() in sought }
                        choices to "Tap a verse to edit its note, or enter any reference."
                    }
                    else -> {
                        val choices = model.treasury.suggestions(listed, bible).map { Choice(it.reference, it.verses, it.reason) }
                            .filter { q.isEmpty() || it.label.contains(q, true) || it.reason.contains(q, true) || it.verses.any { v -> v.text.contains(q, true) } }
                        choices to "${choices.size} suggestions · Treasury of Scripture Knowledge"
                    }
                }
            }
            rows = result.first
            summary = result.second
        } catch (e: Exception) { summary = e.message.orEmpty() }
    }
    Dialog(onDismissRequest = dismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(Modifier.fillMaxSize()) {
            Column(Modifier.safeDrawingPadding().imePadding().padding(horizontal = 16.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(when (tool) { "Search" -> "Search the Bible"; "Notes" -> "Verse notes"; else -> "Related verses" },
                        Modifier.weight(1f), style = MaterialTheme.typography.titleLarge)
                    TextButton(onClick = dismiss) { Text("Done") }
                }
                OutlinedTextField(query, { query = it }, Modifier.fillMaxWidth(), singleLine = true,
                    label = { Text(if (search) "Words or phrase" else if (notes) "Reference or note" else "Filter suggestions") })
                if (search) {
                    val books = remember(bible) {
                        mapOf("" to "Whole Bible", "OT" to "Old Testament", "NT" to "New Testament") +
                            bible.books.keys.sortedBy { canon.indexOf(it) }.associateWith { bible.books.getValue(it).first().book }
                    }
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Dropdown(null, match, SearchMatch.entries, { it.label }) { match = it }
                        Dropdown(null, scope, books.keys.toList(), { books[it].orEmpty() }) { scope = it }
                        CheckboxRow("Word forms", forms) { forms = it }
                    }
                }
                Note(summary)
                LazyColumn(Modifier.weight(1f)) {
                    items(rows, key = { it.label }) { choice ->
                        val already = !notes && choice.verses.all { it.reference in existing }
                        Row(Modifier.fillMaxWidth().clickable(!already) {
                            if (notes) editing = choice.label
                            else if (selected.remove(choice.label) == null) selected[choice.label] = choice
                        }.padding(vertical = 10.dp)) {
                            if (!notes) Checkbox(already || choice.label in selected.keys, null, enabled = !already, modifier = Modifier.padding(end = 10.dp))
                            Column {
                                Text(choice.label + if (already) " · already listed" else "", fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary)
                                if (choice.reason.isNotEmpty()) Note(choice.reason)
                                Text(buildAnnotatedString {
                                    append(choice.verses.joinToString(" ") { it.text })
                                    choice.matches.forEach { addStyle(SpanStyle(fontWeight = FontWeight.Bold), it.first, it.last + 1) }
                                })
                            }
                        }
                        HorizontalDivider()
                    }
                }
                if (!notes) Button(onClick = {
                    val choices = (rows + selected.values).distinctBy { it.label }.filter { it.label in selected.keys }
                    model.replaceList(bible.appendVerses(model.input, choices.flatMap { it.verses }))
                    dismiss()
                }, enabled = selected.isNotEmpty(), modifier = Modifier.fillMaxWidth()) { Text("Add selected (${selected.size})") }
            }
        }
        editing?.let { ref ->
            var text by rememberSaveable(ref) { mutableStateOf(model.options.verseNotes[ref].orEmpty()) }
            AlertDialog(onDismissRequest = { editing = null }, title = { Text(ref) },
                text = { OutlinedTextField(text, { text = it }, label = { Text("Note") }, minLines = 4) },
                confirmButton = { TextButton(onClick = { model.note(ref, text); editing = null }) { Text(if (text.isBlank()) "Clear note" else "Save") } },
                dismissButton = { TextButton(onClick = { editing = null }) { Text("Cancel") } })
        }
    }
}

@Composable
fun TranslationChooser(model: AppViewModel) {
    val available = Translation.entries.map { it.name } + if (model.usingBundledBible) emptyList() else listOf(model.bibleLabel)
    Dropdown("Translation", model.bibleLabel, available, { name ->
        Translation.entries.find { it.name == name }?.let { "$name · ${it.title}" } ?: name
    }, enabled = !model.busy) { value -> Translation.entries.find { it.name == value }?.let(model::changeTranslation) }
}

@Composable
fun BookSuggestions(model: AppViewModel) {
    val bible = model.bible ?: return
    val part = model.input.substringAfterLast('\n').substringAfterLast(';').trim()
    if (part.isBlank() || part.last().isDigit() || part.length > 32) return
    val names = when (val result = bible.resolveBook(part)) {
        is BookMatch.Found -> listOf(bible.books.getValue(result.key).first().book)
        is BookMatch.Ambiguous -> result.names
        else -> emptyList()
    }
    if (names.isNotEmpty()) Row(Modifier.horizontalScroll(rememberScrollState())) {
        names.forEach { name -> TextButton(onClick = { model.input = model.input.substringBeforeLast(part) + name + " " }) { Text(name) } }
    }
}

@Composable
fun HelpDialog(dismiss: () -> Unit) {
    val context = androidx.compose.ui.platform.LocalContext.current
    val credits = remember {
        listOf("Translations", "TSK", "Strongs").joinToString("\n\n") { folder ->
            val file = context.assets.list(folder).orEmpty().firstOrNull { it.endsWith(".txt") }
            if (file == null) "" else context.assets.open("$folder/$file").bufferedReader().use { it.readText() }
        }
    }
    AlertDialog(onDismissRequest = dismiss, title = { Text("Bible Verse Comparer") },
        text = { Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text("Enter a verse, chapter or range on each line. Search finds words anywhere in the selected translation. Related shows cross-references for your list. Notes follow each reference across translations.")
            Text("Compare to update Preview. Choose the contents and format there, then tap Export. Save your list separately from the menu to open it again.")
            Text("In Settings, choose Marking to compare word forms or the original Hebrew and Greek in the KJV. Enable Shared phrases to mark repeated runs. Opening and closing words distinguish each verse from the rest.")
            Text("For flash cards, choose the front and back in Export settings. Rare words and shared phrases create a card for each matching word or phrase. Anki decks can be imported in AnkiDroid.")
            Text(credits, style = MaterialTheme.typography.bodySmall)
        } }, confirmButton = { TextButton(onClick = dismiss) { Text("Done") } })
}
