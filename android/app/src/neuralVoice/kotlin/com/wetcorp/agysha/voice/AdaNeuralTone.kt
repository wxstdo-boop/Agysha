package com.wetcorp.agysha.voice

import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.roundToInt
import kotlin.math.sqrt

/** Level control on existing Voice A PCM only; no tonal filter or exciter. */
internal object AdaNeuralTone {
    /** Lift the spoken level with linked look-ahead gain, not per-sample clipping. */
    fun raisePlaybackLevel(pcm: ShortArray, sampleRate: Int, active: () -> Boolean) {
        if (pcm.isEmpty()) return
        val blockSize = maxOf(1, sampleRate / 200) // 5 ms
        val count = (pcm.size + blockSize - 1) / blockSize
        val peaks = IntArray(count)
        var spokenEnergy = 0.0
        var spokenSamples = 0
        for (block in 0 until count) {
            if (block % 64 == 0) check(active())
            val start = block * blockSize
            val end = minOf(start + blockSize, pcm.size)
            var energy = 0.0
            var peak = 0
            for (i in start until end) {
                val sample = pcm[i].toInt()
                peak = maxOf(peak, abs(sample))
                energy += sample.toDouble() * sample
            }
            peaks[block] = peak
            // Breath at the floor and inter-sentence silence must not inflate gain.
            if (energy >= 600.0 * 600.0 * (end - start)) {
                spokenEnergy += energy
                spokenSamples += end - start
            }
        }
        check(active())
        if (spokenSamples == 0) return
        val rms = sqrt(spokenEnergy / spokenSamples)
        val makeup = (TARGET_RMS / rms).coerceIn(1.0, MAX_GAIN)
        if (makeup <= 1.0 && peaks.all { it <= HEADROOM }) return

        // At each boundary respect both neighbours' peaks. Interpolation means
        // every sample in a block also respects its limit, without hard clipping.
        val points = DoubleArray(count + 1) { index ->
            val left = if (index > 0) peaks[index - 1] else 0
            val right = if (index < count) peaks[index] else 0
            minOf(makeup, HEADROOM / maxOf(1, left, right))
        }
        val stepSeconds = blockSize.toDouble() / sampleRate
        // Smooth gain across several pitch cycles around peaks. A very short
        // attack imposed a near-6 dB moving envelope on otherwise unchanged
        // model PCM, changing syllable dynamics near peaks.
        val attack = exp(-stepSeconds / 0.020)
        val release = exp(-stepSeconds / 0.075)
        // Audio has already been rendered locally: look ahead rather than delay
        // playback or wait for peaks to distort. A slower release avoids pumping.
        for (i in count - 1 downTo 0) {
            points[i] = minOf(points[i], makeup + (points[i + 1] - makeup) * attack)
        }
        for (i in 1..count) {
            points[i] = minOf(points[i], makeup + (points[i - 1] - makeup) * release)
        }

        for (block in 0 until count) {
            if (block % 64 == 0) check(active())
            val start = block * blockSize
            val end = minOf(start + blockSize, pcm.size)
            val from = points[block]
            val step = (points[block + 1] - from) / (end - start)
            for (i in start until end) {
                pcm[i] = (pcm[i] * (from + step * (i - start))).roundToInt().toShort()
            }
        }
        check(active())
    }

    private const val TARGET_RMS = 10_500.0
    private const val MAX_GAIN = 1.584893 // +4 dB: меньше подъёма дыхания/хрипа
    private const val HEADROOM = 29_000.0
}
