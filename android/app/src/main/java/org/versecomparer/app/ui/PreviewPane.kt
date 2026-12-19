package org.versecomparer.app.ui

import android.graphics.Bitmap
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.OutlinedTextField
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.foundation.layout.PaddingValues
import kotlinx.coroutines.launch
import org.versecomparer.app.PreviewRow
import org.versecomparer.core.Documents
import org.versecomparer.core.Run
import org.versecomparer.app.ExportKind
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.NavigateBefore
import androidx.compose.material.icons.automirrored.filled.NavigateNext
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.BaselineShift
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.versecomparer.app.AppViewModel
import org.versecomparer.app.ExportContent
import org.versecomparer.app.Preview
import org.versecomparer.app.StyledText
import org.versecomparer.app.composeColor
import org.versecomparer.core.ComparisonUnit
import org.versecomparer.core.CountStyle
import org.versecomparer.core.Options
import org.versecomparer.core.RgbColor

/** What to export and in which format, a key to the markings, messages, the preview, and the status. */
@Composable
fun PreviewPane(model: AppViewModel, modifier: Modifier = Modifier) {
    Column(modifier) {
        Box(Modifier.padding(horizontal = 12.dp)) { OutputChoices(model) }
        HorizontalDivider()
        if (model.input != model.comparedInput && model.showsComparison) {
            ListChangedBar(model)
            HorizontalDivider()
        }
        Messages(model)
        Box(Modifier.weight(1f).fillMaxWidth()) {
            val preview = model.preview
            when {
                !model.showsComparison -> Placeholder(if (model.busy) "" else "Compare the verse list to see the preview.")
                preview == null -> Placeholder(if (model.error.isEmpty()) "Preparing preview…" else "")
                else -> key(model.comparisonId, model.content, model.format) { Reader(model, preview) }
            }
        }
        StatusBar(model)
    }
}

