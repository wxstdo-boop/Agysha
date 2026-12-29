package com.wetcorp.agysha.voice

import android.content.Context
import java.io.File

/** Explicit download of Silero v5 speaker xenia. Weights are not in the APK. */
internal object XeniaPack {
    const val DIR = "ada-xenia-v5"
    val onnx = listOf("acoustic_v5_ru.onnx", "vocoder_v5_ru.onnx", "ngram_core.onnx")
    val tables = listOf("ngrams.json", "exceptions.json")

    fun root(context: Context) = File(context.noBackupFilesDir, DIR)

    fun current(root: File) = File(root, "current")

    fun complete(dir: File): Boolean =
        (onnx + tables).all { name -> File(dir, name).let { it.isFile && it.length() > 0L } }
}
