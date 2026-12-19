package org.versecomparer.app

import android.content.Context
import android.net.Uri
import androidx.documentfile.provider.DocumentFile
import java.io.File
import java.util.UUID
import org.versecomparer.core.AppFailure
import org.versecomparer.core.BibleFile
import org.versecomparer.core.RgbColor
import org.versecomparer.core.WordList

/** The Bible JSON files: the bundled KJV in the APK's assets, or a folder the user chose. */
object BibleFiles {
    fun bundled(context: Context, translation: org.versecomparer.core.Translation = org.versecomparer.core.Translation.KJV) =
        context.assets.open("${translation.name}.verses").use(org.versecomparer.core.BookAssets::read)

    /**
     * The JSON files in a folder chosen with the system picker. A chosen folder is untrusted, so the loader
     * checks the sizes the provider reports before any file is read.
     */
    fun folder(context: Context, tree: Uri): List<BibleFile> {
        val folder = DocumentFile.fromTreeUri(context, tree) ?: throw AppFailure("The Bible folder can't be opened.")
        if (!folder.canRead()) throw AppFailure("The Bible folder can't be read. Choose it again.")
        return folder.listFiles().filter { it.isFile }.mapNotNull { file ->
            val name = file.name ?: return@mapNotNull null
            BibleFile(name, file.length()) {
                context.contentResolver.openInputStream(file.uri)?.use { it.readLimited(org.versecomparer.core.BibleLoader.MAX_BOOK_FILE_SIZE) } ?: throw AppFailure("$name can't be read.")
            }
        }
    }

    /** The folder's name, for the "Bible:" label. */
    fun folderName(context: Context, tree: Uri): String =
        DocumentFile.fromTreeUri(context, tree)?.name ?: tree.lastPathSegment ?: "Chosen folder"
}

object BuiltInWordLists {
    /** A built-in list from the APK's assets, switched off until chosen. */
    fun load(context: Context, name: String, color: RgbColor): WordList? = runCatching {
        WordList.builtInList(name, context.assets.open("Word Lists/$name.txt").use { it.readBytes().decodeToString() }, color)
    }.getOrNull()
}

/**
 * Copies of the background images the user chose, in the app's own storage, so they keep working if the
 * original is moved or deleted. Each import gets its own folder; a stored name is "<UUID>/<file name>".
 */
class BackgroundStore(context: Context) {
    private val root = File(context.filesDir, "backgrounds")
    private val fontDir = File(context.filesDir, "fonts")
    fun face(name: String): android.graphics.Typeface {
        val file = File(fontDir, name)
        if (file.parentFile == fontDir && file.isFile) return android.graphics.Typeface.Builder(file).build() ?: android.graphics.Typeface.SERIF
        return android.graphics.Typeface.create(name.takeIf { it in listOf("sans-serif", "sans-serif-condensed", "cursive", "monospace") } ?: "serif", 0)
    }

    /** Copies an image into the store, after checking it is one, and returns its stored name. */
    fun import(context: Context, uri: Uri): String {
        val resolver = context.contentResolver
        val name = DocumentFile.fromSingleUri(context, uri)?.name?.replace('/', '_') ?: "Background"
        val size = DocumentFile.fromSingleUri(context, uri)?.length() ?: 0
        if (size > MAXIMUM_SIZE) throw AppFailure("“$name” is larger than 50 MB, too big for a background.")
        val folder = File(root, UUID.randomUUID().toString()).apply { mkdirs() }
        val file = File(folder, name)
        resolver.openInputStream(uri)?.use { input -> file.outputStream().use { output ->
            val buffer = ByteArray(32768)
            var count = 0L
            while (true) {
                val length = input.read(buffer)
                if (length < 0) break
                count += length
                if (count > MAXIMUM_SIZE) throw AppFailure("Background exceeds 50 MB.")
                output.write(buffer, 0, length)
            }
        } } ?: throw AppFailure("“$name” can't be read.")
        if (PageImages.size(file) == null) {
            folder.deleteRecursively()
            throw AppFailure("“$name” isn't an image Android can open. Choose a JPEG, PNG, WebP, HEIF or PDF.")
        }
        return "${folder.name}/$name"
    }

    fun restore(key: String, data: ByteArray): String {
        val name = key.substringAfterLast('/')
        if (name.isBlank() || name in setOf(".", "..") || data.size > MAXIMUM_SIZE) throw AppFailure("Invalid background.")
        val folder = File(root, UUID.randomUUID().toString()).apply { mkdirs() }
        val file = File(folder, name)
        file.writeBytes(data)
        if (PageImages.size(file) == null) {
            folder.deleteRecursively()
            throw AppFailure("This study uses an unsupported background image.")
        }
        return "${folder.name}/$name"
    }

    /** The stored file for a name, or null if the name is damaged or points outside the store. */
    fun file(name: String): File? {
        val file = File(root, name).canonicalFile
        return file.takeIf { it.path.startsWith(root.canonicalPath + File.separator) && it.isFile }
    }

    /** Deletes stored images no longer named in the settings. */
    fun removeUnused(keeping: Set<String?>) {
        val kept = keeping.filterNotNull().map { it.substringBefore('/') }.toSet()
        root.listFiles()?.filter { it.name !in kept }?.forEach { it.deleteRecursively() }
    }

    companion object {
        const val MAXIMUM_SIZE = 50L * 1_048_576
        /** The original file name, for display. */
        fun displayName(name: String) = name.substringAfter('/')
    }
}

fun java.io.InputStream.readLimited(limit: Int): ByteArray {
    val output = java.io.ByteArrayOutputStream()
    val buffer = ByteArray(16384)
    while (true) {
        val n = read(buffer)
        if (n < 0) break
        if (output.size() + n > limit) throw AppFailure("File exceeds the ${limit / 1_000_000} MB limit.")
        output.write(buffer, 0, n)
    }
    return output.toByteArray()
}
