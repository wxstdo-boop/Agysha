package com.wetcorp.agysha.voice

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import java.io.Closeable
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.nio.LongBuffer
import kotlin.math.*

/** Local OpenVoice tone conversion. The input is synthesized speech, never microphone audio. */
internal class AdaToneTransfer(weights: File, profile: ByteArray) : Closeable {
    private val env = OrtEnvironment.getEnvironment()
    private val target = FloatArray(256)
    private val session: OrtSession
    private val lock = Any()
    private var current: OrtSession.RunOptions? = null

    init {
        require(profile.size == 1024)
        ByteBuffer.wrap(profile).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer().get(target)
        require(target.all { it.isFinite() && abs(it) < 64 } && target.any { abs(it) > .01f })
        Pin.requireApproved(weights, Pin.TONE)
        env.setTelemetry(false)
        session = OrtSession.SessionOptions().use {
            it.setIntraOpNumThreads(3)
            it.setInterOpNumThreads(1)
            it.setMemoryPatternOptimization(false)
            it.setCPUArenaAllocator(false)
            env.createSession(weights.absolutePath, it)
        }
    }

    fun cancel() = synchronized(lock) { current?.setTerminate(true) }
    override fun close() = session.close()

    fun convert(pcm: ShortArray, active: () -> Boolean): ShortArray {
        check(active())
        val frames = pcm.size * 147 / 160 / HOP
        require(frames in 2..1200)
        val spec = spectrum(pcm, frames, active)
        OrtSession.RunOptions().use { opts ->
            synchronized(lock) {
                check(active())
                current = opts
            }
            try {
                OnnxTensor.createTensor(env, FloatBuffer.wrap(spec), longArrayOf(1, 513, frames.toLong())).use { audio ->
                    OnnxTensor.createTensor(env, LongBuffer.wrap(longArrayOf(frames.toLong())), longArrayOf(1)).use { length ->
                        OnnxTensor.createTensor(env, FloatBuffer.wrap(target), longArrayOf(1, 256, 1)).use { dest ->
                            val inputs = mapOf("audio" to audio, "audio_length" to length, "dest_tone" to dest)
                            session.run(inputs, opts).use { output ->
                                check(active())
                                val samples = (output[0] as OnnxTensor).floatBuffer
                                require(samples.remaining() == frames * HOP)
                                val wave = FloatArray(samples.remaining())
                                samples.get(wave)
                                require(wave.any { abs(it) > .003f })
                                return TinyVocaVoice.modelPcm16(wave)
                            }
                        }
                    }
                }
            } finally {
                synchronized(lock) { current = null }
            }
        }
    }

    companion object {
        const val RATE = 22050
        private const val N = 1024
        private const val HOP = 256
        private val window = DoubleArray(N) { .5 - .5 * cos(2 * PI * it / N) }
        private val cosine = DoubleArray(N / 2) { cos(2 * PI * it / N) }
        private val sine = DoubleArray(N / 2) { -sin(2 * PI * it / N) }
        private val reversed = IntArray(N) { Integer.reverse(it) ushr 22 }
        // Windowed sinc, 147 phases for 24 kHz to 22.05 kHz.
        private val taps = Array(147) { phase ->
            val coeff = DoubleArray(32) {
                val x = it - 15 - phase / 147.0
                val low = if (x == 0.0) .9 else sin(PI * .9 * x) / (PI * x)
                low * (.5 + .5 * cos(PI * x / 16))
            }
            val sum = coeff.sum() * 32768
            DoubleArray(32) { coeff[it] / sum }
        }

        private fun spectrum(pcm: ShortArray, frames: Int, active: () -> Boolean): FloatArray {
            val signal = DoubleArray(pcm.size * 147 / 160)
            for (i in signal.indices) {
                if (i % 4096 == 0) check(active())
                val base = i * 160 / 147 - 15
                val filter = taps[i * 160 % 147]
                var sample = 0.0
                for (k in filter.indices) sample += filter[k] * pcm[(base + k).coerceIn(0, pcm.lastIndex)]
                signal[i] = sample
            }
            val out = FloatArray(513 * frames)
            val re = DoubleArray(N)
            val im = DoubleArray(N)
            for (frame in 0 until frames) {
                check(active())
                im.fill(0.0)
                for (i in 0 until N) {
                    val j = abs(frame * HOP + i - 384)
                    re[reversed[i]] = window[i] * signal[if (j < signal.size) j else 2 * signal.lastIndex - j]
                }
                var half = 1
                while (half < N) {
                    val step = N / (2 * half)
                    for (start in 0 until N step (2 * half)) {
                        for (j in 0 until half) {
                            val a = start + j
                            val b = a + half
                            val c = cosine[j * step]
                            val s = sine[j * step]
                            val r = re[b] * c - im[b] * s
                            val v = re[b] * s + im[b] * c
                            re[b] = re[a] - r
                            im[b] = im[a] - v
                            re[a] += r
                            im[a] += v
                        }
                    }
                    half *= 2
                }
                for (i in 0..512) out[i * frames + frame] = sqrt(re[i]*re[i]+im[i]*im[i]+1e-6).toFloat()
            }
            return out
        }
    }
}
