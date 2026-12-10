package com.wetcorp.agysha

import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import java.io.File
import kotlin.concurrent.thread

/** Turn-scoped playback. Never changes the device or music volume. */
internal class AdaCallPlayback(private val cacheDir: File) {
    private val handler = Handler(Looper.getMainLooper())
    private var wave: ParcelFileDescriptor? = null
    private var player: MediaPlayer? = null
    private var playing = false
    private var gain = 0f
    private var envelope = 0
    @Volatile private var waveGeneration = 0L
    private var interrupted: (() -> Unit)? = null

    /** The engine needs seekable storage, but no readable WAV survives a crash. */
    fun prepareWave(): ParcelFileDescriptor {
        val temp = File.createTempFile("ada_call_", ".wav", cacheDir)
        try {
            val fd = ParcelFileDescriptor.open(temp, ParcelFileDescriptor.MODE_READ_WRITE)
            if (!temp.delete()) {
                fd.close()
                error("Could not unlink temporary Ada playback")
            }
            wave = fd
            return fd
        } finally {
            if (temp.exists()) temp.delete()
        }
    }

    private fun closeWave() {
        val fd = wave
        wave = null
        try { fd?.close() } catch (_: Exception) {}
    }

    /** Returns false when synthesis is pending or this answer uses direct TTS. */
    fun play(softenVoice: Boolean, onStarted: () -> Unit, onComplete: (Boolean) -> Unit): Boolean {
        val audio = wave ?: return false
        if (!softenVoice) {
            startPlayback(audio, onStarted, onComplete)
            return true
        }
        val generation = ++waveGeneration
        // Duplicate before leaving the main thread. The worker must not touch
        // a turn that has been interrupted or keep its original FD alive.
        val input = try { audio.dup() } catch (_: Exception) {
            startPlayback(audio, onStarted, onComplete)
            return true
        }
        val output = try { audio.dup() } catch (_: Exception) {
            input.close()
            startPlayback(audio, onStarted, onComplete)
            return true
        }
        thread(name = "ada-voice-tone") {
            val processed = runCatching {
                ParcelFileDescriptor.AutoCloseInputStream(input).use { source ->
                    ParcelFileDescriptor.AutoCloseOutputStream(output).use { destination ->
                        AdaVoiceTone.soften(source.channel, destination.channel) {
                            generation != waveGeneration
                        }
                    }
                }
            }.isSuccess
            handler.post {
                if (wave !== audio || generation != waveGeneration) return@post
                if (processed) startPlayback(audio, onStarted, onComplete)
                else onComplete(false)
            }
        }
        return true
    }

    private fun startPlayback(
        audio: ParcelFileDescriptor,
        onStarted: () -> Unit,
        onComplete: (Boolean) -> Unit,
    ) {
        try {
            val current = MediaPlayer().also { player = it }
            current.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ASSISTANT)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build(),
            )
            current.setDataSource(audio.fileDescriptor, 0, audio.statSize)
            closeWave()
            current.setOnPreparedListener {
                if (player !== current) return@setOnPreparedListener
                try {
                    current.setVolume(0.25f, 0.25f)
                    gain = 0.25f
                    current.start()
                    playing = true
                    fadeTo(current, 1f, 96) {}
                    onStarted()
                } catch (_: Exception) {
                    if (player === current) onComplete(false)
                }
            }
            current.setOnCompletionListener {
                if (player === current) onComplete(true)
            }
            current.setOnErrorListener { _, _, _ ->
                if (player === current) onComplete(false)
                true
            }
            current.prepareAsync()
        } catch (_: Exception) {
            onComplete(false)
        }
    }

    /** Fade out only when audible; pending synthesis/prepare stops immediately. */
    fun interrupt(done: () -> Unit) {
        val current = player
        if (!playing || current == null) {
            clear()
            done()
            return
        }
        // A second stop must finish the old MethodChannel call too.
        val previous = interrupted
        interrupted = done
        previous?.invoke()
        fadeTo(current, 0f, 128) { clear() }
    }

    fun clear() {
        waveGeneration++
        envelope++
        playing = false
        gain = 0f
        val current = player
        player = null
        try { current?.release() } catch (_: Exception) {}
        closeWave()
        val callback = interrupted
        interrupted = null
        callback?.invoke()
    }

    private fun fadeTo(current: MediaPlayer, target: Float, milliseconds: Long, done: () -> Unit) {
        val generation = ++envelope
        val from = gain
        val steps = 8
        for (step in 1..steps) {
            handler.postDelayed({
                if (player !== current || generation != envelope) return@postDelayed
                val t = step.toFloat() / steps
                val curve = if (target > from) 1 - (1 - t) * (1 - t) else t
                gain = from + (target - from) * curve
                try {
                    current.setVolume(gain, gain)
                } catch (_: Exception) {
                    done()
                    return@postDelayed
                }
                if (step == steps) done()
            }, milliseconds * step / steps)
        }
    }
}
