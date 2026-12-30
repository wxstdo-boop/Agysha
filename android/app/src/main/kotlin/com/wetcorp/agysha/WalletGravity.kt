package com.wetcorp.agysha

import android.app.Activity
import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.view.Surface
import io.flutter.plugin.common.EventChannel
import kotlin.math.atan2
import kotlin.math.sqrt

/** Screen-relative angles only. The reference pose lives for one subscription. */
internal class WalletGravity(private val activity: Activity) :
    EventChannel.StreamHandler, SensorEventListener {
    private val manager = activity.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private var sink: EventChannel.EventSink? = null
    private var foreground = false
    private var active = false
    private val quaternion = FloatArray(4)
    private var reference: FloatArray? = null
    private var rest: Pair<Double, Double>? = null
    private var lastRotation = 0L
    private var peakAt = 0L
    private var shakeAt = 0L
    private val baseline = FloatArray(3)
    private var lastSample = 0L
    private var peakX = 0f
    private var peakY = 0f
    private var peakZ = 0f
    private var reversals = 0

    // Two quick reversals, then a quiet interval. Never send raw samples.
    private fun shake(event: SensorEvent) {
        val t = event.timestamp / 1_000_000L
        // Remove gravity so a light horizontal shake works in portrait
        // and landscape. A slow tilt alone never produces three peaks.
        val elapsed = t - lastSample
        lastSample = t
        if (elapsed !in 1L..300L) {
            event.values.copyInto(baseline, endIndex = 3)
            peakAt = 0L
            return
        }
        val gain = elapsed / (200f + elapsed)
        for (i in 0..2) baseline[i] += (event.values[i] - baseline[i]) * gain
        val x = event.values[0] - baseline[0]
        val y = event.values[1] - baseline[1]
        val z = event.values[2] - baseline[2]
        val power = x*x + y*y + z*z
        if (power < 5.2f * 5.2f) return
        if (shakeAt != 0L && t - shakeAt < 1200L) {
            shakeAt = t
            return
        }
        val dt = t - peakAt
        if (peakAt == 0L || dt > 475L) {
            reversals = 0
        } else {
            val previous = peakX*peakX + peakY*peakY + peakZ*peakZ
            if (dt < 58L || x*peakX + y*peakY + z*peakZ > -0.3f * sqrt(power * previous)) return
            if (++reversals >= 2) {
                shakeAt = t
                peakAt = 0L
                sink?.success("shake")
                return
            }
        }
        peakX = x
        peakY = y
        peakZ = z
        peakAt = t
    }

    private var displayRotation = -1

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        visible(foreground)
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        visible(foreground)
    }

    private fun register(type: Int): Boolean {
        val sensor = manager.getDefaultSensor(type) ?: return false
        return manager.registerListener(this, sensor, 32000)
    }

    fun visible(value: Boolean) {
        foreground = value
        if (!foreground || sink == null) {
            if (active) manager.unregisterListener(this)
            active = false
            reference = null
            rest = null
            peakAt = 0L
            lastSample = 0L
            lastRotation = 0L
        } else if (!active) {
            // Some firmwares advertise a virtual sensor but emit no samples.
            val rotation = register(Sensor.TYPE_GAME_ROTATION_VECTOR) ||
                register(Sensor.TYPE_ROTATION_VECTOR)
            val fallback = register(Sensor.TYPE_ACCELEROMETER) || register(Sensor.TYPE_GRAVITY)
            active = rotation || fallback
        }
    }

    @Suppress("DEPRECATION")
    override fun onSensorChanged(event: SensorEvent) {
        if (!active) return
        if (event.sensor.type == Sensor.TYPE_ACCELEROMETER) shake(event)
        val rotation = activity.windowManager.defaultDisplay.rotation
        if (displayRotation != rotation) {
            displayRotation = rotation
            reference = null
            rest = null
        }
        val horizontal: Double
        val vertical: Double
        var roll = 0.0
        if (event.sensor.type == Sensor.TYPE_GAME_ROTATION_VECTOR ||
            event.sensor.type == Sensor.TYPE_ROTATION_VECTOR) {
            lastRotation = event.timestamp
            SensorManager.getQuaternionFromVector(quaternion, event.values)
            // Relative rotation in the device frame, independent of magnetic north.
            val (a, b, c, d) = reference ?: quaternion.copyOf().also { reference = it }
            val (w, x, y, z) = quaternion
            val sign = if (a*w + b*x + c*y + d*z < 0) -2.0 else 2.0
            vertical = sign * (a*x - b*w - c*z + d*y)
            horizontal = sign * (a*y + b*z - c*w - d*x)
            roll = sign * (a*z - b*y + c*x - d*w)
        } else {
            if (lastRotation != 0L && event.timestamp - lastRotation < 500_000_000L) return
            val x = event.values[0].toDouble()
            val y = event.values[1].toDouble()
            val z = event.values[2].toDouble()
            val g = sqrt(x*x + y*y + z*z)
            if (g !in 7.0..13.0) return
            val pose = x/g to atan2(z, sqrt(x*x + y*y))
            val origin = rest ?: pose.also { rest = it }
            horizontal = origin.first - pose.first
            vertical = pose.second - origin.second
        }
        val (h, v) = when (rotation) {
            Surface.ROTATION_90 -> vertical to -horizontal
            Surface.ROTATION_180 -> -horizontal to -vertical
            Surface.ROTATION_270 -> -vertical to horizontal
            else -> horizontal to vertical
        }
        sink?.success(listOf(h - roll * .64, v))
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
}
