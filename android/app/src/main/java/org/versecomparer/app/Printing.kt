package org.versecomparer.app

import android.app.Activity
import android.graphics.pdf.PdfDocument
import android.os.Bundle
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.print.*

internal fun printPages(activity: Activity, name: String, painter: PagePainter) {
    val layout = painter.layout
    val manager = activity.getSystemService(PrintManager::class.java)
    val adapter = object : PrintDocumentAdapter() {
        private var attributes: PrintAttributes? = null
        override fun onLayout(old: PrintAttributes?, next: PrintAttributes, signal: CancellationSignal, result: LayoutResultCallback, extras: Bundle?) {
            if (signal.isCanceled) return result.onLayoutCancelled()
            attributes = next
            result.onLayoutFinished(PrintDocumentInfo.Builder("$name.pdf").setPageCount(layout.pages.size)
                .setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT).build(), old != next)
        }
        override fun onWrite(pages: Array<out PageRange>, destination: ParcelFileDescriptor, signal: CancellationSignal, result: WriteResultCallback) {
            val media = attributes?.mediaSize
            Thread {
                try {
                    val w = media?.let { it.widthMils * 72 / 1000 } ?: layout.pageWidth.toInt()
                    val h = media?.let { it.heightMils * 72 / 1000 } ?: layout.pageHeight.toInt()
                    val scale = minOf(w / layout.pageWidth, h / layout.pageHeight).toFloat()
                    val pdf = PdfDocument()
                    try {
                        for (i in layout.pages.indices) {
                            if (signal.isCanceled) { result.onWriteCancelled(); return@Thread }
                            if (pages.none { i in it.start..it.end }) continue
                            val page = pdf.startPage(PdfDocument.PageInfo.Builder(w, h, i + 1).create())
                            try {
                                page.canvas.translate((w - layout.pageWidth.toFloat() * scale) / 2, (h - layout.pageHeight.toFloat() * scale) / 2)
                                page.canvas.scale(scale, scale)
                                painter.draw(i, CanvasSurface(page.canvas))
                            } finally { pdf.finishPage(page) }
                        }
                        ParcelFileDescriptor.AutoCloseOutputStream(destination).use(pdf::writeTo)
                    } finally { pdf.close() }
                    if (signal.isCanceled) result.onWriteCancelled() else result.onWriteFinished(pages)
                } catch (e: Exception) { result.onWriteFailed(e.message) }
            }.start()
        }
    }
    manager.print(name, adapter, PrintAttributes.Builder().setMediaSize(PrintAttributes.MediaSize("verse", "Verse page",
        (layout.pageWidth * 1000 / 72).toInt(), (layout.pageHeight * 1000 / 72).toInt())).build())
}
