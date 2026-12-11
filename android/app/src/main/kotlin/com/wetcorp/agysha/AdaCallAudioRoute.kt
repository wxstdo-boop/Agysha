package com.wetcorp.agysha

import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import android.util.Log

/** Owns only the communication route requested by Ada during an active call. */
internal class AdaCallAudioRoute(private val audio: AudioManager) {
    private var active = false
    private var selectedEarpiece = false
    private var previousLegacySpeaker: Boolean? = null

    @Suppress("DEPRECATION")
    fun begin(): Boolean {
        if (active) return true
        return try {
            // Don't compete with telephony or another active communication app.
            if (audio.mode != AudioManager.MODE_NORMAL) return false
            audio.mode = AudioManager.MODE_IN_COMMUNICATION
            active = true
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val current = audio.communicationDevice?.type
                if (current == null || current == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER) {
                    val receiver = audio.availableCommunicationDevices.firstOrNull {
                        it.type == AudioDeviceInfo.TYPE_BUILTIN_EARPIECE
                    }
                    if (receiver != null) selectedEarpiece = audio.setCommunicationDevice(receiver)
                }
            } else if (
                !audio.isBluetoothScoOn &&
                !audio.isWiredHeadsetOn &&
                audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS).any {
                    it.type == AudioDeviceInfo.TYPE_BUILTIN_EARPIECE
                }
            ) {
                previousLegacySpeaker = audio.isSpeakerphoneOn
                audio.isSpeakerphoneOn = false
            }
            true
        } catch (e: RuntimeException) {
            Log.w(TAG, "Cannot select Ada call audio route", e)
            end()
            false
        }
    }

    @Suppress("DEPRECATION")
    fun end() {
        if (!active) return
        val clearDevice = selectedEarpiece
        val restoreLegacySpeaker = previousLegacySpeaker
        active = false
        selectedEarpiece = false
        previousLegacySpeaker = null
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                if (clearDevice) audio.clearCommunicationDevice()
            } else if (
                restoreLegacySpeaker != null && audio.mode == AudioManager.MODE_IN_COMMUNICATION
            ) {
                audio.isSpeakerphoneOn = restoreLegacySpeaker
            }
        } catch (e: RuntimeException) {
            Log.w(TAG, "Cannot clear Ada call device", e)
        } finally {
            // MODE_NORMAL relinquishes this client's mode request.
            runCatching { audio.mode = AudioManager.MODE_NORMAL }
                .onFailure { Log.w(TAG, "Cannot release Ada call mode", it) }
        }
    }

    companion object {
        private const val TAG = "AgyshaAdaAudio"

        /** Both pre-rendered voice A and the system TTS fallback use call volume. */
        fun speechAttributes(): AudioAttributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .build()
    }
}
