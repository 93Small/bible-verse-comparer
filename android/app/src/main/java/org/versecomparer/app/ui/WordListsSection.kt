package org.versecomparer.app.ui

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Link
import androidx.compose.material.icons.filled.LinkOff
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import org.versecomparer.app.AppViewModel
import org.versecomparer.app.composeColor
import org.versecomparer.core.WordList

/** Word lists highlighted in the verses, each in its own color. Lists load from text files or are typed in. */
@Composable
fun WordListsSection(model: AppViewModel) {
    val lists = model.options.wordLists
    var oneColor by remember { mutableStateOf(false) }
    var editing by remember { mutableStateOf<String?>(null) }
    val loader = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { files ->
        if (files.isNotEmpty()) model.addWordLists(files, oneColor)
    }
    if (lists.isEmpty()) {
        Note("Highlight your own words and phrases, each list in its own color. Load text files with one word or phrase per line, or start a list and type it in.")
    }
    lists.forEachIndexed { index, list -> WordListRow(model, index, list, onEdit = { editing = list.id }) }
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        OutlinedButton(onClick = { loader.launch(arrayOf("text/*")) }) { Text("Load Lists…") }
        OutlinedButton(onClick = { editing = model.addWordList("List ${lists.size + 1}") }) { Text("New List") }
    }
    CheckboxRow("Highlight all loaded lists in one color", oneColor) { oneColor = it }
    if (model.missingBuiltInWordLists) {
        TextButton(onClick = model::addBuiltInWordLists) { Text("Add Built-in Lists") }
    }
    if (lists.any { it.builtIn != null }) Note(WordList.BUILT_IN_NOTE)
    if (lists.size > 1) Note("Use the link button to give several lists one color. A word in several lists takes the highest list's color.")
    editing?.let { id ->
        val list = lists.firstOrNull { it.id == id }
        if (list == null) editing = null else WordListEditor(list, onDone = { name, entries ->
            model.updateWordList(id) { it.copy(name = name.ifBlank { it.name }, entries = entries) }
            editing = null
        }, onCancel = { editing = null })
    }
}

@Composable
private fun WordListRow(model: AppViewModel, index: Int, list: WordList, onEdit: () -> Unit) {
    Column(Modifier.alpha(if (list.enabled) 1f else 0.6f)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Switch(checked = list.enabled, onCheckedChange = { v -> model.updateWordList(list.id) { it.copy(enabled = v) } },
                modifier = Modifier.semantics { contentDescription = "Highlight ${list.name}" })
            Column(Modifier.weight(1f).padding(horizontal = 8.dp)) {
                Text(list.name, style = MaterialTheme.typography.bodyMedium)
                Note("${list.entries.size} words and phrases")
            }
            if (list.sharesColorWith != null) {
                // Sharing another list's color: shown with a link; the menu changes or ends the sharing.
                val (color, opacity) = model.options.highlightColor(index)
                Box(Modifier.size(width = 40.dp, height = 28.dp).background(color.withAlpha(opacity).composeColor, RoundedCornerShape(6.dp)), contentAlignment = Alignment.Center) {
                    Icon(Icons.Default.Link, contentDescription = "Shares a color", tint = Color.Black.copy(alpha = 0.6f), modifier = Modifier.size(16.dp))
                }
            } else {
                ColorWell(list.name, list.color.withAlpha(list.opacity), allowsOpacity = true) { picked ->
                    model.updateWordList(list.id) { it.copy(color = picked.withAlpha(1.0), opacity = picked.alpha.coerceAtLeast(0.1)) }
                }
            }
            ShareMenu(model, list)
            IconButton(onClick = onEdit) { Icon(Icons.Default.Edit, contentDescription = "Edit ${list.name}") }
            IconButton(onClick = { model.removeWordList(list.id) }) { Icon(Icons.Default.Delete, contentDescription = "Remove ${list.name}") }
        }
        if (list.enabled) {
            if (list.sharesColorWith == null) CheckboxRow("Color the text", list.colorStyle == org.versecomparer.core.ColorStyle.TEXT) { on ->
                model.updateWordList(list.id) { it.copy(colorStyle = if (on) org.versecomparer.core.ColorStyle.TEXT else org.versecomparer.core.ColorStyle.HIGHLIGHT) }
            }
            Markers(list.markers, list.name) { style -> model.updateWordList(list.id) { it.copy(markers = style) } }
        }
        HorizontalDivider()
    }
}

/** Share another list's color, or go back to this list's own. */
@Composable
private fun ShareMenu(model: AppViewModel, list: WordList) {
    val others = model.options.wordLists.filter { it.id != list.id && it.sharesColorWith == null }
    var open by remember { mutableStateOf(false) }
    Box {
        IconButton(onClick = { open = true }, enabled = others.isNotEmpty() || list.sharesColorWith != null) {
            Icon(if (list.sharesColorWith == null) Icons.Default.Link else Icons.Default.LinkOff, contentDescription = "Share a color for ${list.name}")
        }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            if (list.sharesColorWith != null) {
                DropdownMenuItem(text = { Text("Use its own color") }, onClick = { open = false; model.useOwnColor(list.id) })
                HorizontalDivider()
            }
            for (other in others) {
                DropdownMenuItem(
                    text = { Text("Same color as “${other.name}”") },
                    enabled = other.id != list.sharesColorWith,
                    onClick = { open = false; model.shareColor(list.id, other.id) },
                )
            }
        }
    }
}

/** Edits a list's name and words, one per line; changes apply when Done is pressed. */
@Composable
private fun WordListEditor(list: WordList, onDone: (String, List<String>) -> Unit, onCancel: () -> Unit) {
    var name by remember(list.id) { mutableStateOf(list.name) }
    var text by remember(list.id) { mutableStateOf(list.entries.joinToString("\n")) }
    val count = WordList.entries(text).size
    AlertDialog(
        onDismissRequest = onCancel,
        title = { Text("Edit word list") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(value = name, onValueChange = { name = it }, label = { Text("Name") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                Note("One word or phrase per line. Case and punctuation don't matter.")
                if (list.builtIn != null) Note(WordList.BUILT_IN_NOTE)
                OutlinedTextField(
                    value = text,
                    onValueChange = { text = it },
                    textStyle = MaterialTheme.typography.bodyMedium.copy(fontFamily = FontFamily.Monospace),
                    modifier = Modifier.fillMaxWidth().heightIn(min = 160.dp, max = 320.dp).semantics { contentDescription = "Words and phrases" },
                )
                Note("$count words and phrases")
            }
        },
        confirmButton = { TextButton(onClick = { onDone(name, WordList.entries(text)) }) { Text("Done") } },
        dismissButton = { TextButton(onClick = onCancel) { Text("Cancel") } },
    )
}
