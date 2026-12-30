package com.wetcorp.agysha.voice

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import java.io.Closeable
import java.io.File
import java.nio.FloatBuffer
import java.nio.LongBuffer

/** Silero v5, speaker xenia, 48 kHz. One worker thread owns the sessions. */
internal class XeniaVoice private constructor(
    private val env: OrtEnvironment,
    private val ngram: OrtSession,
    private val acoustic: OrtSession,
    private val vocoder: OrtSession,
    private val speech: XeniaSpeech,
) : Closeable {
    fun speak(text: String, rate: Float, active: () -> Boolean): ShortArray {
        val pace = (1f / rate.coerceIn(0.85f, 1.10f)).coerceIn(0.85f, 1.25f)
        val pieces = speech.phrases(text)
        val clips = ArrayList<FloatArray>(pieces.size)
        var total = 0
        for (ids in pieces) {
            check(active())
            val clip = synthesize(ids, pace)
            total += clip.size
            require(total <= 1_050_000)
            clips.add(clip)
        }
        check(active())
        return TinyVocaVoice.modelPcm16(join(clips)).also {
            AdaNeuralTone.raisePlaybackLevel(it, SAMPLE_RATE, active)
        }.let(::shortenPauses)
    }

    // Only trim sustained quiet, retaining both consonant tails and breath.
    private fun shortenPauses(pcm: ShortArray): ShortArray {
        val window = SAMPLE_RATE / 100
        var quietStart = 0
        var write = 0
        var read = 0
        while (read < pcm.size) {
            val end = minOf(pcm.size, read + window)
            var peak = 0
            for (i in read until end) peak = maxOf(peak, kotlin.math.abs(pcm[i].toInt()))
            if (peak > 150 || end == pcm.size) {
                val keep = if (quietStart == 0 || end == pcm.size) 4 else 12
                val side = keep * window
                if (read - quietStart > side * 2) {
                    pcm.copyInto(pcm, write, quietStart, quietStart + side)
                    write += side
                    quietStart = read - side
                }
                pcm.copyInto(pcm, write, quietStart, end)
                write += end - quietStart
                quietStart = end
            }
            read = end
        }
        return pcm.copyOf(write)
    }

    private fun synthesize(ids: LongArray, pace: Float): FloatArray {
        val n = ids.size
        require(n in 3..240)
        val duration = FloatArray(n) { pace }
        val pitch = FloatArray(n) { 1f }
        OnnxTensor.createTensor(env, LongBuffer.wrap(ids), longArrayOf(1, n.toLong())).use { sequence ->
            OnnxTensor.createTensor(env, LongBuffer.wrap(longArrayOf(SPEAKER)), longArrayOf(1)).use { speaker ->
                OnnxTensor.createTensor(env, FloatBuffer.wrap(duration), longArrayOf(1, n.toLong())).use { durs ->
                    OnnxTensor.createTensor(env, FloatBuffer.wrap(pitch), longArrayOf(1, n.toLong())).use { coefs ->
                        acoustic.run(
                            mapOf(
                                "sequence" to sequence,
                                "speaker_ids" to speaker,
                                "durs_rate" to durs,
                                "pitch_coefs" to coefs,
                            ),
                        ).use { result ->
                            // The acoustic result owns the 192-channel mel tensor.
                            // Pass it through while the result is open. Only the
                            // vocoder outputs have 1201 Fourier bins.
                            val mel = result.get("mel").get() as OnnxTensor
                            val shape = mel.info.shape
                            require(shape.size == 3 && shape[0] == 1L &&
                                shape[1] == 192L && shape[2] in 1L..900L)
                            return vocode(mel)
                        }
                    }
                }
            }
        }
    }

    private fun vocode(mel: OnnxTensor): FloatArray {
        vocoder.run(mapOf("mel" to mel)).use { result ->
            return XeniaIstft.wave(
                plane(result.get("mag").get().value),
                plane(result.get("x").get().value),
                plane(result.get("y").get().value),
            )
        }
    }

    @Suppress("UNCHECKED_CAST")
    private fun plane(value: Any?): Array<FloatArray> {
        val batch = value as Array<*>
        require(batch.size == 1)
        val bins = batch[0] as Array<FloatArray>
        require(bins.size == 1201 && bins[0].isNotEmpty() && bins[0].size <= 900)
        return bins
    }

    override fun close() {
        runCatching { ngram.close() }
        runCatching { acoustic.close() }
        runCatching { vocoder.close() }
    }

    private fun join(clips: List<FloatArray>): FloatArray {
        if (clips.size == 1) return clips[0]
        val gap = SAMPLE_RATE * 60 / 1000
        val size = clips.sumOf { it.size } + gap * (clips.size - 1)
        val out = FloatArray(size)
        var at = 0
        for ((index, clip) in clips.withIndex()) {
            clip.copyInto(out, at)
            at += clip.size
            if (index != clips.lastIndex) at += gap
        }
        return out
    }

    companion object {
        const val SAMPLE_RATE = 48_000
        private const val SPEAKER = 4L // xenia

        fun open(dir: File): XeniaVoice {
            val speech = XeniaSpeech.load(File(dir, "ngrams.json"), File(dir, "exceptions.json"))
            val env = OrtEnvironment.getEnvironment()
            env.setTelemetry(false)
            var ngram: OrtSession? = null
            var acoustic: OrtSession? = null
            var vocoder: OrtSession? = null
            try {
                ngram = session(env, File(dir, "ngram_core.onnx"))
                acoustic = session(env, File(dir, "acoustic_v5_ru.onnx"))
                vocoder = session(env, File(dir, "vocoder_v5_ru.onnx"))
                require("ind" in ngram.inputNames && "offsets" in ngram.inputNames)
                require(acoustic.inputNames.containsAll(setOf("sequence", "speaker_ids", "durs_rate", "pitch_coefs")))
                require("mel" in vocoder.inputNames)
                speech.bind(env, ngram)
                return XeniaVoice(env, ngram, acoustic, vocoder, speech)
            } catch (error: Exception) {
                runCatching { ngram?.close() }
                runCatching { acoustic?.close() }
                runCatching { vocoder?.close() }
                throw error
            }
        }

        private fun session(env: OrtEnvironment, file: File): OrtSession =
            OrtSession.SessionOptions().use { options ->
                options.setIntraOpNumThreads(2)
                options.setInterOpNumThreads(1)
                env.createSession(file.absolutePath, options)
            }
    }
}
