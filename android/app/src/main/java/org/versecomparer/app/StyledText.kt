package org.versecomparer.app

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.ParagraphStyle
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.BaselineShift
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextIndent
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import org.versecomparer.core.Documents
import org.versecomparer.core.Run
import org.versecomparer.core.StyledBlock

/**
 * Runs as Compose styled text, for the RTF and card previews and the marking sample. Sizes are in
 * points shown as sp. Compose has a single underline only, so the counted-word double underline shows
 * as a single one here (the exports draw it double).
 */
object StyledText {
    fun span(documents: Documents, run: Run, size: Double): SpanStyle {
        val underline = run.underline || run.doubleUnderline || run.thickUnderline
        return SpanStyle(
            color = documents.color(run).composeColor,
            background = documents.background(run)?.composeColor ?: Color.Unspecified,
            fontWeight = if (run.bold) FontWeight.Bold else null,
            fontStyle = if (run.italic) FontStyle.Italic else null,
            textDecoration = if (underline) TextDecoration.Underline else null,
            fontSize = run.fontSize(size).sp,
            baselineShift = when {
                run.subscripted -> BaselineShift(-0.25f)
                run.superscripted -> BaselineShift(0.4f)
                else -> null
            },
            fontFamily = FontFamily.Serif,
        )
    }

    fun runs(documents: Documents, runs: List<Run>, size: Double): AnnotatedString = buildAnnotatedString {
        for (run in runs) {
            pushStyle(span(documents, run, size))
            append(run.text)
            pop()
        }
    }

    /** Paragraphs, separated by a blank line when they ask for a line or more of spacing. */
    fun blocks(documents: Documents, blocks: List<StyledBlock>, size: Double): AnnotatedString = buildAnnotatedString {
        blocks.forEachIndexed { index, block ->
            val indent = if (block.hangingIndent) TextIndent(firstLine = 0.sp, restLine = (size * 1.5).sp) else null
            pushStyle(ParagraphStyle(textIndent = indent, lineHeight = 1.45.em))
            for (run in block.runs) {
                pushStyle(span(documents, run, size * block.scale))
                append(run.text)
                pop()
            }
            pop()
            if (index < blocks.size - 1 && block.spacingAfter >= 1.0) append("\n")
        }
    }
}