@Composable
private fun Placeholder(text: String) {
    Box(Modifier.fillMaxSize().padding(24.dp), contentAlignment = Alignment.Center) {
        if (text.isEmpty()) CircularProgressIndicator() else Text(text, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/** Shown while the list differs from the compared one (without automatic comparing). */
@Composable
private fun ListChangedBar(model: AppViewModel) {
    Row(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.secondaryContainer).padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
        Text("The verse list has changed since this was compared.", Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSecondaryContainer)
        TextButton(onClick = model::restoreComparedList, enabled = model.canRestoreComparedList) { Text("Restore") }
        TextButton(onClick = model::compare, enabled = !model.busy) { Text("Compare") }
    }
}

@Composable
private fun Messages(model: AppViewModel) {
    if (model.error.isEmpty() && model.warnings.isEmpty()) return
    Column(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        if (model.error.isNotEmpty()) Row {
            Icon(Icons.Default.Warning, contentDescription = "Error", tint = MaterialTheme.colorScheme.error)
            Spacer(Modifier.width(6.dp))
            Text(model.error, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodyMedium)
        }
        if (model.warnings.isNotEmpty()) {
            val names = model.warnings.take(3).joinToString(", ") + if (model.warnings.size > 3) " and ${model.warnings.size - 3} more" else ""
            Note("Continued onto the next page: $names.")
        }
    }
}

@Composable
private fun StatusBar(model: AppViewModel) {
    Surface(tonalElevation = 2.dp) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            if (model.busy) {
                CircularProgressIndicator(Modifier.size(14.dp), strokeWidth = 2.dp)
                Spacer(Modifier.width(8.dp))
            }
            Text(model.status, maxLines = 1, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

private class PdfPages(file: File) {
    private val descriptor = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
    private val renderer = PdfRenderer(descriptor)
    private var closed = false
    val pageCount = renderer.pageCount
    /** Width over height; every page of an export has the same size. */
    val aspect: Float = if (pageCount == 0) 0.77f else renderer.openPage(0).use { it.width.toFloat() / it.height }

    fun render(index: Int, width: Int): ImageBitmap? = synchronized(this) {
        if (closed || width <= 0) return null
        renderer.openPage(index).use { page ->
            val bitmap = Bitmap.createBitmap(width, (width * page.height / page.width.toFloat()).toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)
            bitmap.eraseColor(android.graphics.Color.WHITE)
            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            bitmap.asImageBitmap()
        }
    }

    fun close() = synchronized(this) {
        closed = true
        renderer.close()
        descriptor.close()
    }
}

private data class Hit(val row: Int, val range: IntRange)
private fun fold(text: String) = java.text.Normalizer.normalize(text.lowercase(), java.text.Normalizer.Form.NFD)
    .filterNot { it.category == CharCategory.NON_SPACING_MARK }

@Composable
private fun Reader(model: AppViewModel, preview: Preview) {
    val docs = preview.docs
    val rows = preview.rows
    val state = rememberLazyListState()
    val scope = rememberCoroutineScope()
    val history = remember { mutableStateListOf<Int>() }
    var word by remember { mutableStateOf<String?>(null) }
    var verse by remember { mutableStateOf<Int?>(null) }
    var tool by rememberSaveable { mutableStateOf("") }
    var query by rememberSaveable { mutableStateOf("") }
    var zoom by rememberSaveable { mutableFloatStateOf(1f) }
    var side by rememberSaveable { mutableStateOf("Both") }
    var hit by remember { mutableIntStateOf(0) }
    val matches by produceState(emptyList<Hit>(), query, rows, tool, side) {
        value = emptyList()
        if (tool == "Find" && query.isNotBlank()) {
            val target = fold(query)
            if (target.isNotEmpty()) value = withContext(Dispatchers.Default) {
                buildList {
                    rows.forEachIndexed { i, row ->
                        if (row.card != null && side != "Both" && row.card != side) return@forEachIndexed
                        val text = fold(row.text)
                        var start = text.indexOf(target)
                        while (start >= 0) {
                            add(Hit(i, start until start + target.length))
                            start = text.indexOf(target, start + target.length)
                        }
                    }
                }
            }
        }
    }
    val selected = matches.getOrNull(hit)
    LaunchedEffect(selected) { selected?.let { state.scrollToItem(it.row) } }
    fun go(i: Int, back: Boolean = false) {
        if (!back) history.add(state.firstVisibleItemIndex)
        scope.launch { state.scrollToItem(i.coerceIn(0, rows.lastIndex.coerceAtLeast(0))) }
    }
    fun jump(i: Int) {
        val dest = preview.destinations[i]
        if (dest != null) go(dest + if (side == "Back" && rows.getOrNull(dest)?.card == "Front") 1 else 0)
        else verse = i
    }
    fun tap(run: Run) {
        run.target?.let { jump(it) }
        run.wordKey?.let { word = it }
    }
    val pages = remember(preview) { (preview as? Preview.Pdf)?.let { runCatching { PdfPages(it.file) }.getOrNull() } }
    DisposableEffect(pages) { onDispose { pages?.close() } }
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.horizontalScroll(rememberScrollState()), verticalAlignment = Alignment.CenterVertically) {
            if (history.isNotEmpty()) TextButton(onClick = { go(history.removeAt(history.lastIndex), true) }) { Text("Back") }
            for (item in listOf("Find", if (model.content == ExportContent.CONCORDANCE) "Filter" else "Go to", "Key")) {
                TextButton(onClick = { tool = if (tool == item) "" else item; query = ""; hit = 0 }) { Text(item) }
            }
            TextButton(onClick = { zoom = maxOf(.6f, zoom - .15f) }) { Text("A−") }
            TextButton(onClick = { zoom = 1f }) { Text("${Math.round(zoom * 100)}%") }
            TextButton(onClick = { zoom = minOf(3f, zoom + .15f) }) { Text("A+") }
            if (model.format == ExportKind.ANKI) Dropdown(null, side, listOf("Both", "Front", "Back"), { it }) { side = it }
        }
        when (tool) {
            "Key" -> Text(StyledText.runs(docs, docs.marking.key(), 13.0), color = Color.Black,
                modifier = Modifier.fillMaxWidth().background(Color.White).heightIn(max = 96.dp).verticalScroll(rememberScrollState()).padding(8.dp))
            "Filter" -> Column(Modifier.padding(horizontal = 12.dp)) {
                IndexControls(model)
                Row(Modifier.horizontalScroll(rememberScrollState())) {
                    rows.forEachIndexed { index, row -> row.letter?.let { TextButton(onClick = { go(index) }) { Text(it) } } }
                }
            }
            "Find" -> Row(Modifier.padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                OutlinedTextField(query, { query = it; hit = 0 }, Modifier.weight(1f), label = { Text("Find in preview") }, singleLine = true)
                Text(if (matches.isEmpty()) "  0" else "  ${hit + 1}/${matches.size}")
                IconButton(enabled = matches.isNotEmpty(), onClick = { hit = (hit + matches.size - 1) % matches.size }) {
                    Icon(Icons.AutoMirrored.Filled.NavigateBefore, "Previous match")
                }
                IconButton(enabled = matches.isNotEmpty(), onClick = { hit = (hit + 1) % matches.size }) {
                    Icon(Icons.AutoMirrored.Filled.NavigateNext, "Next match")
                }
            }
            "Go to" -> {
                val verses = docs.comparison.verses
                val selectedRefs = remember(query) { model.bible?.select(query)?.verses?.map { it.reference }?.toSet().orEmpty() }
                AlertDialog(onDismissRequest = { tool = "" }, title = { Text("Go to verse") },
                    text = { Column {
                        Field("Book or reference", query) { query = it }
                        LazyColumn(Modifier.heightIn(max = 350.dp)) {
                            items(docs.comparison.shown.filter { verses[it].verse.reference.contains(query, true) ||
                                verses[it].verse.reference in selectedRefs || docs.reference(it).contains(query, true) }) { i ->
                                TextButton(onClick = { tool = ""; jump(i) }) { Text(verses[i].verse.reference) }
                            }
                        }
                    } }, confirmButton = { TextButton(onClick = { tool = "" }) { Text("Close") } })
            }
        }
        HorizontalDivider()
        BoxWithConstraints(Modifier.fillMaxSize().background(if (pages == null) Color.White else MaterialTheme.colorScheme.surfaceVariant)) {
            val width = constraints.maxWidth
            val scale = if (pages == null) 1f else zoom
            val pageWidth = maxWidth * scale
            val scroll = if (scale > 1f) Modifier.horizontalScroll(rememberScrollState()) else Modifier
            Box(scroll) {
                LazyColumn(Modifier.width(pageWidth).fillMaxHeight(), state = state, contentPadding = PaddingValues(12.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    items(rows.size) { index ->
                        val row = rows[index]
                        if (row.card != null && side != "Both" && side != row.card) return@items
                        val highlight = selected?.takeIf { it.row == index }?.range
                        if (pages != null && preview is Preview.Pdf) {
                            val bitmap by produceState<ImageBitmap?>(null, pages, index, width, scale) {
                                value = withContext(Dispatchers.IO) { pages.render(index, (width * scale).toInt().coerceAtMost(3200)) }
                            }
                            val page = preview.layout.pages[index]
                            Box(Modifier.fillMaxWidth().aspectRatio(pages.aspect).background(Color.White)
                                .border(if (highlight == null) 1.dp else 3.dp, if (highlight == null) Color.LightGray else Color(0xfff2aa00))
                                .pointerInput(preview, index) {
                                    detectTapGestures { point ->
                                        val x = point.x * preview.layout.pageWidth / size.width
                                        val y = preview.layout.pageHeight * (1 - point.y / size.height)
                                        val line = page.lines.firstOrNull { y in (it.baseline - it.pointSize * .55)..(it.baseline + it.pointSize) }
                                        line?.parts?.firstOrNull { x in it.x..it.x + it.width }?.let { tap(it.run) }
                                    }
                                }) {
                                bitmap?.let { Image(it, "Page ${index + 1}", Modifier.fillMaxSize()) }
                            }
                        } else {
                            Column {
                                if (row.card != null) Text("Card ${index / 2 + 1} · ${row.card}", color = Color.DarkGray, style = MaterialTheme.typography.labelMedium)
                                PreviewText(row, docs, zoom, highlight, ::tap)
                                if (row.card != null) HorizontalDivider()
                            }
                        }
                    }
                }
            }
        }
    }
    word?.let { key ->
        val c = docs.comparison
        val references = c.references[key].orEmpty()
        val forms = references.flatMap { i -> c.verses[i].words.filter { it.key == key }.map { it.form } }.distinct()
        AlertDialog(onDismissRequest = { word = null }, title = { Text(forms.joinToString(", ")) },
            text = { LazyColumn(Modifier.heightIn(max = 420.dp)) {
                item { Text("${c.counts[key]} occurrences · ${references.size} verses") }
                if (key.firstOrNull()?.isUpperCase() == true) item { Text(c.strongs?.display(key, true) ?: key) }
                items(references) { i -> TextButton(onClick = { word = null; jump(i) }) { Text(c.verses[i].verse.reference) } }
            } },
            confirmButton = { TextButton(onClick = { word = null; query = forms.firstOrNull().orEmpty(); tool = "Find"; hit = 0 }) { Text("Find in preview") } },
            dismissButton = { TextButton(onClick = { word = null }) { Text("Close") } })
    }
    verse?.let { i ->
        val v = docs.comparison.verses[i].verse
        AlertDialog(onDismissRequest = { verse = null }, title = { Text(v.reference) }, text = { Text(v.text) },
            confirmButton = { TextButton(onClick = { verse = null }) { Text("Close") } })
    }
}

@Composable
private fun PreviewText(row: PreviewRow, docs: Documents, zoom: Float, match: IntRange?, tap: (Run) -> Unit) {
    var layout by remember { mutableStateOf<TextLayoutResult?>(null) }
    val text = remember(row, zoom, match) {
        buildAnnotatedString {
            append(StyledText.runs(docs, row.runs, row.size * zoom))
            if (match != null && match.last < length) addStyle(SpanStyle(background = Color.Yellow, color = Color.Black), match.first, match.last + 1)
        }
    }
    Text(text, color = Color.Black, lineHeight = (row.size * zoom * 1.55).sp, onTextLayout = { layout = it },
        modifier = Modifier.fillMaxWidth().pointerInput(row, tap) {
            detectTapGestures { point ->
                val offset = layout?.getOffsetForPosition(point) ?: return@detectTapGestures
                var end = 0
                row.runs.firstOrNull { end += it.text.length; offset < end }?.let(tap)
            }
        })
}
