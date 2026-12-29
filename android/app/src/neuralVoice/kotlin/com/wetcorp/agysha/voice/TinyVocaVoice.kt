package com.wetcorp.agysha.voice

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import java.io.Closeable
import java.io.File
import java.io.OutputStream
import java.nio.FloatBuffer
import java.nio.LongBuffer
import kotlin.math.abs
import kotlin.math.roundToInt

/** Experimental offline voice A. Own on a dedicated worker; no microphone, storage writes or network. */
internal class TinyVocaVoice private constructor(
    private val env: OrtEnvironment,
    private val session: OrtSession,
) : Closeable {
    data class Utterance(
        val tokens: LongArray,
        val stress: LongArray,
        val prosody: AdaVoiceProsody = AdaVoiceProsody.NEUTRAL,
    ) {
        init {
            require(tokens.size in 3..512 && stress.size == tokens.size)
            require(tokens.first() == 1L && tokens.last() == 2L)
            require(tokens.all { it in 1..60 } && tokens.drop(1).dropLast(1).none { it <= 2L })
            require(tokens.any { it in 17..60 })
            require(stress.all { it in 0..2 })
            require(tokens.indices.all { stress[it] == 0L || tokens[it] in 53..60 })
        }
    }

    /** Fixed voice index 0 is the author's female preset F, shared by all phrase styles. */
    @Synchronized
    fun speak(utterance: Utterance, rate: Float = 0.98f, expressive: Boolean = false): ShortArray {
        val n = utterance.tokens.size.toLong()
        OnnxTensor.createTensor(env, LongBuffer.wrap(utterance.tokens), longArrayOf(1, n)).use { tokens ->
            OnnxTensor.createTensor(env, LongBuffer.wrap(utterance.stress), longArrayOf(1, n)).use { stress ->
                OnnxTensor.createTensor(env, LongBuffer.wrap(longArrayOf(0)), longArrayOf(1)).use { voice ->
                    val style = utterance.prosody
                    scalar(style.speed * (rate.coerceIn(0.85f, 1.10f) / 0.98f)).use { speed ->
                        scalar(style.pitchShift).use { pitch ->
                            scalar(style.pitchRange * if (expressive) 1.17f else 1f).use { range ->
                                session.run(
                                    mapOf("tokens" to tokens, "stress" to stress, "voice" to voice,
                                        "speed" to speed, "pitch_shift" to pitch, "pitch_range" to range)
                                ).use { result ->
                                    val durations = (result.get("durations").get().value as Array<*>).single() as LongArray
                                    require(durations.size == n.toInt() && durations.all { it >= 0 })
                                    val frames = durations.sum()
                                    require(frames in 1..3000)
                                    val audio = (result.get("audio").get().value as Array<*>).single() as FloatArray
                                    require(audio.size == frames.toInt() * 256)
                                    return modelPcm16(audio)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private fun scalar(value: Float): OnnxTensor =
        OnnxTensor.createTensor(env, FloatBuffer.wrap(floatArrayOf(value)), longArrayOf(1))

    @Synchronized
    fun speakPlan(plan: List<Utterance>, rate: Float = 0.98f, expressive: Boolean = false, active: () -> Boolean): ShortArray {
        require(plan.size in 1..6)
        var total = 0
        val clips = plan.map {
            check(active())
            speak(it, if (expressive) rate * 0.958f else rate, expressive).also { clip ->
                total += clip.size
                require(total <= 1_200_000)
            }
        }
        check(active())
        return joinPhrases(clips, plan.map { it.prosody.pauseAfterMs }, active)
    }

    @Synchronized
    override fun close() = session.close()

    companion object {
        const val SAMPLE_RATE = 24_000

        /** The vocoder can briefly overshoot full scale. Avoid flattening those crests on
         * conversion: scale the whole phrase only when needed, with no timbre/pitch filter.
         * The playback leveler still handles listening level and headroom after this step.
         */
        internal fun modelPcm16(audio: FloatArray): ShortArray {
            var peak = 1f
            for (sample in audio) {
                require(sample.isFinite())
                peak = maxOf(peak, abs(sample))
            }
            if (peak == 1f) {
                return ShortArray(audio.size) { (audio[it] * 32767).roundToInt().toShort() }
            }
            val scale = 32767.0 / peak
            return ShortArray(audio.size) { (audio[it] * scale).roundToInt().toShort() }
        }

        /**
         * The model already pads every separately rendered phrase with quiet audio.
         * Count that toward the requested gap instead of paying both pauses.
         * Only inserted zero samples are reduced; generated PCM is never trimmed.
         */
        internal fun joinPhrases(
            clips: List<ShortArray>,
            requestedGapMs: List<Int>,
            active: () -> Boolean,
        ): ShortArray {
            require(clips.size in 1..6 && requestedGapMs.size == clips.size)
            val pauses = IntArray(clips.size)
            val minimum = SAMPLE_RATE * 24 / 1000
            for (i in 0 until clips.lastIndex) {
                val target = SAMPLE_RATE * requestedGapMs[i] / 1000
                val present = quietEdge(clips[i], leading = false) +
                    quietEdge(clips[i + 1], leading = true)
                pauses[i] = (target - present).coerceIn(minOf(minimum, target), target)
            }
            val total = clips.sumOf { it.size } + pauses.sum()
            require(total in 1..1_200_000)
            return ShortArray(total).also { pcm ->
                var offset = 0
                clips.forEachIndexed { index, clip ->
                    check(active())
                    clip.copyInto(pcm, offset)
                    offset += clip.size + pauses[index]
                }
            }
        }

        private fun quietEdge(pcm: ShortArray, leading: Boolean): Int {
            val limit = minOf(pcm.size / 4, SAMPLE_RATE / 4)
            var quiet = 0
            while (quiet < limit) {
                val i = if (leading) quiet else pcm.lastIndex - quiet
                if (pcm[i].toInt() !in -48..48) break
                quiet++
            }
            return quiet
        }

        fun open(weights: File): TinyVocaVoice {
            Pin.requireApproved(weights, Pin.MODEL)
            val env = OrtEnvironment.getEnvironment()
            env.setTelemetry(false)
            OrtSession.SessionOptions().use { options ->
                options.setIntraOpNumThreads(2)
                options.setInterOpNumThreads(1)
                val session = env.createSession(weights.absolutePath, options)
                try {
                    require(session.inputNames == setOf("tokens", "stress", "voice", "speed", "pitch_shift", "pitch_range"))
                    require(session.outputNames == setOf("audio", "durations"))
                    return TinyVocaVoice(env, session)
                } catch (e: Exception) {
                    session.close()
                    throw e
                }
            }
        }

        /** Write one PCM16 mono WAV to a caller-owned stream (e.g. existing anonymous playback FD). */
        fun writeWave(output: OutputStream, pcm: ShortArray, sampleRate: Int = SAMPLE_RATE) {
            require(pcm.size in 1..1_200_000 && sampleRate in 8_000..96_000)
            val byteCount = pcm.size * 2
            val le16 = { value: Int -> output.write(value and 255); output.write(value ushr 8 and 255) }
            val le32 = { value: Int -> le16(value); le16(value ushr 16) }
            output.write("RIFF".toByteArray(Charsets.US_ASCII))
            le32(36 + byteCount)
            output.write("WAVEfmt ".toByteArray(Charsets.US_ASCII))
            le32(16)
            le16(1)
            le16(1)
            le32(sampleRate)
            le32(sampleRate * 2)
            le16(2)
            le16(16)
            output.write("data".toByteArray(Charsets.US_ASCII))
            le32(byteCount)
            val bytes = ByteArray(byteCount)
            for (i in pcm.indices) {
                val value = pcm[i].toInt()
                bytes[i * 2] = value.toByte()
                bytes[i * 2 + 1] = (value ushr 8).toByte()
            }
            output.write(bytes)
        }
    }
}
