package com.wetcorp.agysha.voice

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import com.wetcorp.agysha.AdaCallPlayback
import java.io.Closeable
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

/**
 * Russian voice A, computed locally. Entry points belong to the Activity/main thread;
 * bounded background loading of the pack and all inference stay on one worker.
 */
internal class AndroidAdaVoice(context: Context, private val playback: AdaCallPlayback) : Closeable {
    private val handler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()
    private val pack = VoicePack(File(context.applicationContext.noBackupFilesDir, "ada-voice-a-v1"))
    private val generation = AtomicLong()
    private val updating = AtomicBoolean()
    private val warming = AtomicBoolean()
    private val closed = AtomicBoolean()
    private var frontend: TinyVocaRussian? = null // worker owns both native sessions
    private var engine: TinyVocaVoice? = null

    val supported get() = true
    val downloaded get() = pack.installed

    /** Bind only to an explicit press on a screen showing the download size. */
    fun installOnExplicitTap(onDone: (Boolean) -> Unit): Boolean {
        if (closed.get() || !updating.compareAndSet(false, true)) return false
        executor.execute {
            val ok = runCatching { pack.install(closed::get) }.isSuccess
            updating.set(false)
            handler.post { onDone(ok && !closed.get()) }
        }
        return true
    }

    /** Do not stop a playing utterance; it no longer depends on the pack file. */
    fun remove(onDone: (Boolean) -> Unit): Boolean {
        if (closed.get() || !updating.compareAndSet(false, true)) return false
        executor.execute {
            closeModels()
            val ok = runCatching { pack.remove() }.isSuccess
            updating.set(false)
            handler.post { onDone(ok && !closed.get()) }
        }
        return true
    }

    /**
     * Warm the voice in parallel with the call. If the pack is absent it is
     * fetched quietly in the background (current reply stays on system TTS),
     * then cached so later replies use the neural voice without any settings item.
     */
    fun prepare() {
        if (closed.get() || updating.get() || !warming.compareAndSet(false, true)) return
        executor.execute {
            try {
                if (!closed.get() && !pack.installed &&
                    updating.compareAndSet(false, true)
                ) {
                    try {
                        runCatching { pack.install(closed::get) }
                    } finally {
                        updating.set(false)
                    }
                }
                if (!closed.get() && !updating.get() && pack.installed) {
                    runCatching { models() }
                }
            } finally {
                warming.set(false)
            }
        }
    }

    /** A local turn stays local through a transient failure, including a slow background start. */
    fun speak(text: String, onStarted: () -> Unit, onDone: (AdaVoiceOutcome) -> Unit): Boolean {
        if (!downloaded || updating.get() || closed.get()) return false
        val turn = generation.incrementAndGet()
        playback.clear()
        val workerFd = runCatching { playback.prepareWave().dup() }.getOrElse {
            playback.clear()
            return false
        }
        fun stillCurrent() = !closed.get() && generation.get() == turn
        val startupTimeout = Runnable {
            if (stillCurrent()) {
                // Inference may still finish in native code; do not allow it to play or signal later.
                generation.incrementAndGet()
                playback.clear()
                onDone(AdaVoiceOutcome.UNAVAILABLE)
            }
        }
        handler.postDelayed(startupTimeout, STARTUP_TIMEOUT_MS)
        executor.execute {
            val outcome = runCatching {
                ParcelFileDescriptor.AutoCloseOutputStream(workerFd).use { out ->
                    // Retry a transient inference/session failure once on the same worker and
                    // within the same deadline. Never graph an unsupported text or replay audio.
                    var pcm: ShortArray? = null
                    for (attempt in 0..1) {
                        check(stillCurrent())
                        try {
                            val (phones, synth) = models()
                            val sequence = try {
                                phones.plan(text)
                            } catch (_: IllegalArgumentException) {
                                return@use AdaVoiceOutcome.UNSUPPORTED_TEXT
                            }
                            pcm = synth.speakPlan(sequence, ::stillCurrent)
                            break
                        } catch (_: InvalidVoicePackException) {
                            closeModels()
                            return@use AdaVoiceOutcome.INVALID_PACK
                        } catch (e: Exception) {
                            if (attempt != 0 || !stillCurrent()) throw e
                            closeModels()
                        }
                    }
                    val audio = checkNotNull(pcm)
                    AdaNeuralTone.warmFeminine(audio, TinyVocaVoice.SAMPLE_RATE, ::stillCurrent)
                    AdaNeuralTone.raisePlaybackLevel(audio, TinyVocaVoice.SAMPLE_RATE, ::stillCurrent)
                    TinyVocaVoice.writeWave(out, audio)
                    AdaVoiceOutcome.DONE
                }
            }.getOrDefault(AdaVoiceOutcome.UNAVAILABLE)
            handler.post {
                if (!stillCurrent()) {
                    handler.removeCallbacks(startupTimeout)
                    return@post
                }
                if (outcome == AdaVoiceOutcome.DONE && playback.play(
                        softenVoice = false,
                        onStarted = {
                            handler.removeCallbacks(startupTimeout)
                            if (stillCurrent()) onStarted()
                        },
                        onComplete = { success ->
                            handler.removeCallbacks(startupTimeout)
                            if (stillCurrent()) {
                                onDone(if (success) AdaVoiceOutcome.DONE else AdaVoiceOutcome.UNAVAILABLE)
                            }
                        },
                    )
                ) return@post
                handler.removeCallbacks(startupTimeout)
                playback.clear()
                onDone(if (outcome == AdaVoiceOutcome.DONE) AdaVoiceOutcome.UNAVAILABLE else outcome)
            }
        }
        return true
    }

    private companion object {
        const val STARTUP_TIMEOUT_MS = 7_000L
    }

    private fun models(): Pair<TinyVocaRussian, TinyVocaVoice> {
        val phones = frontend ?: TinyVocaRussian.open(pack.dictionary, pack.accent).also { frontend = it }
        val synth = engine ?: TinyVocaVoice.open(pack.weights).also { engine = it }
        return phones to synth
    }

    private fun closeModels() {
        runCatching { engine?.close() }
        runCatching { frontend?.close() }
        engine = null
        frontend = null
    }

    /** At interruption invalidate unplayed output; playback owns the audible fade. */
    fun cancelPending() { generation.incrementAndGet() }

    override fun close() {
        if (!closed.compareAndSet(false, true)) return
        cancelPending()
        playback.clear()
        executor.execute { closeModels() }
        executor.shutdown()
    }
}
