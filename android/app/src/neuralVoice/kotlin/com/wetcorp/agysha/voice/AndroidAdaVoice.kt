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
 * bounded network transfers (explicit install only) and all inference stay on one worker.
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

    /** Warm model loads in parallel with the caller's first spoken words. Never downloads. */
    fun prepare() {
        if (closed.get() || !downloaded || updating.get() || !warming.compareAndSet(false, true)) return
        executor.execute {
            if (!closed.get() && !updating.get()) runCatching { models() }
            warming.set(false)
        }
    }

    /**
     * Once accepted, emits start and one completion (unless cancelled). A failed synthesis
     * calls onDone(false) without logging private text so the caller can use offline TTS.
     */
    fun speak(text: String, onStarted: () -> Unit, onDone: (Boolean) -> Unit): Boolean {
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
                onDone(false)
            }
        }
        handler.postDelayed(startupTimeout, 5_000L)
        executor.execute {
            val ok = runCatching {
                ParcelFileDescriptor.AutoCloseOutputStream(workerFd).use { out ->
                    check(stillCurrent())
                    val (phones, synth) = models()
                    val sequence = phones.plan(text)
                    val pcm = synth.speakPlan(sequence, ::stillCurrent)
                    TinyVocaVoice.writeWave(out, pcm)
                }
            }.isSuccess
            handler.post {
                if (!stillCurrent()) {
                    handler.removeCallbacks(startupTimeout)
                    return@post
                }
                if (ok && playback.play(
                        softenVoice = false,
                        onStarted = {
                            handler.removeCallbacks(startupTimeout)
                            if (stillCurrent()) onStarted()
                        },
                        onComplete = { success ->
                            handler.removeCallbacks(startupTimeout)
                            if (stillCurrent()) onDone(success)
                        },
                    )
                ) return@post
                handler.removeCallbacks(startupTimeout)
                playback.clear()
                onDone(false)
            }
        }
        return true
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
