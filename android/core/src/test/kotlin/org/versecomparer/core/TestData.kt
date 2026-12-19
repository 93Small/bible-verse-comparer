package org.versecomparer.core

import java.io.File
import java.util.Locale

/** Shared fixtures: the macOS app's resources, read in place from the repository. */
object TestData {
    val resources = File("../../Resources")

    /** The bundled KJV, loaded once and shared (Bible is immutable). */
    val bible: Bible by lazy {
        BibleLoader.load(File(resources, "Bible Books").listFiles()!!.map { file -> BibleFile(file.name, file.length()) { file.readBytes() } })
    }

    fun verse(number: Int, text: String, book: String = "Test", chapter: Int = 1) = Verse(book, chapter, number, text)

    fun documents(comparison: Comparison, options: Options = Options()) = Documents(comparison, options, Locale.US)

    /** Roughly Times-like widths, so page counts and fitting behave as on macOS for the cases tested. */
    val measurer = TextMeasurer { text, bold, _, size -> text.length * size * (if (bold) 0.55 else 0.5) }

    fun PdfLayout.text(page: Int? = null): String =
        (if (page == null) pages else listOf(pages[page])).joinToString("\n") { p -> p.lines.joinToString("\n") { line -> line.parts.joinToString("") { it.run.text } } }
}
