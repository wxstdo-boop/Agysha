package com.wetcorp.agysha

import android.annotation.TargetApi
import android.content.res.AssetFileDescriptor
import android.media.MediaPlayer
import android.media.VolumeShaper
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import java.io.File
import kotlin.concurrent.thread

/** Turn-scoped playback. Never changes the device or music volume. */
internal class AdaCallPlayback(
    private val cacheDir: File,
    private val beforeAudible: () -> Unit,
) {
    private val handler = Handler(Looper.getMainLooper())
    private var wave: ParcelFileDescriptor? = null
    private var player: MediaPlayer? = null
    @Volatile private var playing = false
    @Volatile private var acousticTailUntil = 0L

    fun mayBeAudible(): Boolean = playing
    fun inAcousticTail(now: Long): Boolean = now < acousticTailUntil
    @Volatile private var outputDeviceType: Int? = null

    /** Actual playing MediaPlayer route, not the requested communication device. */
    fun confirmedOutputType(): Int? = outputDeviceType
    private var gain = 0f
    private var envelope = 0
    @Volatile private var waveGeneration = 0L
    private var shaper: CallShaper? = null
    private val interruptCallbacks = mutableListOf<() -> Unit>()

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

    /**
     * Play a bundled recording on the same call route as synthesized replies.
     * The bytes are not rewritten: stress and timbre stay exactly as recorded.
     */
    fun playAsset(
        audio: AssetFileDescriptor,
        onStarted: () -> Unit,
        onComplete: (Boolean) -> Unit,
    ): Boolean {
        waveGeneration++
        val current = MediaPlayer()
        player = current
        return try {
            current.setAudioAttributes(AdaCallAudioRoute.speechAttributes())
            current.setDataSource(audio.fileDescriptor, audio.startOffset, audio.length)
            runCatching { audio.close() }
            armPlayer(current, onStarted, onComplete)
            true
        } catch (_: Exception) {
            runCatching { audio.close() }
            if (player === current) {
                player = null
                runCatching { current.release() }
            }
            false
        }
    }

    private fun startPlayback(
        audio: ParcelFileDescriptor,
        onStarted: () -> Unit,
        onComplete: (Boolean) -> Unit,
    ) {
        try {
            val current = MediaPlayer().also { player = it }
            current.setAudioAttributes(AdaCallAudioRoute.speechAttributes())
            current.setDataSource(audio.fileDescriptor, 0, audio.statSize)
            closeWave()
            armPlayer(current, onStarted, onComplete)
        } catch (_: Exception) {
            onComplete(false)
        }
    }

    private fun armPlayer(
        current: MediaPlayer,
        onStarted: () -> Unit,
        onComplete: (Boolean) -> Unit,
    ) {
        current.setOnPreparedListener {
            if (player !== current) return@setOnPreparedListener
            try {
                // Let the audio mixer interpolate sample-by-sample when
                // supported; keep a per-player ramp for OEM failures.
                shaper = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    runCatching { MixerShaper(current) }.getOrNull()
                } else {
                    null
                }
                if (shaper == null) {
                    current.setVolume(0.46f, 0.46f)
                    gain = 0.46f
                }
                // Publish before start, when a route can still be unknown.
                // The capture pump must never see this window as silent.
                beforeAudible()
                playing = true
                current.start()
                observeOutputRoute(current)
                val currentShaper = shaper
                if (currentShaper != null) {
                    try {
                        currentShaper.play()
                    } catch (_: Exception) {
                        currentShaper.close()
                        shaper = null
                    }
                } else {
                    fadeTo(current, 1f, 54L) {}
                }
                onStarted()
            } catch (_: Exception) {
                if (player === current) onComplete(false)
            }
        }
        current.setOnCompletionListener {
            if (player === current) {
                if (interruptCallbacks.isNotEmpty()) clear() else onComplete(true)
            }
        }
        current.setOnErrorListener { _, _, _ ->
            if (player === current) {
                if (interruptCallbacks.isNotEmpty()) clear() else onComplete(false)
            }
            true
        }
        current.prepareAsync()
    }

    private fun observeOutputRoute(current: MediaPlayer) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return
        fun refresh() {
            if (player === current && playing) {
                outputDeviceType = runCatching { current.routedDevice?.type }.getOrNull()
            }
        }
        runCatching { current.addOnRoutingChangedListener({ refresh() }, handler) }
        refresh()
        // The mixer can publish the initial route after MediaPlayer.start().
        handler.postDelayed({ refresh() }, 100)
    }

    /** Fade out only when audible; pending synthesis/prepare stops immediately. */
    fun interrupt(done: () -> Unit) {
        val current = player
        if (!playing || current == null) {
            clear()
            done()
            return
        }
        // Repeated presses wait for the same fade. Acknowledging an earlier
        // press now would restart the microphone while audio is still playing.
        interruptCallbacks.add(done)
        if (interruptCallbacks.size > 1) return
        val currentShaper = shaper
        if (currentShaper != null) {
            try {
                currentShaper.fadeOut(INTERRUPT_FADE_MS)
                handler.postDelayed({
                    if (player === current) clear()
                }, INTERRUPT_FADE_MS + MIXER_TAIL_MS)
                return
            } catch (_: Exception) {
                val currentVolume = runCatching { currentShaper.volume }.getOrDefault(1f)
                gain = currentVolume.coerceIn(0f, 1f)
                // Apply the equivalent amplitude before removing the shaper
                // so the fallback never bounces back to full volume.
                if (runCatching { current.setVolume(gain, gain) }.isFailure) {
                    clear()
                    return
                }
                runCatching { currentShaper.close() }
                shaper = null
            }
        }
        fadeTo(current, 0f, INTERRUPT_FADE_MS) { clear() }
    }

    fun clear() {
        waveGeneration++
        envelope++
        val wasPlaying = playing
        outputDeviceType = null
        gain = 0f
        val current = player
        player = null
        shaper = null // MediaPlayer.release owns the attached mixer shaper.
        val released = runCatching { current?.release() }.isSuccess
        if (wasPlaying) acousticTailUntil = SystemClock.elapsedRealtime() + ACOUSTIC_TAIL_MS
        if (released && current != null) playing = false
        closeWave()
        val callbacks = interruptCallbacks.toList()
        interruptCallbacks.clear()
        callbacks.forEach { it() }
    }

    private fun fadeTo(current: MediaPlayer, target: Float, milliseconds: Long, done: () -> Unit) {
        val generation = ++envelope
        val from = gain
        val steps = 16
        for (step in 1..steps) {
            handler.postDelayed({
                if (player !== current || generation != envelope) return@postDelayed
                val t = step.toFloat() / steps
                val curve = if (target > from) 1 - (1 - t) * (1 - t) else t * t * (3 - 2 * t)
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

    // Keep unavailable framework types out of the parent class's runtime
    // signatures so init/clear are safe even on old Android versions.
    private interface CallShaper {
        val volume: Float
        fun play()
        fun fadeOut(milliseconds: Long)
        fun close()
    }

    @TargetApi(Build.VERSION_CODES.O)
    private class MixerShaper(player: MediaPlayer) : CallShaper {
        private val shaper = player.createVolumeShaper(volumeCurve(54L, 0.46f, 1f))

        override val volume: Float get() = shaper.volume
        override fun play() = shaper.apply(VolumeShaper.Operation.PLAY)

        override fun fadeOut(milliseconds: Long) {
            shaper.replace(
                volumeCurve(milliseconds, 1f, 0f),
                VolumeShaper.Operation.PLAY,
                /* join = */ true,
            )
        }

        override fun close() = shaper.close()

        private fun volumeCurve(milliseconds: Long, from: Float, to: Float) =
            VolumeShaper.Configuration.Builder()
                .setDuration(milliseconds)
                .setCurve(
                    floatArrayOf(0f, 0.23f, 0.68f, 1f),
                    floatArrayOf(
                        from,
                        from + (to - from) * 0.14f,
                        from + (to - from) * 0.78f,
                        to,
                    ),
                )
                .setInterpolatorType(VolumeShaper.Configuration.INTERPOLATOR_TYPE_CUBIC_MONOTONIC)
                .build()
    }

    private companion object {
        const val ACOUSTIC_TAIL_MS = 180L
        const val INTERRUPT_FADE_MS = 128L
        const val MIXER_TAIL_MS = 24L
    }
}
