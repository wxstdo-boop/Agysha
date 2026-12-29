package com.wetcorp.agysha.voice

import java.io.File
import java.io.DataInputStream
import java.security.MessageDigest

/** No executable graph supplied by a picker is opened before verifying the
 * app-pinned graph hash. The remaining 256 numbers are a speaker profile. */
internal class LocalVoicePack(private val root: File) {
    private val current = File(root, "active")
    private val backup = File(root, "previous")
    private val pending = File(root, "pending")
    val installed get() = current.isDirectory || backup.isDirectory

    fun open(krai: (() -> ByteArray)? = null): AdaToneTransfer? {
        if (!current.isDirectory && backup.isDirectory) check(backup.renameTo(current))
        if (!current.isDirectory) return null
        // Keep custom profiles intact. Existing v1 installs already have the
        // same pinned converter, only the factory speaker needs updating.
        val profile = File(current, "profile").readBytes()
        val fingerprint = MessageDigest.getInstance("SHA-256").digest(profile)
            .joinToString("") { "%02x".format(it) }
        val speaker = if (krai != null && fingerprint ==
            "4964451309c180e352a1349c06137c06f16c38da4a0c9e4ed102d116c2a6aea8"
        ) krai() else profile
        return AdaToneTransfer(File(current, "voice.onnx"), speaker)
    }

    fun replace(source: File?) {
        if (source == null) {
            check(root.deleteRecursively())
            return
        }
        require(source.isFile && source.length() == 8L + 1024 + 32 + Pin.TONE.size)
        if (!current.exists() && backup.exists()) check(backup.renameTo(current))
        check(pending.deleteRecursively() && pending.mkdirs())
        try {
            val model = File(pending, "voice.onnx")
            DataInputStream(source.inputStream().buffered()).use { stream ->
                require(stream.readLong() == 0x414759544F4E4531L) // AGYTONE1
                val profile = ByteArray(1024).also(stream::readFully)
                val digest = ByteArray(32).also(stream::readFully)
                require(MessageDigest.isEqual(MessageDigest.getInstance("SHA-256").digest(profile), digest))
                File(pending, "profile").writeBytes(profile)
                model.outputStream().use { output ->
                    val buffer = ByteArray(65536)
                    var left = Pin.TONE.size
                    while (left > 0) {
                        val n = minOf(left, buffer.size.toLong()).toInt()
                        stream.readFully(buffer, 0, n)
                        output.write(buffer, 0, n)
                        left -= n
                    }
                    require(stream.read() == -1)
                }
                AdaToneTransfer(model, profile).close()
            }
            check(backup.deleteRecursively())
            if (current.exists()) check(current.renameTo(backup))
            if (!pending.renameTo(current)) {
                backup.renameTo(current)
                error("Could not activate local voice")
            }
            backup.deleteRecursively()
        } finally {
            pending.deleteRecursively()
        }
    }
}
