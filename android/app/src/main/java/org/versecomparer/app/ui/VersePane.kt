package org.versecomparer.app.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.HelpOutline
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material.icons.automirrored.filled.Undo
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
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
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt
import org.versecomparer.app.AppViewModel
import org.versecomparer.app.ListCheck
import org.versecomparer.core.CompareBy
import org.versecomparer.core.ComparisonUnit

/** The verse list, how many of its verses to use, comparing, and the Bible in use. */
@Composable
fun VersePane(model: AppViewModel, onCompare: () -> Unit, chooseFolder: () -> Unit, modifier: Modifier = Modifier, showsTitle: Boolean = true) {
    var showingHelp by remember { mutableStateOf(false) }
    Column(
        modifier.verticalScroll(rememberScrollState()).imePadding().padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                // On phones the top bar already names the tab.
                if (showsTitle) Text("Verses", style = MaterialTheme.typography.titleLarge)
                Note("One reference or range per line. Your order is kept.")
            }
            IconButton(onClick = { showingHelp = true }) {
                Icon(Icons.AutoMirrored.Filled.HelpOutline, contentDescription = "How to write references")
            }
        }
        StudyTools(model)
        OutlinedTextField(
            value = model.input,
            onValueChange = { model.input = it },
            placeholder = { Text("John 3:16–17\nPs 23\n1 Cor 13:4–7", fontFamily = FontFamily.Monospace) },
            textStyle = MaterialTheme.typography.bodyLarge.copy(fontFamily = FontFamily.Monospace),
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Words, keyboardType = KeyboardType.Text, autoCorrectEnabled = false),
            modifier = Modifier.fillMaxWidth().heightIn(min = 158.dp, max = 260.dp).semantics { contentDescription = "Verse list" },
        )
        BookSuggestions(model)
        if (model.listCheck?.lines?.isNotEmpty() == true && model.listCheck!!.references > 1) {
            SettingsSection("Line results", initiallyExpanded = false) {
                model.listCheck?.lines?.forEach { Note(it) }
            }
        }
        ListCheckView(model.listCheck, model.error)
        if (model.busy || model.status.startsWith("Saved") || model.status.startsWith("Study")) Note(model.status)
        TranslationChooser(model)
        Button(onClick = onCompare, enabled = !model.busy, modifier = Modifier.fillMaxWidth()) { Text("Compare Verses") }
        if (model.comparison != null && model.input != model.comparedInput) {
            TextButton(onClick = model::restoreComparedList, enabled = model.canRestoreComparedList, modifier = Modifier.fillMaxWidth()) {
                Icon(Icons.AutoMirrored.Filled.Undo, contentDescription = null)
                Text(" Restore Last Compared List")
            }
        }
        VerseLimitControls(model)
        SwitchRow("Compare automatically", model.autoCompare) { model.autoCompare = it }
        // Rarely changed, so a small link rather than a button; also in the ⋮ menu.
        TextButton(onClick = chooseFolder, enabled = !model.busy) {
            Icon(Icons.AutoMirrored.Filled.MenuBook, contentDescription = null)
            Text(" Choose Bible folder…", maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall)
        }
    }
    if (showingHelp) ReferenceHelp { showingHelp = false }
}

/** The reference forms the verse list understands. */
@Composable
private fun ReferenceHelp(onDismiss: () -> Unit) {
    val rows = listOf(
        "John 3:16" to "one verse",
        "John 3:16–18" to "a range of verses",
        "John 3:16–4:2" to "a range across chapters",
        "Ps 23" to "a whole chapter",
        "Jn, 1 Cor, II Kings" to "abbreviations and Roman numerals",
        "Rom 5:8; Rom 8:1" to "several on one line, with “;”",
    )
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Writing references") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                for ((example, meaning) in rows) {
                    Row {
                        Text(example, Modifier.width(150.dp), fontFamily = FontFamily.Monospace)
                        Text(meaning, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
                Spacer(Modifier.heightIn(min = 4.dp))
                Note("Each line is compared in the order written; repeated verses are counted once.")
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text("OK") } },
    )
}

/** Problems found while typing, each with its line number; or, when the list reads cleanly, how much it selects. */
@Composable
private fun ListCheckView(check: ListCheck?, error: String) {
    val shownErrors = 4
    when {
        check != null && check.errors.isNotEmpty() -> Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            for (message in check.errors.take(shownErrors)) Problem(message)
            if (check.errors.size > shownErrors) Note("…and ${check.errors.size - shownErrors} more", MaterialTheme.colorScheme.error)
        }
        error.isNotEmpty() -> Problem(error)
        check != null && check.references > 0 -> Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Default.CheckCircle, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.width(6.dp))
            Note(summary(check))
        }
    }
}

@Composable
private fun Problem(message: String) {
    Row {
        Icon(Icons.Default.Warning, contentDescription = "Problem", tint = MaterialTheme.colorScheme.error)
        Spacer(Modifier.width(6.dp))
        Text(message, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodyMedium)
    }
}

/** "3 references · 12 verses · 1 duplicate" */
private fun summary(check: ListCheck): String {
    val parts = mutableListOf(
        if (check.references == 1) "1 reference" else "${check.references} references",
        if (check.verses == 1) "1 verse" else "${check.verses} verses",
    )
    if (check.duplicates > 0) parts += if (check.duplicates == 1) "1 duplicate" else "${check.duplicates} duplicates"
    return parts.joinToString(" · ")
}

/** Limits the comparison to the first verses; the slider reaches the list's length (at least 20). */
@Composable
private fun VerseLimitControls(model: AppViewModel) {
    Column {
        SwitchRow(if (model.limitVerses) "Only the first ${model.verseLimit} ${if (model.verseLimit == 1) "verse" else "verses"}" else "Only use the first verses of the list", model.limitVerses) {
            model.limitVerses = it
        }
        if (model.limitVerses) {
            // Not tied to the current value, so the range doesn't shift under the thumb while dragging.
            val maximum = maxOf(model.listCheck?.verses ?: model.selectedCount, 20)
            Row(verticalAlignment = Alignment.CenterVertically) {
                ValueSlider(
                    value = model.verseLimit.coerceAtMost(maximum).toFloat(),
                    onValueChange = { model.verseLimit = it.roundToInt() },
                    valueRange = 1f..maximum.toFloat(),
                    modifier = Modifier.weight(1f).semantics { contentDescription = "Number of verses" },
                )
                var text by remember(model.verseLimit) { mutableStateOf(model.verseLimit.toString()) }
                OutlinedTextField(
                    value = text,
                    onValueChange = { typed -> text = typed; typed.toIntOrNull()?.let { model.verseLimit = it } },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    modifier = Modifier.width(88.dp).padding(start = 8.dp).semantics { contentDescription = "Number of verses" },
                )
            }
            SwitchRow("Compare with the whole list", model.limitComparesWholeList) { model.limitComparesWholeList = it }
            Note(
                if (model.limitComparesWholeList) "Every verse is compared, so colors and cross-references count all of them, but only the first are shown and exported."
                else "Only the first verses are compared.",
            )
        }
    }
}
