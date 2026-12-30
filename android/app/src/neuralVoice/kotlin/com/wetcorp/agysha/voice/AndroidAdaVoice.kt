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
    private val pack = VoicePack(
        context.applicationContext.assets,
        File(context.applicationContext.noBackupFilesDir, "ada-voice-a-v2"),
    )
    private val generation = AtomicLong()
    private val updating = AtomicBoolean()
    private val warming = AtomicBoolean()
    private val closed = AtomicBoolean()
    private var frontend: TinyVocaRussian? = null // worker owns both native sessions
    private var engine: TinyVocaVoice? = null
    private var packReady = false // worker-only

    private val local = LocalVoicePack(File(context.applicationContext.noBackupFilesDir, "ada-tone"))
    @Volatile private var tone: AdaToneTransfer? = null
    private val app = context.applicationContext
    private val xeniaDir = XeniaPack.current(XeniaPack.root(app))
    private var xenia: XeniaVoice? = null
    // A single look-ahead slot. Only the synthesis worker accesses the PCM.
    // Playback and prefetch share one ONNX session and never run inference concurrently.
    private val previewEpoch = AtomicLong()
    private var prepared: Triple<String, Float, ShortArray>? = null

    fun prefetch(text: String, rate: Float) {
        if (closed.get() || !hasXenia || text.isBlank() || text.length > 180) return
        val epoch = previewEpoch.get()
        executor.execute {
            fun active() = epoch == previewEpoch.get() && !closed.get()
            if (!active() || (prepared?.first == text && prepared?.second == rate)) return@execute
            prepared = null
            val samples = runCatching { xeniaEngine().speak(text, rate, ::active) }.getOrNull()
            if (active() && samples != null) prepared = Triple(text, rate, samples)
        }
    }

    fun clearPreview() {
        previewEpoch.incrementAndGet()
        if (!closed.get()) executor.execute { prepared = null }
    }

    fun downloadTone() = XeniaWorker.enqueue(app)
    val hasTone get() = local.installed
    val hasXenia get() = XeniaPack.complete(xeniaDir)

    fun setTone(path: String?, done: (Boolean) -> Unit): Boolean {
        if (closed.get() || !updating.compareAndSet(false, true)) return false
        executor.execute {
            val ok = runCatching {
                tone?.close()
                tone = null
                synchronized(LocalVoicePack::class.java) {
                    local.replace(path?.let { File(it) })
                }
            }.isSuccess
            updating.set(false)
            handler.post { done(ok && !closed.get()) }
        }
        return true
    }

    val supported get() = true

    // The model and stress frontend ship inside the neuralVoice APK assets;
    // the first utterance extracts them from the APK, never from the network.
    val downloaded get() = true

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
            packReady = false
            val ok = runCatching { pack.remove() }.isSuccess
            updating.set(false)
            handler.post { onDone(ok && !closed.get()) }
        }
        return true
    }

    /** Warm in parallel with the call: unpack bundled assets and load ONNX once. */
    fun prepare() {
        if (closed.get() || updating.get() || !warming.compareAndSet(false, true)) return
        executor.execute {
            try {
                if (!closed.get() && !updating.get()) {
                    if (hasXenia) runCatching { xeniaEngine() } else runCatching { models() }
                }
            } finally {
                warming.set(false)
            }
        }
    }

    /** A local turn stays local through a transient failure, including a slow background start. */
    fun speak(
        text: String,
        rate: Float = 0.98f,
        onStarted: () -> Unit,
        onDone: (AdaVoiceOutcome) -> Unit,
    ): Boolean {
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
        handler.postDelayed(startupTimeout, if (hasXenia) 25_000L else STARTUP_TIMEOUT_MS)
        executor.execute {
            val outcome = runCatching {
                ParcelFileDescriptor.AutoCloseOutputStream(workerFd).use { out ->
                    if (hasXenia) {
                        val next = prepared
                        prepared = null
                        if (next != null && next.first == text && next.second == rate && stillCurrent()) {
                            TinyVocaVoice.writeWave(out, next.third, XeniaVoice.SAMPLE_RATE)
                            return@use AdaVoiceOutcome.DONE
                        }
                        var spoken = text
                        var pcm: ShortArray? = null
                        for (attempt in 0..1) {
                            check(stillCurrent())
                            try {
                                pcm = xeniaEngine().speak(spoken, rate, ::stillCurrent)
                                break
                            } catch (_: IllegalArgumentException) {
                                if (attempt != 0) return@use AdaVoiceOutcome.UNSUPPORTED_TEXT
                                spoken = AdaVoiceText.spokenProse(text)
                                    ?: return@use AdaVoiceOutcome.UNSUPPORTED_TEXT
                            } catch (e: Exception) {
                                if (attempt != 0 || !stillCurrent()) throw e
                                closeXenia()
                            }
                        }
                        check(stillCurrent())
                        TinyVocaVoice.writeWave(out, checkNotNull(pcm), XeniaVoice.SAMPLE_RATE)
                        return@use AdaVoiceOutcome.DONE
                    }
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
                                val spoken = AdaVoiceText.spokenProse(text)
                                    ?: return@use AdaVoiceOutcome.UNSUPPORTED_TEXT
                                try {
                                    phones.plan(spoken)
                                } catch (_: IllegalArgumentException) {
                                    return@use AdaVoiceOutcome.UNSUPPORTED_TEXT
                                }
                            }
                            pcm = synth.speakPlan(sequence, rate, tone != null, ::stillCurrent)
                            break
                        } catch (_: InvalidVoicePackException) {
                            closeModels()
                            return@use AdaVoiceOutcome.INVALID_PACK
                        } catch (e: Exception) {
                            if (attempt != 0 || !stillCurrent()) throw e
                            closeModels()
                        }
                    }
                    val original = checkNotNull(pcm)
                    val converted = runCatching { tone?.convert(original, ::stillCurrent) }.getOrNull()
                    check(stillCurrent())
                    val audio = converted ?: original
                    val hz = if (converted == null) TinyVocaVoice.SAMPLE_RATE else AdaToneTransfer.RATE
                    if (converted == null) {
                        AdaNeuralTone.warmFeminine(audio, hz, ::stillCurrent)
                        AdaNeuralTone.raisePlaybackLevel(audio, hz, ::stillCurrent)
                    } else {
                        AdaNeuralTone.finishConverted(audio, hz, ::stillCurrent)
                    }
                    check(stillCurrent())
                    TinyVocaVoice.writeWave(out, audio, hz)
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
        const val STARTUP_TIMEOUT_MS = 12_000L
    }

    // Worker-only. The first call extracts and hashes the bundled assets;
    // subsequent calls reuse the verified files in no-backup storage.
    private fun models(): Pair<TinyVocaRussian, TinyVocaVoice> {
        if (!packReady) {
            pack.install(closed::get)
            packReady = true
        }
        val phones = frontend ?: TinyVocaRussian.open(pack.dictionary, pack.accent).also { frontend = it }
        val synth = engine ?: TinyVocaVoice.open(pack.weights).also { engine = it }
        if (tone == null && local.installed) tone = runCatching {
            synchronized(LocalVoicePack::class.java) {
                local.open { app.assets.open("voice_a/krai-v2.profile").use { it.readBytes() } }
            }
        }.getOrNull()
        return phones to synth
    }

    private fun xeniaEngine(): XeniaVoice =
        xenia ?: XeniaVoice.open(xeniaDir).also { xenia = it }

    private fun closeXenia() {
        runCatching { xenia?.close() }
        xenia = null
    }

    private fun closeModels() {
        runCatching { engine?.close() }
        runCatching { frontend?.close() }
        runCatching { tone?.close() }
        closeXenia()
        tone = null
        engine = null
        frontend = null
    }

    /** At interruption invalidate unplayed output; playback owns the audible fade. */
    fun cancelPending() {
        generation.incrementAndGet()
        runCatching { tone?.cancel() }
    }

    override fun close() {
        if (!closed.compareAndSet(false, true)) return
        cancelPending()
        playback.clear()
        executor.execute { closeModels() }
        executor.shutdown()
    }
}
