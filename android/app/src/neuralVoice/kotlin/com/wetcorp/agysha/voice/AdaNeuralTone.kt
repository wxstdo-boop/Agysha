package com.wetcorp.agysha.voice

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

/** Preserve the F preset’s natural grain and keep loud syllables below clipping. */
internal object AdaNeuralTone {
    // Tame sibilants and keep the original female pitch and dynamics.
    fun warmFeminine(pcm: ShortArray, sampleRate: Int, active: () -> Boolean) {
        if (pcm.isEmpty() || sampleRate !in 8_000..96_000) return
        val filters = arrayOf(
            Biquad(FilterType.HIGH_PASS, 65.0, 0.707, 0.0, sampleRate),
            // Chest of the reference take, near a 166 Hz fundamental.
            Biquad(FilterType.LOW_SHELF, 170.0, 0.72, 3.4, sampleRate),
            Biquad(FilterType.PEAKING, 380.0, 0.85, 1.8, sampleRate),
            Biquad(FilterType.PEAKING, 1900.0, 0.9, -1.8, sampleRate),
            Biquad(FilterType.PEAKING, 3200.0, 1.0, -1.2, sampleRate),
            Biquad(FilterType.HIGH_SHELF, 5400.0, 0.707, -1.4, sampleRate),
        )
        // Use the energy rejected by the notch as the detector. Blend only
        // during high-frequency bursts, retaining the body of quiet vowels.
        val deEsser = Biquad(FilterType.PEAKING, 5900.0, 0.88, -4.25, sampleRate)
        // The 24 kHz voice has a narrow spur near 11.6 kHz outside the
        // de-esser band. Fourth-order Butterworth, flat through the vowels.
        val upperBand = if (sampleRate >= 20000) arrayOf(
            Biquad(FilterType.LOW_PASS, 8000.0, 0.541196, 0.0, sampleRate),
            Biquad(FilterType.LOW_PASS, 8000.0, 1.306563, 0.0, sampleRate),
        ) else emptyArray()
        val track = 1.0 - exp(-1.0 / (0.004 * sampleRate))
        val release = 1.0 - exp(-1.0 / (0.065 * sampleRate))
        // The narrow upper harmonics riding voiced vowels differ from
        // standalone sibilants. Detect the low voiced component separately
        // and ease only the presence bands down, leaving pitch untouched.
        val bodyFilter = Biquad(FilterType.LOW_PASS, 900.0, 0.707, 0.0, sampleRate)
        val upperMid = Biquad(FilterType.PEAKING, 2350.0, 1.25, -1.6, sampleRate)
        val edge = Biquad(FilterType.PEAKING, 3930.0, 1.35, -1.2, sampleRate)
        var body = 0.0
        var bite = 0.0
        var soften = 0.0
        val smooth = 1.0 - exp(-1.0 / (0.028 * sampleRate))
        var signal = 0.0
        var band = 0.0
        var mix = 0.0
        // Follow the direct sound and its slower decay separately. Reduce
        // residual energy after voiced peaks without gating quiet onsets.
        val transient = 1.0 - exp(-1.0 / (0.008 * sampleRate))
        val tail = 1.0 - exp(-1.0 / (0.085 * sampleRate))
        val recovery = 1.0 - exp(-1.0 / (0.020 * sampleRate))
        var direct = 0.0
        var room = 0.0
        var attenuation = 0.0
        val filtered = FloatArray(pcm.size)
        var peak = 1.0
        for (i in pcm.indices) {
            if (i % 8192 == 0) check(active())
            var value = pcm[i].toDouble()
            for (filter in filters) value = filter.process(value)
            val soft = deEsser.process(value)
            signal += track * (abs(value) - signal)
            band += track * (abs(value - soft) - band)
            val target = ((band / (signal + 160.0) - 0.16) / 0.20).coerceIn(0.0, 1.0)
            mix += (if (target > mix) track else release) * (target - mix)
            value += mix * (soft - value)
            val mellow = edge.process(upperMid.process(value))
            body += track * (abs(bodyFilter.process(value)) - body)
            bite += track * (abs(value - mellow) - bite)
            val voiced = ((body / (signal + 100.0) - 0.42) / 0.35).coerceIn(0.0, 1.0)
            val strength = voiced * ((bite - 40.0) / 160.0).coerceIn(0.0, 1.0)
            soften += (if (strength > soften) track else smooth) * (strength - soften)
            value += soften * (mellow - value)
            for (filter in upperBand) value = filter.process(value)
            direct += transient * (abs(value) - direct)
            room += (if (direct > room) transient else tail) * (direct - room)
            val residue = ((room * 0.48 - direct) / (room + 200.0)).coerceIn(0.0, 0.48)
            attenuation += (if (residue > attenuation) recovery else transient) * (residue - attenuation)
            value *= 1.0 - attenuation
            filtered[i] = value.toFloat()
            peak = maxOf(peak, abs(value))
        }
        // Keep unequal crests intact before converting back to PCM16.
        val trim = minOf(1.0, 32760.0 / peak)
        for (i in pcm.indices) {
            if (i % 8192 == 0) check(active())
            pcm[i] = (filtered[i] * trim).roundToInt().toShort()
        }
        check(active())
    }

