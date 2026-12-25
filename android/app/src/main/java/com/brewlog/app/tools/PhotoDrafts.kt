package com.brewlog.app.tools

import java.io.File
import java.util.UUID

/**
 * A photo picked in the bean editor but not saved yet, as a file in [dir] (the cache). The editor keeps only its name, so
 * the photo is still there after folding the phone or when Android closed the app in the background.
 */
class PhotoDrafts(private val dir: File) {
    /** Stores [bytes] in place of the draft [name] and returns the new name, null when the photo was removed. */
    fun replace(name: String?, bytes: ByteArray?): String? {
        // Drafts of editors that were left without saving.
        val old = System.currentTimeMillis() - MAX_AGE_MS
        dir.listFiles { file -> file.name.startsWith(PREFIX) && (file.name == name || file.lastModified() < old) }?.forEach { it.delete() }
        if (bytes == null) return null
        val next = PREFIX + UUID.randomUUID() + ".jpg"
        // Without a file (storage full) the photo only lasts as long as the screen.
        runCatching { dir.mkdirs(); File(dir, next).writeBytes(bytes) }
        return next
    }

    /** The photo to show again: none if it was removed (no [name]), the [stored] one if the system has cleared the draft. */
    fun restore(name: String?, stored: ByteArray?): ByteArray? =
        if (name == null) null else runCatching { File(dir, name).readBytes() }.getOrNull() ?: stored

    private companion object {
        const val PREFIX = "draft-"
        const val MAX_AGE_MS = 7 * 24 * 60 * 60 * 1000L
    }
}
