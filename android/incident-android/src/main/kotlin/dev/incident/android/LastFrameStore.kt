package dev.incident.android

import java.io.File
import java.io.FileOutputStream
import java.io.IOException

/**
 * The last masked frame, sealed with the queue's cipher. The file's modified time is when the screen
 * last looked like this, so unchanged pixels only move the time and never rewrite the file.
 */
internal class LastFrameStore(private val dir: File, private val cipher: PayloadCipher) {
    class Frame(val png: ByteArray, val capturedAtMs: Long)

    private val current = File(dir, "last-frame.bin")
    private val previous = File(dir, "previous-frame.bin")

    @Synchronized
    fun write(png: ByteArray, nowMs: Long) {
        dir.mkdirs()
        val tmp = File(dir, "last-frame.bin.tmp")
        try {
            FileOutputStream(tmp).use { it.write(cipher.encrypt(png)); it.fd.sync() }
            if (!tmp.renameTo(current)) throw IOException("rename failed")
            current.setLastModified(nowMs)
        } catch (e: Throwable) {
            tmp.delete()
            throw e
        }
    }

    @Synchronized
    fun touch(nowMs: Long) {
        if (current.isFile) current.setLastModified(nowMs)
    }

    @Synchronized fun read(): Frame? = read(current)

    @Synchronized fun clear() { current.delete() }

    /** At start-up, before this launch can overwrite it: keeps last launch's frame for its native crash. */
    @Synchronized
    fun rotate() {
        previous.delete()
        if (current.isFile) current.renameTo(previous)
    }

    @Synchronized fun takePrevious(): Frame? = read(previous).also { previous.delete() }

    @Synchronized
    fun clearAll() {
        current.delete()
        previous.delete()
    }

    private fun read(file: File): Frame? = try {
        if (file.isFile) Frame(cipher.decrypt(file.readBytes()), file.lastModified()) else null
    } catch (_: Exception) {
        // Unreadable (corrupt or key lost): it can never be shown, so drop it.
        file.delete()
        null
    }
}
