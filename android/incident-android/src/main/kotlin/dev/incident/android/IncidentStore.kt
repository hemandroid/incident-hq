package dev.incident.android

import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.util.UUID

/** Encrypted on-disk queue. One file per incident: `<capturedAtMillis>-<id>.inc`. */
class IncidentStore(
    private val dir: File,
    private val cipher: PayloadCipher,
    private val maxFiles: Int = 50,
) {
    @Synchronized
    fun write(incident: JSONObject) {
        dir.mkdirs()
        val millis = parseMillis(incident.optString("captured_at"))
        // The id reaches a file name, so anything outside the whitelist (path separators, "..",
        // empty) is swapped for a random one; the incident itself is kept, since this runs on
        // the crash path and dropping it loses the report.
        val id = incident.optString("id").takeIf { SAFE_ID.matches(it) } ?: UUID.randomUUID().toString()
        val name = "$millis-$id.inc"
        val tmp = File(dir, "$name.tmp")
        val sealed = cipher.encrypt(incident.toString().toByteArray(Charsets.UTF_8))
        try {
            FileOutputStream(tmp).use { it.write(sealed); it.fd.sync() }
            if (!tmp.renameTo(File(dir, name))) throw IOException("rename failed for $name")
        } catch (e: Throwable) {
            // incFiles() ignores .tmp, so a leftover would never be reclaimed.
            tmp.delete()
            throw e
        }
        incFiles().dropLast(maxFiles).forEach { it.delete() }
    }

    @Synchronized
    fun readAll(): List<Pair<File, JSONObject>> = incFiles().mapNotNull { f ->
        try {
            f to JSONObject(String(cipher.decrypt(f.readBytes()), Charsets.UTF_8))
        } catch (e: Exception) {
            f.delete()
            null
        }
    }

    @Synchronized
    fun delete(files: List<File>) {
        files.forEach { it.delete() }
    }

    private fun incFiles(): List<File> =
        (dir.listFiles { f -> f.name.endsWith(".inc") } ?: emptyArray())
            .sortedWith(compareBy({ it.name.substringBefore('-').toLongOrNull() ?: 0L }, { it.name }))

    private fun parseMillis(iso: String): Long = try {
        parseIsoUtc(iso)
    } catch (e: Exception) {
        System.currentTimeMillis()
    }

    private companion object {
        val SAFE_ID = Regex("[A-Za-z0-9_-]{1,64}")
    }
}