    // Converted audio has already passed through a second vocoder. Keep
    // the breath band and avoid the dry-voice gate and aggressive makeup.
    fun finishConverted(pcm: ShortArray, sampleRate: Int, active: () -> Boolean) {
        val rumble = Biquad(FilterType.HIGH_PASS, 74.0, .707, 0.0, sampleRate)
        val chest = Biquad(FilterType.LOW_SHELF, 300.0, 0.70, 2.65, sampleRate)
        val middle = Biquad(FilterType.PEAKING, 1520.0, 0.85, -2.1, sampleRate)
        val edge = Biquad(FilterType.PEAKING, 4170.0, 1.16, -1.05, sampleRate)
        val filtered = FloatArray(pcm.size)
        var peak = 1.0
        for (i in pcm.indices) {
            if (i % 4096 == 0) check(active())
            val sample = edge.process(middle.process(chest.process(rumble.process(pcm[i].toDouble()))))
            peak = maxOf(peak, abs(sample))
            filtered[i] = sample.toFloat()
        }
        val gain = minOf(1.23, 25400.0 / peak)
        for (i in pcm.indices) pcm[i] = (filtered[i] * gain).roundToInt().toShort()
        check(active())
    }

    private enum class FilterType { HIGH_PASS, LOW_PASS, LOW_SHELF, PEAKING, HIGH_SHELF }

    private class Biquad(
        type: FilterType,
        frequency: Double,
        q: Double,
        gainDb: Double,
        sampleRate: Int,
    ) {
        private var b0 = 1.0
        private var b1 = 0.0
        private var b2 = 0.0
        private var a1 = 0.0
        private var a2 = 0.0
        private var z1 = 0.0
        private var z2 = 0.0

        init {
            val w0 = 2 * PI * frequency.coerceIn(10.0, sampleRate / 2.2) / sampleRate
            val cw = cos(w0)
            val sw = sin(w0)
            val alpha = sw / (2 * q)
            val a = 10.0.pow(gainDb / 40.0)
            val rawA0: Double
            val rawA1: Double
            val rawA2: Double
            val rawB0: Double
            val rawB1: Double
            val rawB2: Double
            when (type) {
                FilterType.LOW_PASS -> {
                    rawA0 = 1 + alpha
                    rawA1 = -2 * cw
                    rawA2 = 1 - alpha
                    rawB0 = (1 - cw) / 2
                    rawB1 = 1 - cw
                    rawB2 = (1 - cw) / 2
                }
                FilterType.HIGH_PASS -> {
                    rawA0 = 1 + alpha
                    rawA1 = -2 * cw
                    rawA2 = 1 - alpha
                    rawB0 = (1 + cw) / 2
                    rawB1 = -(1 + cw)
                    rawB2 = (1 + cw) / 2
                }
                FilterType.LOW_SHELF -> {
                    val k = 2 * sqrt(a) * alpha
                    rawA0 = (a + 1) + (a - 1) * cw + k
                    rawA1 = -2 * ((a - 1) + (a + 1) * cw)
                    rawA2 = (a + 1) + (a - 1) * cw - k
                    rawB0 = a * ((a + 1) - (a - 1) * cw + k)
                    rawB1 = 2 * a * ((a - 1) - (a + 1) * cw)
                    rawB2 = a * ((a + 1) - (a - 1) * cw - k)
                }
                FilterType.HIGH_SHELF -> {
                    val k = 2 * sqrt(a) * alpha
                    rawA0 = (a + 1) - (a - 1) * cw + k
                    rawA1 = 2 * ((a - 1) - (a + 1) * cw)
                    rawA2 = (a + 1) - (a - 1) * cw - k
                    rawB0 = a * ((a + 1) + (a - 1) * cw + k)
                    rawB1 = -2 * a * ((a - 1) + (a + 1) * cw)
                    rawB2 = a * ((a + 1) + (a - 1) * cw - k)
                }
                FilterType.PEAKING -> {
                    rawA0 = 1 + alpha / a
                    rawA1 = -2 * cw
                    rawA2 = 1 - alpha / a
                    rawB0 = 1 + alpha * a
                    rawB1 = -2 * cw
                    rawB2 = 1 - alpha * a
                }
            }
            b0 = rawB0 / rawA0
            b1 = rawB1 / rawA0
            b2 = rawB2 / rawA0
            a1 = rawA1 / rawA0
            a2 = rawA2 / rawA0
        }

        fun process(input: Double): Double {
            val output = b0 * input + z1
            z1 = b1 * input - a1 * output + z2
            z2 = b2 * input - a2 * output
            return output
        }
    }

