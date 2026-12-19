package org.versecomparer.app.ui

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContract
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.CompareArrows
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material.icons.automirrored.filled.Undo
import androidx.compose.material.icons.filled.FileUpload
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.RestartAlt
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material.icons.filled.Visibility
import androidx.compose.material.icons.filled.EditNote
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Checkbox
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.VerticalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.dp
import org.versecomparer.app.AppViewModel

/** The system "save as" dialog with a suggested name and the file's type. */
private class CreateFile : ActivityResultContract<Pair<String, String>, Uri?>() {
    override fun createIntent(context: Context, input: Pair<String, String>) =
        Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType(input.first).putExtra(Intent.EXTRA_TITLE, input.second)

    override fun parseResult(resultCode: Int, intent: Intent?): Uri? = if (resultCode == Activity.RESULT_OK) intent?.data else null
}

private enum class Tab(val label: String, val icon: ImageVector) {
    VERSES("Verses", Icons.Default.EditNote), PREVIEW("Preview", Icons.Default.Visibility), SETTINGS("Settings", Icons.Default.Tune)
}

/**
 * The app: the verse list, the preview and the settings. Wide windows (tablets, unfolded foldables,
 * desktop windows) show all three side by side like the Mac app; narrower ones show one at a time.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AppScreen(model: AppViewModel) {
    val exportLauncher = rememberLauncherForActivityResult(CreateFile()) { uri -> uri?.let(model::export) }
    val folderLauncher = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri -> uri?.let(model::chooseBibleFolder) }
    var tab by rememberSaveable { mutableIntStateOf(Tab.VERSES.ordinal) }
    var confirmingReset by remember { mutableStateOf(false) }
    // A compare started from the verse list shows its result in the preview, on narrow screens.
    var showPreviewAfterCompare by remember { mutableStateOf(false) }
    LaunchedEffect(model.comparisonId) {
        if (showPreviewAfterCompare) { tab = Tab.PREVIEW.ordinal; showPreviewAfterCompare = false }
    }
    val compare = { showPreviewAfterCompare = true; model.compare() }
    val imageFolder = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { it?.let(model::exportPages) }
    val export = { if (model.format.images) imageFolder.launch(null) else exportLauncher.launch(model.format.mimeType to model.exportFileName) }

    BoxWithConstraints(Modifier.fillMaxSize()) {
        val wide = maxWidth >= 1100.dp
        Scaffold(
            topBar = {
                TopAppBar(
                    title = { Text(if (wide) "Bible Verse Comparer" else Tab.entries[tab].label) },
                    actions = {
                        if (wide) {
                            TextButton(onClick = compare, enabled = !model.busy) {
                                Icon(Icons.AutoMirrored.Filled.CompareArrows, contentDescription = null)
                                Text(" Compare")
                            }
                        }
                        if (wide) {
                            Button(onClick = export, enabled = model.ready) {
                                Icon(Icons.Default.FileUpload, contentDescription = null)
                                Text(" Export ${model.format.label}")
                            }
                        } else {
                            IconButton(onClick = export, enabled = model.ready) {
                                Icon(Icons.Default.FileUpload, contentDescription = "Export ${model.format.label}")
                            }
                        }
                        AppMenu(model, chooseFolder = { folderLauncher.launch(null) }, restoreDefaults = { confirmingReset = true })
                    },
                )
            },
            bottomBar = {
                if (!wide) NavigationBar {
                    for (item in Tab.entries) {
                        NavigationBarItem(
                            selected = tab == item.ordinal,
                            onClick = { tab = item.ordinal },
                            icon = { Icon(item.icon, contentDescription = null) },
                            label = { Text(item.label) },
                        )
                    }
                }
            },
        ) { padding ->
            if (wide) {
                Row(Modifier.padding(padding).fillMaxSize()) {
                    VersePane(model, onCompare = compare, chooseFolder = { folderLauncher.launch(null) }, modifier = Modifier.width(320.dp).fillMaxHeight())
                    VerticalDivider()
                    PreviewPane(model, Modifier.weight(1f).fillMaxHeight())
                    VerticalDivider()
                    SettingsPane(model, Modifier.width(380.dp).fillMaxHeight())
                }
            } else {
                val modifier = Modifier.padding(padding).fillMaxSize()
                when (Tab.entries[tab]) {
                    Tab.VERSES -> VersePane(model, onCompare = compare, chooseFolder = { folderLauncher.launch(null) }, modifier = modifier, showsTitle = false)
                    Tab.PREVIEW -> PreviewPane(model, modifier)
                    Tab.SETTINGS -> SettingsPane(model, modifier)
                }
            }
        }
    }

    if (confirmingReset) {
        AlertDialog(
            onDismissRequest = { confirmingReset = false },
            title = { Text("Restore default settings?") },
            text = { Text("This resets all export, flash-card, page-design, marking and cross-reference options, the export format and file name, Compare by, the verse limit, automatic comparing and the Bible folder. Your lists, notes and saved styles are kept.") },
            confirmButton = { TextButton(onClick = { confirmingReset = false; model.restoreDefaults() }) { Text("Restore Defaults") } },
            dismissButton = { TextButton(onClick = { confirmingReset = false }) { Text("Cancel") } },
        )
    }
}

/** The commands the Mac app keeps in its menu bar. */
@Composable
private fun AppMenu(model: AppViewModel, chooseFolder: () -> Unit, restoreDefaults: () -> Unit) {
    var open by remember { mutableStateOf(false) }
    val activity = androidx.activity.compose.LocalActivity.current
    var recent by remember { mutableStateOf(false) }
    var help by remember { mutableStateOf(false) }
    val openStudy = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { it?.let { model.studyDocument(it, false) } }
    val saveStudy = rememberLauncherForActivityResult(CreateFile()) { it?.let { model.studyDocument(it, true) } }
    val openList = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { it?.let { model.listDocument(it, false) } }
    val saveList = rememberLauncherForActivityResult(CreateFile()) { it?.let { model.listDocument(it, true) } }
    if (recent) AlertDialog(onDismissRequest = { recent = false }, title = { Text("Recent verse lists") }, text = {
        androidx.compose.foundation.layout.Column {
            model.recent.forEach { entry ->
                TextButton(onClick = { recent = false; model.listDocument(Uri.parse(entry.substringBefore('\t')), false) }) { Text(entry.substringAfter('\t')) }
            }
        }
    }, confirmButton = { TextButton(onClick = { recent = false; model.clearRecent() }) { Text("Clear recent") } })
    if (help) HelpDialog { help = false }
    IconButton(onClick = { open = true }) { Icon(Icons.Default.MoreVert, contentDescription = "More") }
    DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
        @Composable fun action(label: String, enabled: Boolean = true, click: () -> Unit) {
            DropdownMenuItem(text = { Text(label) }, enabled = enabled && !model.busy, onClick = { open = false; click() })
        }
        action("Undo", model.canUndo) { model.undo() }
        action("Redo", model.canRedo) { model.undo(true) }
        HorizontalDivider()
        action("Open study…") { openStudy.launch(arrayOf("*/*")) }
        if (model.studyUri != null) action("Save study") { model.studyUri?.let { model.studyDocument(it, true) } }
        action("Save study as…") { saveStudy.launch("application/octet-stream" to model.filename + ".vstudy") }
        HorizontalDivider()
        action("Open verse list…") { openList.launch(arrayOf("text/*", "application/octet-stream")) }
        action("Open recent…", model.recent.isNotEmpty()) { recent = true }
        if (model.listFile != null) action("Save verse list") { model.listFile?.let { model.listDocument(it, true) } }
        action("Save verse list as…") { saveList.launch("text/plain" to "Verses.txt") }
        action("Print…", model.ready && activity != null) { activity?.let(model::print) }
        action("Help and credits") { help = true }
        HorizontalDivider()
        DropdownMenuItem(
            text = { Text("Compare automatically") },
            leadingIcon = { Checkbox(checked = model.autoCompare, onCheckedChange = null) },
            onClick = { model.autoCompare = !model.autoCompare },
        )
        DropdownMenuItem(
            text = { Text("Restore last compared list") },
            leadingIcon = { Icon(Icons.AutoMirrored.Filled.Undo, contentDescription = null) },
            enabled = model.canRestoreComparedList,
            onClick = { open = false; model.restoreComparedList() },
        )
        HorizontalDivider()
        DropdownMenuItem(
            text = { Text("Choose Bible folder…") },
            leadingIcon = { Icon(Icons.AutoMirrored.Filled.MenuBook, contentDescription = null) },
            enabled = !model.busy,
            onClick = { open = false; chooseFolder() },
        )
        DropdownMenuItem(
            text = { Text("Use bundled KJV") },
            enabled = !model.busy && !model.isKjv,
            onClick = { open = false; model.useBundledBible() },
        )
        HorizontalDivider()
        DropdownMenuItem(
            text = { Text("Restore default settings…") },
            leadingIcon = { Icon(Icons.Default.RestartAlt, contentDescription = null) },
            onClick = { open = false; restoreDefaults() },
        )
    }
}
