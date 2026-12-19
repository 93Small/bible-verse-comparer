package org.versecomparer.app

import android.database.sqlite.SQLiteDatabase
import java.io.File
import org.versecomparer.core.Anki
import org.versecomparer.core.Documents

/** Writes the core's Anki collection rows to an SQLite file and packs it as an .apkg. */
object AnkiWriter {
    fun pack(cacheDir: File, documents: Documents, deckName: String): ByteArray {
        val collection = Anki.collection(documents, deckName)
        val file = File.createTempFile("collection", ".anki2", cacheDir)
        file.delete()
        try {
            // NO_LOCALIZED_COLLATORS keeps Android's android_metadata table out of the collection.
            val db = SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.CREATE_IF_NECESSARY or SQLiteDatabase.NO_LOCALIZED_COLLATORS)
            try {
                // One self-contained file: no write-ahead log beside it.
                db.disableWriteAheadLogging()
                db.rawQuery("PRAGMA journal_mode=DELETE", null).use { it.moveToFirst() }
                Anki.SCHEMA.forEach(db::execSQL)
                db.beginTransaction()
                try {
                    fun insert(sql: String, rows: List<List<String>>) {
                        db.compileStatement(sql).use { statement ->
                            for (row in rows) {
                                statement.clearBindings()
                                row.forEachIndexed { i, value -> statement.bindString(i + 1, value) }
                                statement.executeInsert()
                            }
                        }
                    }
                    insert(Anki.INSERT_COL, listOf(collection.col))
                    insert(Anki.INSERT_NOTE, collection.notes)
                    insert(Anki.INSERT_CARD, collection.cards)
                    db.setTransactionSuccessful()
                } finally {
                    db.endTransaction()
                }
            } finally {
                db.close()
            }
            return Anki.pack(file.readBytes())
        } finally {
            file.delete()
            File(file.path + "-journal").delete()
        }
    }
}