    /** Lift the spoken level with linked look-ahead gain, not per-sample clipping. */
    fun raisePlaybackLevel(pcm: ShortArray, sampleRate: Int, active: () -> Boolean) {
        if (pcm.isEmpty()) return
        val blockSize = maxOf(1, sampleRate / 200) // 5 ms
        val count = (pcm.size + blockSize - 1) / blockSize
        val peaks = IntArray(count)
        val presence = DoubleArray(count + 1)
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
            // Suppress low-level vocoder tails in gaps, preserving the
            // onset of consonants. No delay line or pitch processing.
            val level = sqrt(energy / (end - start))
            val x = ((level - 110) / 550).coerceIn(0.0, 1.0)
            val open = x * x * (3 - 2 * x)
            presence[block] = maxOf(presence[block], open)
            presence[block + 1] = open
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


        // At each boundary respect both neighbours' peaks. Interpolation means
        // every sample in a block also respects its limit, without hard clipping.
        val points = DoubleArray(count + 1) { index ->
            val left = if (index > 0) peaks[index - 1] else 0
            val right = if (index < count) peaks[index] else 0
            minOf(makeup, HEADROOM / maxOf(1, left, right))
        }
        val stepSeconds = blockSize.toDouble() / sampleRate
        // Open in advance and close gently over several pitch cycles.
        val ahead = exp(-stepSeconds / 0.016)
        val decay = exp(-stepSeconds / 0.044)
        for (i in count - 1 downTo 0) presence[i] = maxOf(presence[i], ahead * presence[i + 1])
        for (i in 1..count) presence[i] = maxOf(presence[i], decay * presence[i - 1])
        // Smooth gain across several pitch cycles around peaks. A very short
        // attack imposed a near-6 dB moving envelope on otherwise unchanged
        // model PCM, changing syllable dynamics near peaks.
        val attack = exp(-stepSeconds / 0.035)
        val release = exp(-stepSeconds / 0.060)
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
            val from = points[block] * (0.32 + 0.68 * presence[block])
            val to = points[block + 1] * (0.32 + 0.68 * presence[block + 1])
            val step = (to - from) / (end - start)
            for (i in start until end) {
                pcm[i] = (pcm[i] * (from + step * (i - start))).roundToInt().toShort()
            }
        }
        check(active())
    }

    private const val TARGET_RMS = 9_100.0
    private const val MAX_GAIN = 2.818383 // +9 dB for quiet phrases, limited by HEADROOM
    private const val HEADROOM = 26_800.0
}
