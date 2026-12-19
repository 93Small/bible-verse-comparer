package org.versecomparer.core

import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.io.InputStream

/** Build-time compiler and reader for the immutable, bundled Bibles. Custom files still use BibleLoader. */
object BookAssets {
    @JvmStatic fun main(args: Array<String>) {
        val output = File(args[1]).apply { mkdirs() }
        for (translation in Translation.entries) {
            val files = File(args[0], translation.folder).listFiles()!!
            val bible = BibleLoader.load(files.map { BibleFile(it.name, it.length(), it::readBytes) })
            val verses = File(output, "${translation.name}.verses")
            DataOutputStream(verses.outputStream().buffered()).use { out ->
                out.writeInt(bible.books.size)
                bible.books.values.forEach { rows ->
                    out.writeUTF(rows.first().book)
                    out.writeInt(rows.size)
                    for (v in rows) {
                        out.writeInt(v.chapter)
                        out.writeInt(v.number)
                        out.writeUTF(v.text)
                    }
                }
            }
            check(verses.inputStream().use(::read).books == bible.books)
            DataOutputStream(File(output, "${translation.name}.search").outputStream().buffered()).use { BibleSearch(bible).write(it) }
        }
    }

    fun read(source: InputStream): Bible {
        val data = DataInputStream(source.buffered(65536))
        val verses = ArrayList<Verse>(31102)
        repeat(data.readInt()) {
            val book = data.readUTF()
            repeat(data.readInt()) { verses += Verse(book, data.readInt(), data.readInt(), data.readUTF()) }
        }
        return Bible(verses)
    }
}
