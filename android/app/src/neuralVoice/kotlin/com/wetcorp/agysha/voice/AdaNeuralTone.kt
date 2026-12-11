package com.wetcorp.agysha.voice

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.roundToInt

/** Bounded tonal balance on Voice A's generated audio, not an engine or persona change. */
internal object AdaNeuralTone {
    fun apply(pcm: ShortArray, sampleRate: Int, active: () -> Boolean) {
        val rumbleBlend = coefficient(105.0, sampleRate)
        val bodyBlend = coefficient(710.0, sampleRate)
        val edgeBlend = coefficient(3600.0, sampleRate)
        var rumble = 0.0
        var body = 0.0
        var edge = 0.0
        for (i in pcm.indices) {
            if (i % 8192 == 0) check(active())
            val sample = pcm[i].toDouble()
            rumble += rumbleBlend * (sample - rumble)
            body += bodyBlend * (sample - body)
            edge += edgeBlend * (sample - edge)
            // A little lower-mid body, not a bass/volume boost, and less brittle top.
            val balanced = sample + (body - rumble) * 0.22 - (sample - edge) * 0.14
            // Preserve gain at normal speech levels. Smoothly soften rare boosted peaks.
            val level = abs(balanced)
            val limit = 28_000.0
            val limited = if (level <= limit) balanced else {
                val over = level - limit
                val peak = limit + 4700.0 * over / (4700.0 + over)
                if (balanced < 0) -peak else peak
            }
            pcm[i] = limited.roundToInt().toShort()
        }
        check(active())
    }

    /** One gain for the whole clip: raise quiet lines without clipping or changing timbre. */
    fun raisePlaybackLevel(pcm: ShortArray, active: () -> Boolean) {
        var peak = 0
        for (i in pcm.indices) {
            if (i % 8192 == 0) check(active())
            peak = maxOf(peak, abs(pcm[i].toInt()))
        }
        if (peak == 0) return
        val scale = minOf(1.4125375, 32_000.0 / peak).coerceAtLeast(1.0)
        if (scale > 1.0) {
            for (i in pcm.indices) {
                if (i % 8192 == 0) check(active())
                pcm[i] = (pcm[i] * scale).roundToInt().toShort()
            }
        }
        check(active())
    }

    private fun coefficient(hz: Double, sampleRate: Int): Double =
        1.0 - exp(-2.0 * PI * hz / sampleRate)
}
