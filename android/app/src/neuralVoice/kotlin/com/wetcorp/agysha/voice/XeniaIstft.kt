package com.wetcorp.agysha.voice

import kotlin.math.cos
import kotlin.math.PI

/** v5 vocoder emits a 48 kHz spectrum (n_fft 2400, hop 600, periodic Hann).
 * The published istft graph is float64 FusedMatMul, which the phone runtime
 * does not execute, so the inverse FFT lives here. */
internal object XeniaIstft {
    private const val N = 2400
    private const val HOP = 600
    private const val BINS = 1201
    private val window = DoubleArray(N) { i -> 0.5 - 0.5 * cos(2.0 * PI * i / N) }

    fun wave(mag: Array<FloatArray>, cosine: Array<FloatArray>, sine: Array<FloatArray>): FloatArray {
        require(mag.size == BINS && cosine.size == BINS && sine.size == BINS)
        val frames = mag[0].size
        require(frames in 1..900)
        val outSize = (frames - 1) * HOP + N
        val mixed = DoubleArray(outSize)
        val envelope = DoubleArray(outSize)
        val real = DoubleArray(N)
        val imag = DoubleArray(N)
        for (frame in 0 until frames) {
            for (bin in 0 until BINS) {
                val gain = mag[bin][frame].toDouble()
                real[bin] = gain * cosine[bin][frame]
                imag[bin] = gain * sine[bin][frame]
            }
            var dest = N - 1
            for (bin in 1 until BINS - 1) {
                real[dest] = real[bin]
                imag[dest] = -imag[bin]
                dest--
            }
            transform(real, imag, inverse = true)
            val start = frame * HOP
            for (i in 0 until N) {
                val w = window[i]
                mixed[start + i] += real[i] / N * w
                envelope[start + i] += w * w
            }
        }
        val pad = (N - HOP) / 2
        return FloatArray(outSize - pad * 2) { i ->
            val weight = envelope[pad + i]
            if (weight < 1e-8) 0f else (mixed[pad + i] / weight).toFloat()
        }
    }

    private fun transform(real: DoubleArray, imag: DoubleArray, inverse: Boolean) {
        val n = real.size
        if (n <= 1) return
        if (n % 2 == 0) {
            val half = n / 2
            val evenR = DoubleArray(half)
            val evenI = DoubleArray(half)
            val oddR = DoubleArray(half)
            val oddI = DoubleArray(half)
            for (i in 0 until half) {
                evenR[i] = real[i * 2]
                evenI[i] = imag[i * 2]
                oddR[i] = real[i * 2 + 1]
                oddI[i] = imag[i * 2 + 1]
            }
            transform(evenR, evenI, inverse)
            transform(oddR, oddI, inverse)
            val sign = if (inverse) 2.0 * PI else -2.0 * PI
            for (k in 0 until half) {
                val angle = sign * k / n
                val c = cos(angle)
                val s = kotlin.math.sin(angle)
                val tr = c * oddR[k] - s * oddI[k]
                val ti = c * oddI[k] + s * oddR[k]
                real[k] = evenR[k] + tr
                imag[k] = evenI[k] + ti
                real[k + half] = evenR[k] - tr
                imag[k + half] = evenI[k] - ti
            }
        } else {
            val outR = DoubleArray(n)
            val outI = DoubleArray(n)
            val sign = if (inverse) 2.0 * PI else -2.0 * PI
            for (k in 0 until n) {
                var sumR = 0.0
                var sumI = 0.0
                for (t in 0 until n) {
                    val angle = sign * k * t / n
                    val c = cos(angle)
                    val s = kotlin.math.sin(angle)
                    sumR += real[t] * c - imag[t] * s
                    sumI += real[t] * s + imag[t] * c
                }
                outR[k] = sumR
                outI[k] = sumI
            }
            outR.copyInto(real)
            outI.copyInto(imag)
        }
    }
}
