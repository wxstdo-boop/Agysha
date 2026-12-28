package com.wetcorp.agysha

import android.content.Context
import android.media.AudioAttributes
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log

/** Finite pulses only. A preview never cancels a concurrent real alarm. */
internal object AlarmPulse {
    @Suppress("DEPRECATION")
    fun play(ctx: Context, preview: Boolean = false) {
        if (preview && AlarmForegroundService.ringing) return
        try {
            val motor = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                (ctx.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
            } else {
                ctx.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            }
            if (!motor.hasVibrator()) return
            val pattern = if (preview) longArrayOf(0, 420) else longArrayOf(0, 700, 300, 700, 300, 700)
            val audio = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                motor.vibrate(VibrationEffect.createWaveform(pattern, -1),
                    android.os.VibrationAttributes.Builder()
                        .setUsage(android.os.VibrationAttributes.USAGE_ALARM).build())
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                motor.vibrate(VibrationEffect.createWaveform(pattern, -1), audio)
            } else {
                motor.vibrate(pattern, -1, audio)
            }
        } catch (e: Exception) {
            Log.w("AlarmPulse", "Alarm vibration unavailable", e)
        }
    }
}
