package com.wetcorp.agysha

import android.annotation.SuppressLint
import android.annotation.TargetApi
import android.content.Context
import android.content.Intent
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.Process
import android.os.SystemClock
import android.speech.RecognitionListener
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import java.util.concurrent.TimeUnit

/**
 * One user-started on-device session fed by an app-owned PCM microphone.
 * No recording files, global stream muting, or new remote speech provider.
 * OEMs need not honor segmented/audio-source extras; unsupported sessions
 * close the microphone and report a terminal event to the existing fallback.
 */
@TargetApi(33)
internal class AdaContinuousRecognizer(
    private val context: Context,
    private val send: (type: String, text: String, level: Float) -> Unit,
    private val lost: (confirmedSessionMayRecover: Boolean) -> Unit,
    private val actualPlaybackDevice: () -> Int?,
    private val outputMayBeAudible: () -> Boolean,
    private val inAcousticTail: (Long) -> Boolean,
) {
    private val main = Handler(Looper.getMainLooper())
    private val audio = context.getSystemService(AudioManager::class.java)
    private var recognizer: SpeechRecognizer? = null
    private var capture: Capture? = null
    private var serial = 0
    private var ready = false
    private var starting = false
    private var languageTag = ""
    private var pipeSerial = 0
    private var streamReady = false
    private var boundAt = 0L
    private var emptyEnds = 0
    private var barging = false
    private var bargeExpiry: Runnable? = null
    private val bargeGate = AdaVoiceBargeGate()
    @Volatile private var segmented = false
    @Volatile private var playback = false
    private var spokenText = ""
    private var preparedText = ""
    private var lastSegmentAt = 0L
    private var lastSegment = ""
    // A provider can report ready, then never consume the injected stream.
    // Bound even the all-zero case, where no voice endpoint can ever arm.
    private val noTranscript = Runnable {
        if (ready && !playback && !barging && !awaitingEndpoint && !heardVoice) {
            fail(serial, mayRecover = false)
        }
    }
    private fun awaitTranscript() {
        main.removeCallbacks(noTranscript)
        // After a confirmed segment, long pauses are normal. The voice
        // endpoint still guards later phrases without interrupting silence.
        if (!playback && ready && lastSegmentAt == 0L) {
            main.postDelayed(noTranscript, 14_000L)
        }
    }

    private var heardVoice = false
    private var voiceSince = 0L
    private var endpointArmed = false
    private var awaitingEndpoint = false
    private var endpointAttempt = 0
    private val endpointAfterVoice = Runnable { endpointUtterance() }
    private val endpointGaveUp = Runnable {
        if (!awaitingEndpoint) return@Runnable
        awaitingEndpoint = false
        fail(endpointAttempt, mayRecover = false)
    }

    fun start(language: String): Boolean {
        if (starting || capture != null) {
            if (ready) send("ready", "", -1f)
            return true
        }
        if (!SpeechRecognizer.isOnDeviceRecognitionAvailable(context)) return false
        languageTag = language
        val attempt = ++serial
        starting = true
        try {
            val engine = SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
            recognizer = engine
            val intent = recognitionIntent(language)
            main.postDelayed({
                if (serial == attempt && !ready) fail(attempt)
            }, 4_000)
            engine.checkRecognitionSupport(
                intent,
                context.mainExecutor,
                object : RecognitionSupportCallback {
                    override fun onSupportResult(support: RecognitionSupport) {
                        if (serial != attempt) return
                        val installed = support.installedOnDeviceLanguages
                        val normalized = language.replace('_', '-')
                        // A bare installed language tag may cover its region.
                        val matches = installed.any { tag ->
                            val current = tag.replace('_', '-')
                            current.equals(normalized, ignoreCase = true) ||
                                current.equals(normalized.substringBefore('-'), ignoreCase = true)
                        }
                        if (!matches) {
                            fail(attempt)
                            return
                        }
                        openCapture(engine, intent, attempt)
                    }

                    override fun onError(error: Int) {
                        if (serial != attempt || !starting) return
                        // Some installed on-device engines implement capture
                        // but not the support query. Probe the same local-only
                        // engine; segmentation still needs actual callbacks.
                        if (error == SpeechRecognizer.ERROR_CANNOT_CHECK_SUPPORT) {
                            openCapture(engine, intent, attempt)
                        } else {
                            fail(attempt)
                        }
                    }
                },
            )
            return true
        } catch (_: RuntimeException) {
            stop()
            return false
        }
    }

    fun setPlayback(active: Boolean, text: String) {
        if (active && !playback) {
            if (!awaitingEndpoint) {
                heardVoice = false
                disarmEndpoint()
            }
            spokenText = ""
            capture?.resetEvidence()
            bargeGate.reset()
        }
        preparedText = if (active) text else ""
        if (!active && playback && !barging) capture?.maskTail()
        playback = active
        awaitTranscript()
    }

    /** Called on the callback thread before a local or direct utterance can play. */
    fun beforeAudible() {
        if (!playback || preparedText.isBlank()) return
        // Future TTS words are not echo. Keep the guard against text from
        // actual output, including previous audible chunks of the same turn.
        spokenText = (spokenText + " " + preparedText).takeLast(900)
        preparedText = ""
    }

    fun stop() {
        main.removeCallbacks(noTranscript)
        serial++
        pipeSerial++
        emptyEnds = 0
        starting = false
        ready = false
        segmented = false
        endBarge()
        disarmEndpoint()
        heardVoice = false
        awaitingEndpoint = false
        playback = false
        spokenText = ""
        preparedText = ""
        lastSegmentAt = 0L
        lastSegment = ""
        val engine = recognizer
        recognizer = null
        val oldCapture = capture
        capture = null
        oldCapture?.close()
        runCatching { engine?.cancel() }
        runCatching { engine?.destroy() }
    }

    @SuppressLint("MissingPermission") // MainActivity grants RECORD_AUDIO before start.
    private fun openCapture(engine: SpeechRecognizer, intent: Intent, attempt: Int) {
        val created = runCatching {
            Capture(
                mayCapture = ::canAdmitFrame,
                playing = { playback || outputMayBeAudible() },
                level = { value, voice ->
                    main.post {
                        if (serial != attempt || !ready || playback) return@post
                        send("level", "", value)
                        // On-device sessions often never emit a final while the
                        // pipe stays open. After the caller goes quiet, ask for
                        // the result. Give segmented engines more time to
                        // produce their own result before sending EOF.
                        if (barging) {
                            heardVoice = false
                            disarmEndpoint()
                            return@post
                        }
                        if (awaitingEndpoint) return@post
                        if (voice) {
                            val now = SystemClock.elapsedRealtime()
                            if (!heardVoice) voiceSince = now
                            heardVoice = true
                            disarmEndpoint()
                            // Sustained background noise must not keep an
                            // unresponsive provider open indefinitely.
                            if (now - voiceSince >= 12_000) {
                                endpointAttempt = attempt
                                endpointUtterance()
                            }
                        } else if (heardVoice && !endpointArmed) {
                            endpointArmed = true
                            endpointAttempt = attempt
                            main.postDelayed(endpointAfterVoice, if (segmented) 2_000L else 720L)
                        }
                    }
                },
                failed = { main.post { fail(attempt, mayRecover = true) } },
            )
        }.getOrNull()
        if (created == null) {
            fail(attempt)
            return
        }
        capture = created
        starting = false
        bind(engine, intent, attempt, created, first = true)
    }

    private fun bind(engine: SpeechRecognizer, intent: Intent, attempt: Int, created: Capture, first: Boolean) {
        try {
            val stream = ++pipeSerial
            if (!first) {
                main.postDelayed({
                    if (serial == attempt && stream == pipeSerial && !streamReady) fail(attempt)
                }, 4_000)
            }
            streamReady = false
            boundAt = SystemClock.elapsedRealtime()
            intent.putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, created.source)
            intent.putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, 1)
            intent.putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
            intent.putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, SAMPLE_RATE)
            intent.putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION, RecognizerIntent.EXTRA_AUDIO_SOURCE)
            engine.setRecognitionListener(listener(attempt, stream))
            engine.startListening(intent)
            if (first) created.start()
        } catch (_: RuntimeException) {
            fail(attempt)
        }
    }

    // Speech providers can finish the pipe on quiet even in segmented mode.
    // Replace just the engine and pipe, never the active AudioRecord.
    private fun renew(attempt: Int, stream: Int, recognized: Boolean) {
        if (serial != attempt || stream != pipeSerial) return
        if (!ready || (!recognized && SystemClock.elapsedRealtime() - boundAt < 1200) ||
            (!recognized && (heardVoice || awaitingEndpoint) && ++emptyEnds >= 2)) {
            fail(attempt)
            return
        }
        if (recognized) emptyEnds = 0
        disarmEndpoint()
        heardVoice = false
        awaitingEndpoint = false
        val current = capture ?: return
        val next = ++pipeSerial
        val old = recognizer
        recognizer = null
        runCatching { old?.destroy() }
        main.post {
            if (attempt != serial || next != pipeSerial) return@post
            try {
                current.replacePipe()
                val engine = SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
                recognizer = engine
                bind(engine, recognitionIntent(languageTag), attempt, current, first = false)
            } catch (_: Exception) {
                fail(attempt)
            }
        }
    }

    private fun listener(attempt: Int, stream: Int) = object : RecognitionListener {
        override fun onReadyForSpeech(params: Bundle?) {
            if (serial != attempt || stream != pipeSerial) return
            markReady()
        }

        override fun onSegmentResults(results: Bundle) {
            if (serial != attempt || stream != pipeSerial) return
            if (text(results).isBlank()) return
            awaitingEndpoint = false
            heardVoice = false
            emptyEnds = 0
            disarmEndpoint()
            markReady()
            if (!segmented) {
                segmented = true
                send("continuousReady", "", -1f)
            }
            acceptResults(results, final = true)
        }

        override fun onPartialResults(results: Bundle?) {
            if (serial != attempt || stream != pipeSerial) return
            markReady()
            if (heardVoice && text(results).isNotBlank()) {
                voiceSince = SystemClock.elapsedRealtime()
            }
            acceptResults(results, final = false)
        }

        override fun onResults(results: Bundle?) {
            if (serial != attempt || stream != pipeSerial) return
            disarmEndpoint()
            if (segmented) {
                // Some providers terminate after having confirmed segmentation.
                // Keep that terminal overlap under the same evidence/echo gate.
                if (barging || playback || text(results) != lastSegment) {
                    acceptResults(results, final = true)
                }
                renew(attempt, stream, text(results).isNotBlank())
                return
            }
            // Without a prior segment this OEM did not confirm segmented mode.
            // Keep the legitimate turn and renew the pipe under the same echo gate.
            val text = text(results)
            if (!playback && text.isNotBlank() && text != lastSegment &&
                capture?.blocksLateEcho(SystemClock.elapsedRealtime()) == false
            ) {
                send("final", text, -1f)
            }
            renew(attempt, stream, text.isNotBlank())
        }

        override fun onEndOfSegmentedSession() = renew(attempt, stream, lastSegmentAt >= boundAt)
        override fun onError(error: Int) {
            if (serial != attempt || stream != pipeSerial) return
            if (error == SpeechRecognizer.ERROR_SPEECH_TIMEOUT || error == SpeechRecognizer.ERROR_NO_MATCH) {
                renew(attempt, stream, false)
                return
            }
            val transient = error == SpeechRecognizer.ERROR_AUDIO ||
                error == SpeechRecognizer.ERROR_SERVER ||
                error == SpeechRecognizer.ERROR_SERVER_DISCONNECTED ||
                error == SpeechRecognizer.ERROR_RECOGNIZER_BUSY
            fail(attempt, mayRecover = transient)
        }
        override fun onBeginningOfSpeech() {}
        override fun onEndOfSpeech() {}
        override fun onRmsChanged(rmsdB: Float) {}
        override fun onBufferReceived(buffer: ByteArray?) {}
        override fun onEvent(eventType: Int, params: Bundle?) {}
    }

    private fun markReady() {
        streamReady = true
        if (ready) return
        ready = true
        awaitTranscript()
        // Capture is connected, but the provider has not necessarily emitted
        // its first segment. Keep it through the greeting without declaring
        // actual overlap/segmentation safe.
        send("continuousCaptureReady", "", -1f)
        send("ready", "", -1f)
    }

    private fun disarmEndpoint() {
        endpointArmed = false
        main.removeCallbacks(endpointAfterVoice)
        main.removeCallbacks(endpointGaveUp)
    }

    /** Ask a stalled session for the utterance it has been holding. */
    private fun endpointUtterance() {
        endpointArmed = false
        if (serial != endpointAttempt || !ready || playback || barging || !heardVoice) {
            return
        }
        heardVoice = false
        awaitingEndpoint = true
        val engine = recognizer
        if (engine == null) {
            awaitingEndpoint = false
            fail(endpointAttempt, mayRecover = false)
            return
        }
        // For EXTRA_AUDIO_SOURCE, EOF is the end-of-input signal.
        if (runCatching { capture?.finishInput() }.isFailure) {
            awaitingEndpoint = false
            fail(endpointAttempt, mayRecover = false)
            return
        }
        main.postDelayed(endpointGaveUp, 1_600)
    }

    private fun fail(attempt: Int, mayRecover: Boolean = false) {
        if (serial != attempt) return
        val confirmedSessionMayRecover = segmented && mayRecover
        stop()
        lost(confirmedSessionMayRecover)
    }

    private fun acceptResults(results: Bundle?, final: Boolean) {
        val text = text(results)
        if (text.isBlank()) return
        val now = SystemClock.elapsedRealtime()
        val activeCapture = capture ?: return
        // A provider can ignore the injected source. No overlap event is
        // trusted unless our recorder actually supplied recent voiced frames.
        if (playback || barging) {
            // Terminal results may mirror the preceding segmented callback,
            // but an identical utterance in a later reply is a new turn.
            if (final && !barging && text == lastSegment && now - lastSegmentAt < 700L) return
            val voiceAge = activeCapture.lastAdmittedVoiceAt
                .takeIf { it > 0L }?.let { now - it } ?: -1L
            if (!AdaVoiceBargeGate.hasBargeEvidence(
                    segmented = segmented,
                    isBarging = barging,
                    mayCaptureNow = barging || canAdmitFrame(now) { activeCapture.echoCancellation },
                    voiceAgeMs = voiceAge,
                    final = final,
                )
            ) {
                if (!barging) bargeGate.reset()
                return
            }
            val confidence = results?.getFloatArray(SpeechRecognizer.CONFIDENCE_SCORES)?.firstOrNull()
            val voiced = activeCapture.recentVoiceMs
            val accepted = if (final) {
                AdaVoiceBargeGate.plausible(text, spokenText, confidence, voiced)
            } else {
                !barging && (AdaVoiceBargeGate.fastStop(text, spokenText, confidence, voiced, voiceAge) ||
                    AdaVoiceBargeGate.fastPhrase(text, spokenText, confidence, voiced, voiceAge) ||
                    bargeGate.confirmPartial(text, spokenText, confidence, voiced, now))
            }
            if (!accepted) return
            if (!barging) {
                barging = true
                armBargeExpiry()
                send("bargeStarted", "", -1f)
            }
            if (barging && final) {
                endBarge()
                lastSegment = text
                lastSegmentAt = now
                val nextTurn = if (AdaVoiceBargeGate.isExplicitStop(text)) "" else text
                send("bargeFinal", nextTurn, -1f)
            }
            return
        }
        // No late speaker echo after the protected acoustic tail. Normal
        // segments that contain fresh user audio pass without a barge gate.
        if (activeCapture.blocksLateEcho(now)) return
        main.removeCallbacks(noTranscript)
        if (!final) send("partial", text, -1f)
        if (final && !(text == lastSegment && now - lastSegmentAt < 700L)) {
            lastSegment = text
            lastSegmentAt = now
            send("final", text, -1f)
        }
    }

    private fun armBargeExpiry() {
        bargeExpiry?.let(main::removeCallbacks)
        val expiry = object : Runnable {
            override fun run() {
                if (bargeExpiry !== this || !barging) return
                val lastVoice = capture?.lastAdmittedVoiceAt ?: 0L
                val age = SystemClock.elapsedRealtime() - lastVoice
                if (age >= BARGE_FINAL_TIMEOUT_MS) {
                    // Providers may emit several partials but no final after
                    // a pause. Don't trap the next normal turn in barge mode.
                    endBarge()
                } else {
                    main.postDelayed(this, BARGE_FINAL_TIMEOUT_MS - age)
                }
            }
        }
        bargeExpiry = expiry
        main.postDelayed(expiry, BARGE_FINAL_TIMEOUT_MS)
    }

    private fun endBarge() {
        bargeExpiry?.let(main::removeCallbacks)
        bargeExpiry = null
        barging = false
        bargeGate.reset()
    }

    private fun text(results: Bundle?): String = results
        ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
        ?.firstOrNull()
        ?.trim().orEmpty()

    private fun canAdmitFrame(now: Long, aec: () -> Boolean): Boolean {
        val audible = outputMayBeAudible()
        return AdaVoiceBargeGate.canAdmitFrame(
            outputMayBeAudible = audible,
            inAcousticTail = inAcousticTail(now),
            isolated = audible && isEchoIsolated(aec()),
        )
    }

    private fun isEchoIsolated(aec: Boolean): Boolean {
        val manager = audio ?: return false
        if (manager.mode != AudioManager.MODE_IN_COMMUNICATION) return false
        // A wired/USB endpoint may be reported as a headset by the mixer
        // and as headphones by the communication manager. Both must still
        // independently confirm an isolated endpoint; never trust a request
        // for a headset when playback is really routed to the loudspeaker.
        return AdaVoiceBargeGate.confirmedIsolatedRoute(
            describeRoute(actualPlaybackDevice()),
            describeRoute(manager.communicationDevice?.type),
            aec,
        )
    }

    private fun describeRoute(type: Int?): AdaVoiceBargeGate.Route = when (type) {
        AudioDeviceInfo.TYPE_BUILTIN_EARPIECE -> AdaVoiceBargeGate.Route.RECEIVER
        AudioDeviceInfo.TYPE_WIRED_HEADSET,
        AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
        AudioDeviceInfo.TYPE_USB_HEADSET,
        AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
        AudioDeviceInfo.TYPE_BLE_HEADSET -> AdaVoiceBargeGate.Route.HEADSET
        AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> AdaVoiceBargeGate.Route.SPEAKER
        else -> AdaVoiceBargeGate.Route.UNKNOWN
    }

    private fun recognitionIntent(language: String) = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
        .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        .putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
        .putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, language)
        .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
        .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
        .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)

    @SuppressLint("MissingPermission")
    private class Capture(
        private val mayCapture: (Long, () -> Boolean) -> Boolean,
        private val playing: () -> Boolean,
        private val level: (Float, Boolean) -> Unit,
        private val failed: () -> Unit,
    ) {
        private var pipe = ParcelFileDescriptor.createPipe()
        val source: ParcelFileDescriptor get() = pipe[0]
        @Volatile private var sink = pipe[1]
        @Volatile private var inputEnded = false

        fun finishInput() {
            inputEnded = true
            sink.close()
        }

        fun replacePipe() {
            inputEnded = true
            runCatching { source.close() }
            runCatching { sink.close() }
            pipe = ParcelFileDescriptor.createPipe()
            sink = pipe[1]
            val flags = Os.fcntlInt(sink.fileDescriptor, OsConstants.F_GETFL, 0)
            Os.fcntlInt(sink.fileDescriptor, OsConstants.F_SETFL, flags or OsConstants.O_NONBLOCK)
            inputEnded = false
        }
        private val recorder: AudioRecord
        private val aec: AcousticEchoCanceler?
        val echoCancellation: Boolean
            get() = runCatching { aec?.enabled == true }.getOrDefault(false)
        @Volatile private var closed = false
        @Volatile var lastAdmittedVoiceAt = 0L
            private set
        @Volatile var recentVoiceMs = 0L
            private set
        @Volatile private var maskUntil = 0L
        private val hasEchoCancellation = { echoCancellation }
        private var inheritedVoiceMs = 0L
        @Volatile private var resetAudioEvidence = false

        init {
            var created: AudioRecord? = null
            try {
                val flags = Os.fcntlInt(sink.fileDescriptor, OsConstants.F_GETFL, 0)
                Os.fcntlInt(sink.fileDescriptor, OsConstants.F_SETFL, flags or OsConstants.O_NONBLOCK)
                val minimum = AudioRecord.getMinBufferSize(
                    SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
                )
                require(minimum > 0) { "Unsupported PCM microphone rate" }
                val record = AudioRecord(
                    MediaRecorder.AudioSource.VOICE_RECOGNITION,
                    SAMPLE_RATE,
                    AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT,
                    maxOf(minimum, FRAME_BYTES * 8),
                )
                created = record
                require(record.state == AudioRecord.STATE_INITIALIZED)
                recorder = record
                aec = runCatching {
                    if (AcousticEchoCanceler.isAvailable()) {
                        AcousticEchoCanceler.create(record.audioSessionId)?.also { it.enabled = true }
                    } else null
                }.getOrNull()
            } catch (problem: Exception) {
                runCatching { created?.release() }
                runCatching { source.close() }
                runCatching { sink.close() }
                throw problem
            }
        }

        fun start() {
            recorder.startRecording()
            check(recorder.recordingState == AudioRecord.RECORDSTATE_RECORDING)
            Thread(::pump, "Ada-call-PCM").apply { isDaemon = true }.start()
        }

        fun resetEvidence() {
            resetAudioEvidence = true
            lastAdmittedVoiceAt = 0
            recentVoiceMs = 0
        }

        fun maskTail() {
            maskUntil = SystemClock.elapsedRealtime() + 180L
            resetEvidence()
        }

        fun blocksLateEcho(now: Long): Boolean {
            val tail = maskUntil
            return tail > 0L && now < tail + 350L && lastAdmittedVoiceAt < tail
        }

        fun close() {
            closed = true
            runCatching { source.close() }
            runCatching { sink.close() }
            runCatching { recorder.stop() }
            runCatching { aec?.release() }
            runCatching { recorder.release() }
        }

        private fun pump() {
            runCatching { Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO) }
            val frames = ShortArray(FRAME_BYTES / 2)
            val pcm = ByteArray(FRAME_BYTES)
            val input = AdaMicInput()
            var lastLevel = 0L
            try {
                while (!closed) {
                    // Sample both sides of this PCM block. Do not admit a block
                    // that straddles the mixer opening or acoustic release.
                    val before = SystemClock.elapsedRealtime()
                    val allowedBeforeRead = before >= maskUntil && mayCapture(before, hasEchoCancellation)
                    val count = recorder.read(frames, 0, frames.size, AudioRecord.READ_BLOCKING)
                    if (count < 0) error("Microphone read failed: $count")
                    if (count == 0) continue
                    val now = SystemClock.elapsedRealtime()
                    if (resetAudioEvidence) {
                        resetAudioEvidence = false
                        inheritedVoiceMs = 0
                    }
                    val allowed = allowedBeforeRead && now >= maskUntil && mayCapture(now, hasEchoCancellation)
                    input.encode(frames, count, pcm, allowed, playing())
                    // Signal alone cannot trigger barge-in. It only supplies
                    // independent evidence for a new recognized non-echo phrase.
                    if (input.voice) {
                        inheritedVoiceMs = minOf(1200L, inheritedVoiceMs + count * 1000L / SAMPLE_RATE)
                        lastAdmittedVoiceAt = now
                        recentVoiceMs = inheritedVoiceMs
                    } else if (now - lastAdmittedVoiceAt > 160) {
                        inheritedVoiceMs = 0L
                    }
                    if (now - lastLevel >= 85) {
                        lastLevel = now
                        level(input.level, input.voice)
                    }
                    writeBounded(pcm, count * 2)
                }
            } catch (_: Exception) {
                if (!closed) failed()
            }
        }

        private fun writeBounded(pcm: ByteArray, length: Int) {
            val target = sink
            var offset = 0
            val until = SystemClock.elapsedRealtime() + TimeUnit.SECONDS.toMillis(2)
            while (offset < length && !closed && target === sink && !inputEnded) {
                try {
                    val written = Os.write(target.fileDescriptor, pcm, offset, length - offset)
                    if (written == 0) error("Closed PCM output")
                    offset += written
                } catch (e: ErrnoException) {
                    if (inputEnded || target !== sink) return
                    if (e.errno != OsConstants.EAGAIN && e.errno != OsConstants.EINTR) throw e
                    if (SystemClock.elapsedRealtime() >= until) error("Recognizer did not read PCM")
                    Thread.sleep(12)
                }
            }
        }
    }

    companion object {
        private const val BARGE_FINAL_TIMEOUT_MS = 2_000L
        private const val SAMPLE_RATE = 16_000
        private const val FRAME_BYTES = 640 // 20 ms, mono 16-bit
    }
}
