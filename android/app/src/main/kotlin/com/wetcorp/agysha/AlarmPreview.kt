package com.wetcorp.agysha

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Short, in-app alarm previews. No global audio mode, routing or stream
 * volume writes; the playback attributes select Android's alarm volume.
 */
internal class AlarmPreview(context: Context, messenger: BinaryMessenger) {
    private val app = context.applicationContext
    private val channel = MethodChannel(messenger, "com.wetcorp.agysha/alarm_preview")
    private val audio = app.getSystemService(AudioManager::class.java)
    private val handler = Handler(Looper.getMainLooper())
    private var active: Playback? = null

    private class Playback(
        val owner: String,
        val player: MediaPlayer,
        var result: MethodChannel.Result?,
        var volume: Float,
        var focus: AudioFocusRequest? = null,
    )

    init {
        channel.setMethodCallHandler { call, result ->
            val owner = call.argument<String>("owner")
            if (owner.isNullOrEmpty()) {
                result.error("invalid_owner", "Alarm preview owner is missing.", null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "play" -> play(
                    owner,
                    call.argument<String>("asset"),
                    call.argument<String>("path"),
                    call.argument<Boolean>("loop") == true,
                    volume(call.argument<Number>("volume")),
                    result,
                )
                "stop" -> {
                    active?.takeIf { it.owner == owner }?.let { finish(it) }
                    result.success(null)
                }
                "setVolume" -> {
                    active?.takeIf { it.owner == owner }?.let {
                        it.volume = volume(call.argument<Number>("volume"))
                        runCatching { it.player.setVolume(it.volume, it.volume) }
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun play(
        owner: String,
        asset: String?,
        path: String?,
        loop: Boolean,
        volume: Float,
        result: MethodChannel.Result,
    ) {
        active?.let { finish(it) }
        val sound = when (asset) {
            "sounds/default.wav" -> "alarm_default"
            "sounds/gentle.wav" -> "gentle"
            "sounds/classic.wav" -> "classic"
            "sounds/digital.wav" -> "digital"
            "sounds/nature.wav" -> "nature"
            else -> null
        }
        if (sound == null && path.isNullOrEmpty()) {
            result.error("invalid_source", "Unsupported alarm preview sound.", null)
            return
        }
        val preview = Playback(owner, MediaPlayer(), result, volume)
        active = preview
        try {
            val attributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            val player = preview.player
            player.setAudioAttributes(attributes)
            if (sound != null) {
                player.setDataSource(app, Uri.parse("android.resource://${app.packageName}/raw/$sound"))
            } else {
                player.setDataSource(requireNotNull(path))
            }
            player.isLooping = loop
            player.setOnErrorListener { _, _, _ ->
                finish(preview, error = "Could not decode the alarm sound.")
                true
            }
            player.setOnCompletionListener { finish(preview, completed = true) }
            player.setOnPreparedListener {
                if (active !== preview) return@setOnPreparedListener
                try {
                    // Android devices supported by this application have
                    // AudioFocusRequest (API 26). Keep the request local to
                    // this preview instead of changing the activity's route.
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        val focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                            .setAudioAttributes(attributes)
                            .setOnAudioFocusChangeListener({ change ->
                                if (change == AudioManager.AUDIOFOCUS_LOSS ||
                                    change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT
                                ) {
                                    finish(preview, completed = true)
                                }
                            }, handler)
                            .build()
                        if (audio?.requestAudioFocus(focus) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
                            finish(preview, error = "Alarm audio focus was not available.")
                            return@setOnPreparedListener
                        }
                        preview.focus = focus
                    }
                    player.setVolume(preview.volume, preview.volume)
                    player.start()
                    if (loop) {
                        preview.result?.success(false)
                        preview.result = null
                    }
                } catch (_: Exception) {
                    finish(preview, error = "Could not start the alarm preview.")
                }
            }
            player.prepareAsync()
        } catch (_: Exception) {
            finish(preview, error = "Could not open the alarm preview sound.")
        }
    }

    private fun finish(preview: Playback, completed: Boolean = false, error: String? = null) {
        if (active !== preview) return
        active = null
        runCatching { preview.player.release() }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            preview.focus?.let { audio?.abandonAudioFocusRequest(it) }
        }
        preview.result?.let { result ->
            if (error == null) result.success(completed)
            else result.error("alarm_preview", error, null)
        }
        preview.result = null
    }

    fun close() {
        active?.let { finish(it) }
        channel.setMethodCallHandler(null)
    }

    private fun volume(value: Number?): Float = (value?.toFloat() ?: 1f).coerceIn(0f, 1f)
}
