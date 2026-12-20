package com.wetcorp.agysha.voice

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import java.io.Closeable
import java.io.File
import java.nio.FloatBuffer
import java.nio.LongBuffer
import kotlin.math.abs
import kotlin.math.roundToInt

/** Piper ru_RU-irina-medium (INT8), packaged for offline use by Ada. */
internal class PiperVoice private constructor(
    private val env: OrtEnvironment,
    private val session: OrtSession,
) : Closeable {
    data class Utterance(
        val tokens: LongArray,
        val prosody: AdaVoiceProsody = AdaVoiceProsody.NEUTRAL,
    ) {
        init {
            require(tokens.size in 3..512 && tokens.first() == 1L && tokens.last() == 2L)
        }
    }

    @Synchronized
    fun speak(utterance: Utterance, rate: Float = 0.98f): ShortArray {
        val n = utterance.tokens.size
        val lengthScale = (1.0 / (rate.coerceIn(0.85f, 1.1f) * utterance.prosody.speed))
            .coerceIn(0.8, 1.3)
        OnnxTensor.createTensor(env, LongBuffer.wrap(utterance.tokens), longArrayOf(1, n.toLong())).use { input ->
            OnnxTensor.createTensor(env, LongBuffer.wrap(longArrayOf(n.toLong())), longArrayOf(1)).use { lengths ->
                OnnxTensor.createTensor(
                    env,
                    FloatBuffer.wrap(floatArrayOf(0.667f, lengthScale.toFloat(), 0.8f)),
                    longArrayOf(3),
                ).use { scales ->
                    session.run(mapOf(
                        "input" to input,
                        "input_lengths" to lengths,
                        "scales" to scales,
                    )).use { result ->
                        val outer = result.get("output").get().value as Array<*>
                        val batch = outer.single() as Array<*>
                        val channel = batch.single() as Array<*>
                        val audio = channel.single() as FloatArray
                        require(audio.size in 120..MAX_PHRASE_SAMPLES)
                        return modelPcm16(audio)
                    }
                }
            }
        }
    }

    @Synchronized
    fun speakPlan(plan: List<Utterance>, rate: Float, active: () -> Boolean): ShortArray {
        require(plan.size in 1..32)
        val clips = plan.map {
            check(active())
            speak(it, rate)
        }
        check(active())
        var total = clips.sumOf { it.size } + (clips.size - 1) * pauseSamples
        require(total <= MAX_TOTAL_SAMPLES)
        val joined = ShortArray(total)
        var at = 0
        clips.forEachIndexed { index, clip ->
            System.arraycopy(clip, 0, joined, at, clip.size)
            at += clip.size
            if (index != clips.lastIndex) {
                // Leave a breath between sentences; each Piper clip already has a
                // little silence at its edges, so the extra gap stays short.
                at += pauseSamples
            }
        }
        return joined
    }

    @Synchronized
    override fun close() = session.close()

    companion object {
        const val SAMPLE_RATE = 22_050
        private const val TARGET_PEAK = 0.84f
        // TinyVocaVoice.writeWave принимает до MAX_TOTAL_SAMPLES; 1,2 млн
        // сэмплов — это ~54 с речи, длинный ответ Ады не срывается в системный
        // TTS, а одна фраза после splitLong(160) всё равно намного короче.
        private const val MAX_PHRASE_SAMPLES = 660_000
        private const val MAX_TOTAL_SAMPLES = 1_200_000
        private const val pauseSamples = SAMPLE_RATE * 110 / 1000

        private fun modelPcm16(audio: FloatArray): ShortArray {
            var peak = 0f
            for (sample in audio) {
                require(sample.isFinite())
                peak = maxOf(peak, abs(sample))
            }
            require(peak > 0f)
            // Модель отдаёт сырой float с пиком около 0.08–0.1, а не готовый
            // −3 dBFS: без нормировки Ада шептала в 10 раз тише системного
            // голоса (MAX_GAIN в raisePlaybackLevel поднимает лишь на +4 дБ).
            // Тянем пик к 0.84 полной шкалы — громко, но без клиппинга.
            val scale = TARGET_PEAK * 32767.0 / peak
            val pcm = ShortArray(audio.size) { (audio[it] * scale).roundToInt().coerceIn(-32768, 32767).toShort() }
            val fade = minOf(SAMPLE_RATE / 200, pcm.size / 4) // 5 ms click guard
            for (i in 0 until fade) {
                val gain = i.toDouble() / fade
                pcm[i] = (pcm[i] * gain).roundToInt().toShort()
                val j = pcm.lastIndex - i
                pcm[j] = (pcm[j] * gain).roundToInt().toShort()
            }
            return pcm
        }

        fun open(weights: File): PiperVoice {
            Pin.requireApproved(weights, Pin.MODEL)
            val env = OrtEnvironment.getEnvironment()
            env.setTelemetry(false)
            OrtSession.SessionOptions().use { options ->
                options.setIntraOpNumThreads(2)
                options.setInterOpNumThreads(1)
                val session = try {
                    env.createSession(weights.absolutePath, options)
                } catch (e: Exception) {
                    throw InvalidVoicePackException("Piper model failed to load: ${e.message}")
                }
                return PiperVoice(env, session)
            }
        }
    }
}
