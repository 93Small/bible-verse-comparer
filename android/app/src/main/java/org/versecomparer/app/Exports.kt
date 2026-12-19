package org.versecomparer.app

/** A file type to preview and export. */
enum class ExportKind(val label: String, val extension: String, val mimeType: String) {
    HTML("HTML", "html", "text/html"),
    PDF("PDF", "pdf", "application/pdf"),
    RTF("RTF", "rtf", "application/rtf"),
    ANKI("Anki", "apkg", "application/octet-stream"),
    CSV("CSV", "csv", "text/csv"),
    PNG("PNG", "png", "image/png"),
    SVG("SVG", "svg", "image/svg+xml");
    val images get() = this == PNG || this == SVG
    val paged get() = this == PDF || images
}

/** What to export: the compared verses themselves, flash cards made from them, or a concordance of their words. */
enum class ExportContent(val label: String) {
    VERSES("Verses"), FLASHCARDS("Flash cards"), CONCORDANCE("Word index");

    /** The formats each kind of content can be saved as. */
    val formats: List<ExportKind> get() = when (this) {
        VERSES -> listOf(ExportKind.HTML, ExportKind.PDF, ExportKind.RTF)
        FLASHCARDS -> listOf(ExportKind.PDF, ExportKind.ANKI)
        CONCORDANCE -> listOf(ExportKind.HTML, ExportKind.PDF, ExportKind.RTF, ExportKind.CSV)
    } + listOf(ExportKind.PNG, ExportKind.SVG)

    /** Whether the content is built from the verses (with their marking, word lists and cross-references). */
    val showsVerses get() = this != CONCORDANCE

    companion object {
        /** Saved content, by the macOS app's names; unknown values give Verses. */
        fun saved(label: String?): ExportContent = if (label == "Concordance") CONCORDANCE else entries.firstOrNull { it.label == label } ?: VERSES
    }
}
