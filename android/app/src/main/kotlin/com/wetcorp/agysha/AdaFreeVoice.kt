package com.wetcorp.agysha

import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

/** Free female network voice. No key and no minute quota. Offline speech stays on the local engines. */
internal object AdaFreeVoice {
    fun download(cacheDir: File, text: String, language: String): File? {
        val parts = chunks(text)
        if (parts.isEmpty()) return null
        val file = File.createTempFile("ada_free_", ".mp3", cacheDir)
        try {
            FileOutputStream(file).use { out ->
                for (part in parts) out.write(fetch(part, language) ?: error("no audio"))
            }
            if (file.length() < 400) error("short audio")
            return file
        } catch (_: Exception) {
            file.delete()
            return null
        }
    }

    internal fun chunks(text: String, limit: Int = 160): List<String> {
        val clean = text.replace(Regex("\\s+"), " ").trim()
        if (clean.isEmpty()) return emptyList()
        if (clean.length <= limit) return listOf(clean)
        val out = ArrayList<String>()
        val buf = StringBuilder()
        fun flush() {
            if (buf.isNotEmpty()) {
                out.add(buf.toString())
                buf.clear()
            }
        }
        for (piece in clean.split(Regex("(?<=[.!?…])\\s+"))) {
            if (piece.length > limit) {
                flush()
                var i = 0
                while (i < piece.length) {
                    val end = minOf(i + limit, piece.length)
                    out.add(piece.substring(i, end))
                    i = end
                }
            } else {
                if (buf.isNotEmpty() && buf.length + 1 + piece.length > limit) flush()
                if (buf.isNotEmpty()) buf.append(' ')
                buf.append(piece)
            }
        }
        flush()
        return out.take(8)
    }

    private fun fetch(text: String, language: String): ByteArray? {
        val lang = when (language.lowercase().substringBefore('-').substringBefore('_')) {
            "en" -> "en"
            "fr" -> "fr"
            "de" -> "de"
            "es" -> "es"
            else -> "ru"
        }
        val url = "https://translate.google.com/translate_tts?ie=UTF-8&client=gtx&tl=$lang&q=" +
            URLEncoder.encode(text, "UTF-8")
        val conn = (URL(url).openConnection() as HttpURLConnection).apply {
            connectTimeout = 6000
            readTimeout = 8000
            instanceFollowRedirects = true
            setRequestProperty(
                "User-Agent",
                "Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 Chrome/131.0.0.0 Mobile Safari/537.36",
            )
            setRequestProperty("Referer", "https://translate.google.com/")
        }
        try {
            if (conn.responseCode != HttpURLConnection.HTTP_OK) return null
            val bytes = conn.inputStream.use { it.readBytes() }
            if (bytes.size < 200 || bytes[0] == '<'.code.toByte()) return null
            return bytes
        } finally {
            conn.disconnect()
        }
    }
}
