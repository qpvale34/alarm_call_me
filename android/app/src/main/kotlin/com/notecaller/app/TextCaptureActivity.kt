package com.notecaller.app

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors

/** Chooser target for text and images; forwards captured data to the canonical Flutter route. */
class TextCaptureActivity : Activity() {
    companion object {
        internal const val EXTRA_CAPTURE_TEXT = "natural_note_text"
        private const val MAX_IMAGES = 10
        private const val MAX_IMAGE_BYTES = 20L * 1024L * 1024L
        private val copyExecutor = Executors.newSingleThreadExecutor()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val source = intent
        val text = extractText(source)
        val images = extractImageUris(source)
        if (images.isEmpty()) {
            if (!text.isNullOrBlank()) openNaturalNote(emptyList(), text)
            finish()
            return
        }
        copyExecutor.execute {
            val saved = copyImages(images)
            runOnUiThread {
                if (saved.isNotEmpty() || !text.isNullOrBlank()) openNaturalNote(saved, text)
                finish()
            }
        }
    }

    private fun openNaturalNote(images: List<String>, text: String?) {
        try {
            val uri = Uri.parse("notecaller://natural_note").buildUpon().apply {
                images.forEach { appendQueryParameter("image", it) }
            }.build()
            startActivity(Intent(this, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                data = uri
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                setPackage(packageName)
                if (!text.isNullOrBlank()) putExtra(EXTRA_CAPTURE_TEXT, text)
            })
        } catch (error: Exception) {
            // The shared text and URI must never be written to logs.
        }
    }

    private fun extractText(source: Intent?): String? {
        val key = when (source?.action) {
            Intent.ACTION_PROCESS_TEXT -> Intent.EXTRA_PROCESS_TEXT
            Intent.ACTION_SEND, Intent.ACTION_SEND_MULTIPLE -> Intent.EXTRA_TEXT
            else -> return null
        }
        return try { source.getCharSequenceExtra(key)?.toString() } catch (_: Exception) { null }
    }

    private fun extractImageUris(source: Intent?): List<Uri> {
        if (source == null || source.action !in setOf(Intent.ACTION_SEND, Intent.ACTION_SEND_MULTIPLE)) return emptyList()
        val candidates = LinkedHashSet<Uri>()
        try {
            when (source.action) {
                Intent.ACTION_SEND -> (source.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))?.let(candidates::add)
                Intent.ACTION_SEND_MULTIPLE -> source.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)?.forEach(candidates::add)
            }
        } catch (error: Exception) { /* Ignore malformed untrusted extras without logging their values. */ }
        try {
            source.clipData?.let { clip ->
                for (i in 0 until clip.itemCount) clip.getItemAt(i).uri?.let(candidates::add)
            }
        } catch (error: Exception) { /* Ignore malformed untrusted clip data without logging its values. */ }
        return candidates.asSequence().filter { uri ->
            try { contentResolver.getType(uri)?.startsWith("image/", ignoreCase = true) == true }
            catch (_: Exception) { false }
        }.take(MAX_IMAGES).toList()
    }

    private fun copyImages(uris: List<Uri>): List<String> {
        val directory = File(filesDir, "shared_images")
        if (!directory.exists() && !directory.mkdirs()) return emptyList()
        val saved = mutableListOf<String>()
        for (uri in uris) {
            val mime = try { contentResolver.getType(uri)?.lowercase() } catch (_: Exception) { null }
            val extension = when (mime) {
                "image/jpeg", "image/jpg" -> "jpg"
                "image/png" -> "png"
                "image/webp" -> "webp"
                "image/gif" -> "gif"
                "image/heic" -> "heic"
                else -> continue
            }
            val name = "${UUID.randomUUID()}.$extension"
            val target = File(directory, name)
            try {
                val input = contentResolver.openInputStream(uri) ?: continue
                input.use { stream ->
                    target.outputStream().use { output ->
                        val buffer = ByteArray(8192)
                        var total = 0L
                        while (true) {
                            val count = stream.read(buffer)
                            if (count < 0) break
                            total += count
                            if (total > MAX_IMAGE_BYTES) throw IllegalArgumentException("Shared image too large")
                            output.write(buffer, 0, count)
                        }
                    }
                }
                if (target.length() > 0L) saved.add(name) else target.delete()
            } catch (error: Exception) {
                target.delete()
                // Do not log private shared URIs or filenames.
            }
        }
        return saved
    }
}
