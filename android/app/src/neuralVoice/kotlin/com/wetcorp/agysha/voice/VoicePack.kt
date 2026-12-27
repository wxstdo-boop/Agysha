package com.wetcorp.agysha.voice

import android.content.res.AssetManager
import java.io.File

/**
 * Bundled: the TinyVoca F voice and stress frontend ship inside the APK
 * (neuralVoice source set), so the first call never waits for a download.
 * Assets are copied once, verified by SHA-256, then reused from no-backup storage.
 */
internal class VoicePack(
    private val assets: AssetManager,
    private val root: File,
) {
    val weights get() = File(root,"model.onnx")
    val dictionary get() = File(root,"stress.txt.xz")
    val accent get() = File(root,"accent.onnx")
    private val marker get() = File(root,"installed-v4")
    val installed get() = marker.isFile && weights.isFile && dictionary.isFile && accent.isFile

    fun remove() {
        check(!root.exists() || root.deleteRecursively())
    }

    // Serialized by the caller-owned worker. Nothing is marked installed until
    // all three artifacts have passed the pinned size and hash checks.
    fun install(cancelled: () -> Boolean) {
        if (installed) {
            val good=runCatching {
                Pin.requireApproved(weights, Pin.MODEL)
                Pin.requireApproved(dictionary, Pin.DICT)
                Pin.requireApproved(accent, Pin.ACCENT)
            }.isSuccess
            if (good) return
        }
        check(root.isDirectory || root.mkdirs())
        marker.delete()
        val packed = assets.list(ASSET_ROOT)?.contains("model.planes.xz") == true
        val model = if (packed) "model.planes.xz" else "model.onnx"
        val files=listOf(
            Triple("$ASSET_ROOT/$model",weights,Pin.MODEL),
            // AAPT transparently inflates *.gz assets and removes that
            // suffix. Preserve the exact pinned XZ bytes under a neutral name.
            Triple(ASSET_ROOT+"/stress.bin",dictionary,Pin.DICT),
            Triple(ASSET_ROOT+"/accent.onnx",accent,Pin.ACCENT),
        )
        val temps=files.map { File.createTempFile("asset-", ".part", root) }
        try {
            files.forEachIndexed { index,(asset,dst,pin) ->
                check(!cancelled()) { "Voice install cancelled" }
                val tmp=temps[index]
                assets.open(asset).use { input -> tmp.outputStream().use { output ->
                    if (packed && dst == weights) {
                        VoicePlanes.decode(input,output,pin.size) { cancelled() }
                    } else {
                        copyExact(input,output,pin.size,cancelled)
                    }
                } }
                Pin.requireApproved(tmp,pin)
                check(!cancelled()) { "Voice install cancelled" }
                if(dst.exists()) check(dst.delete())
                check(tmp.renameTo(dst))
            }
            check(!cancelled()) { "Voice install cancelled" }
            check(marker.createNewFile())
            // Убираем прежние веса только после проверки нового комплекта.
            File(root, "irina-medium-int8.onnx").delete()
            File(root, "installed-v2").delete()
            File(root, "installed-v3").delete()
            File(root, "stress.txt.gz").delete()
        } finally {
            temps.forEach { it.delete() }
        }
    }

    private fun copyExact(
        input: java.io.InputStream,
        output: java.io.OutputStream,
        size: Long,
        cancelled: () -> Boolean,
    ) {
        val bytes=ByteArray(32*1024)
        var copied=0L
        while(true) {
            check(!cancelled()) { "Voice install cancelled" }
            val n=input.read(bytes)
            if(n<0) break
            copied+=n
            check(copied<=size) { "Voice asset larger than pinned file" }
            output.write(bytes,0,n)
        }
        check(copied==size) { "Voice asset is shorter than pinned file" }
    }

    private companion object {
        const val ASSET_ROOT="voice_a/tiny-voca"
    }
}
