package com.wetcorp.agysha.voice

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

/** Level control on existing Voice A PCM only; no tonal filter or exciter. */
internal object AdaNeuralTone {
    /**
     * Feminine, air-soft timbre instead of the model's hoarse edge: gentle low-shelf
     * warmth, a dip in the 3 kHz harshness band and a silky high-shelf roll-off above
     * 5 kHz where the vocoder's rough breath noise lives. Linear phase is not needed
     * here; four biquads cost nothing on an offline-rendered phrase.
     */
    fun warmFeminine(pcm: ShortArray, sampleRate: Int, active: () -> Boolean) {
        if (pcm.isEmpty() || sampleRate !in 8_000..96_000) return
        val filters = arrayOf(
            Biquad(FilterType.HIGH_PASS, 65.0, 0.707, 0.0, sampleRate),
            // Тёплый корпус: мягче низкая середина, широкая, без бубнения.
            Biquad(FilterType.LOW_SHELF, 200.0, 0.707, 2.6, sampleRate),
            Biquad(FilterType.PEAKING, 380.0, 0.85, 1.2, sampleRate),
            // Главный источник «робота» и хрипоты — резкий верх середины.
            // Широкий провал (Q ниже) забирает дребезг, не делая голос глухим.
            Biquad(FilterType.PEAKING, 2900.0, 0.72, -4.8, sampleRate),
            // Сибилянты и шипение вокадера выше 4.5 кГц гасим сильнее.
            Biquad(FilterType.HIGH_SHELF, 4500.0, 0.707, -7.0, sampleRate),
        )
        for (i in pcm.indices) {
            if (i % 8192 == 0) check(active())
            var value = pcm[i].toDouble()
            for (filter in filters) value = filter.process(value)
            pcm[i] = value.roundToInt().coerceIn(-32768, 32767).toShort()
        }
        addAir(pcm, sampleRate, active)
        check(active())
    }

    /**
     * Чуть шепотливая «воздушная» составляющая: детерминированный шум в
     * полосе 0.9–5 кГц, промодулированный огибающей голоса. На паузах он
     * молчит (никакого фонового шипения), а на слогах добавляет дыхание,
     * которое маскирует зернистость вокадера и делает тембр человечнее.
     */
    private fun addAir(pcm: ShortArray, sampleRate: Int, active: () -> Boolean) {
        val airHp = Biquad(FilterType.HIGH_PASS, 900.0, 0.707, 0.0, sampleRate)
        val airLp = Biquad(FilterType.LOW_PASS, 5000.0, 0.707, 0.0, sampleRate)
        val attack = 1 - exp(-1.0 / (0.008 * sampleRate))
        val release = 1 - exp(-1.0 / (0.055 * sampleRate))
        var envelope = 0.0
        var seed = 0x2F6E2B1L
        for (i in pcm.indices) {
            if (i % 8192 == 0) check(active())
            val dry = pcm[i].toDouble()
            val level = abs(dry)
            envelope += (if (level > envelope) attack else release) * (level - envelope)
            seed = seed xor (seed shl 13)
            seed = seed xor (seed ushr 7)
            seed = seed xor (seed shl 17)
            val white = ((seed and 0xFFFF).toDouble() / 32768.0) - 1.0
            val shaped = airLp.process(airHp.process(white))
            val wet = dry + shaped * envelope * AIR_LEVEL
            pcm[i] = wet.roundToInt().coerceIn(-32768, 32767).toShort()
        }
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
                FilterType.HIGH_PASS -> {
                    rawA0 = 1 + alpha
                    rawA1 = -2 * cw
                    rawA2 = 1 - alpha
                    rawB0 = (1 + cw) / 2
                    rawB1 = -(1 + cw)
                    rawB2 = (1 + cw) / 2
                }
                FilterType.LOW_PASS -> {
                    rawA0 = 1 + alpha
                    rawA1 = -2 * cw
                    rawA2 = 1 - alpha
                    rawB0 = (1 - cw) / 2
                    rawB1 = 1 - cw
                    rawB2 = (1 - cw) / 2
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

    // Около 6% от огибающей: слышно как лёгкое дыхание, а не как шум.
    private const val AIR_LEVEL = 0.06
    private const val TARGET_RMS = 10_500.0
    private const val MAX_GAIN = 1.584893 // +4 dB: меньше подъёма дыхания/хрипа
    private const val HEADROOM = 29_000.0
}
