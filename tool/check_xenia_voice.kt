package com.wetcorp.agysha.voice

import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.math.abs

/**
 * JVM smoke test using the extracted XeniaPack directory, ONNX Runtime 1.23.2
 * and org.json. Compile with XeniaVoice, XeniaSpeech, XeniaIstft,
 * TinyVocaVoice, Pin, AdaNeuralTone and AdaVoiceProsody. No network or microphone required.
 */
fun main(args: Array<String>) {
    require(args.size == 1) { "Pass the folder with the three ONNX graphs and two JSON tables" }
    val lines = listOf("Привет! Рада тебя слышать.", "Привет! Как твой день?", "Встреча в 15:30.", "Как дела? Хочешь поболтать?")
    XeniaVoice.open(File(args.single())).use { voice ->
        for (line in lines) {
            val pcm = voice.speak(line, 0.98f) { true }
            val rate = XeniaVoice.SAMPLE_RATE
            check(pcm.size in rate / 4..rate * 10)
            check(pcm.count { abs(it.toInt()) > 300 } > pcm.size / 100) { "Silent output" }
            val wav = ByteArrayOutputStream()
            TinyVocaVoice.writeWave(wav, pcm, rate)
            check(wav.size() == 44 + pcm.size * 2)
            println("OK: ${pcm.size} samples at $rate Hz")
        }
    }
}
