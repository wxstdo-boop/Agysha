package com.wetcorp.agysha

import kotlin.math.abs
import kotlin.math.sqrt

/** One instance per mono 16 kHz capture. No buffers or recordings retained. */
internal class AdaMicInput {
    private var floor = 9.0
    private var gain = 1.0
    private var evidence = 0
    var voice = false
        private set
    var level = 0f
        private set

    fun encode(samples: ShortArray, count: Int, pcm: ByteArray, allowed: Boolean, playback: Boolean) {
        if (!allowed) {
            pcm.fill(0, 0, count * 2)
            evidence = 0
            voice = false
            level = 0f
            gain = 1.0
            return
        }
        var energy = 0.0
        var peak = 0
        for (i in 0 until count) {
            val x = samples[i].toInt()
            energy += x.toDouble() * x
            peak = maxOf(peak, abs(x))
        }
        val rms = sqrt(energy / count)
        // Measure the raw input, never our own gain. During output keep
        // the original interruption threshold and do not boost speaker echo.
        if (playback) {
            evidence = 0
            voice = rms >= 190 && peak >= 450
            gain = 1.0
        } else {
            val threshold = maxOf(16.0, floor * if (voice) 1.55 else 2.1)
            evidence = (evidence + if (rms >= threshold) 1 else -1).coerceIn(0, 5)
            voice = evidence >= 2
            val rate = if (rms < floor) .24 else if (rms < threshold) .055 else .006
            floor += (rms.coerceIn(5.0, 1200.0) - floor) * rate
        }
        // Never gate quiet consonants. Ramp gain across the frame and limit
        // by its peak before a sudden loud syllable can overload the pipe.
        val headroom = maxOf(1.0, 30000.0 / maxOf(1, peak))
        val target = if (playback) 1.0 else (1100.0 / maxOf(1.0, rms, floor * 4))
            .coerceIn(1.0, minOf(headroom, 14.0))
        gain = minOf(gain, headroom)
        val step = (target - gain) * (if (target > gain) .38 else .85) / count
        for (i in 0 until count) {
            gain += step
            val x = (samples[i] * gain).toInt().coerceIn(-32768, 32767)
            pcm[i * 2] = x.toByte()
            pcm[i * 2 + 1] = (x shr 8).toByte()
        }
        // The call screen defers its opening prompt at .22. Respect a quiet
        // utterance even if its amplified RMS is still below that mark.
        val measured = (rms * gain / 2400).toFloat().coerceIn(0f, 1f)
        level = if (voice) maxOf(.24f, measured) else minOf(.20f, measured)
    }
}
