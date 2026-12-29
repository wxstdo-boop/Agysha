package com.wetcorp.agysha

import android.annotation.TargetApi
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log

/** Owns only the communication route requested by Ada during an active call. */
internal class AdaCallAudioRoute(private val audio: AudioManager) {
    private var active = false
    private var requestedDeviceId: Int? = null
    private var watchingDevices = false
    private val handler = Handler(Looper.getMainLooper())
    private val refresh = Runnable {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) updateCommunicationDevice()
    }
    private val devices = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(addedDevices: Array<AudioDeviceInfo>) = devicesChanged()
        override fun onAudioDevicesRemoved(removedDevices: Array<AudioDeviceInfo>) = devicesChanged()
    }
    private var previousLegacySpeaker: Boolean? = null

    @Suppress("DEPRECATION")
    fun begin(): Boolean {
        if (active) return true
        return try {
            // A real phone call or ringtone owns the mode. Anything else,
            // including a stuck communication mode from this app, must not
            // leave SpeechRecognizer deaf.
            val mode = audio.mode
            if (mode == AudioManager.MODE_IN_CALL || mode == AudioManager.MODE_RINGTONE) {
                return false
            }
            audio.mode = AudioManager.MODE_IN_COMMUNICATION
            active = true
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                audio.registerAudioDeviceCallback(devices, handler)
                watchingDevices = true
                devicesChanged()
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

    fun setCapturing(capturing: Boolean) {
        if (!active) return
        try {
            // SpeechRecognizer не слышит микрофон в MODE_IN_COMMUNICATION на
            // части прошивок: звонок навсегда остаётся на «Слушаю». Слушаем в
            // обычном режиме, голосовой режим возвращаем только на ответ Ады.
            audio.mode = if (capturing) {
                AudioManager.MODE_NORMAL
            } else {
                AudioManager.MODE_IN_COMMUNICATION
            }
            if (!capturing && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                updateCommunicationDevice()
            }
        } catch (e: RuntimeException) {
            Log.w(TAG, "Cannot switch Ada capture mode", e)
        }
    }

    private fun devicesChanged() {
        if (!active || Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        handler.removeCallbacks(refresh)
        refresh.run()
        // Some Bluetooth stacks announce a media device before its call
        // profile becomes selectable. Retry briefly, never poll for the call.
        for (delay in longArrayOf(120, 450, 1200)) handler.postDelayed(refresh, delay)
    }

    @TargetApi(Build.VERSION_CODES.S)
    private fun updateCommunicationDevice() {
        if (!active) return
        try {
            if (audio.mode != AudioManager.MODE_IN_COMMUNICATION) return
            val available = audio.availableCommunicationDevices.filter { it.isSink }
            val current = audio.communicationDevice
            if (current != null &&
                isHeadset(current.type) && available.any { it.id == current.id }
            ) return
            val next = available.firstOrNull { isHeadset(it.type) }
                ?: available.firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_EARPIECE }
                ?: return
            // The API acknowledges a request, not the physical route. If
            // the active route still differs, the scheduled bounded retries
            // must also work for the same requested ID (e.g. SCO wakes late).
            if (next.id != current?.id && audio.setCommunicationDevice(next)) {
                requestedDeviceId = next.id
            }
        } catch (e: RuntimeException) {
            // OEM routing failure must not disconnect the call, restart the
            // voice engine or bypass Android's available-device policy.
            Log.w(TAG, "Cannot update Ada call audio route", e)
        }
    }

    @Suppress("DEPRECATION")
    fun end() {
        if (!active) return
        val clearDevice = requestedDeviceId != null
        val restoreLegacySpeaker = previousLegacySpeaker
        active = false
        requestedDeviceId = null
        handler.removeCallbacks(refresh)
        if (watchingDevices) {
            watchingDevices = false
            runCatching { audio.unregisterAudioDeviceCallback(devices) }
                .onFailure { Log.w(TAG, "Cannot unregister Ada call device callback", it) }
        }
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

        private fun isHeadset(type: Int): Boolean = when (type) {
            AudioDeviceInfo.TYPE_WIRED_HEADSET,
            AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
            AudioDeviceInfo.TYPE_USB_HEADSET,
            AudioDeviceInfo.TYPE_USB_DEVICE,
            AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
            AudioDeviceInfo.TYPE_BLE_HEADSET,
            AudioDeviceInfo.TYPE_HEARING_AID -> true
            else -> false
        }

        /** Both pre-rendered voice A and the system TTS fallback use call volume. */
        fun speechAttributes(): AudioAttributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .build()
    }
}
