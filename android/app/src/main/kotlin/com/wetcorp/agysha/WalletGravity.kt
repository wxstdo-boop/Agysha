package com.wetcorp.agysha

import android.app.Activity
import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.view.Surface
import io.flutter.plugin.common.EventChannel

/** Local, screen-relative gravity. No polling when the card is not visible. */
internal class WalletGravity(private val activity: Activity) :
    EventChannel.StreamHandler, SensorEventListener {
    private val manager = activity.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private var sink: EventChannel.EventSink? = null
    private var visible = false
    private var active = false

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        visible(visible)
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        visible(visible)
    }

    fun visible(value: Boolean) {
        visible = value
        if (!visible || sink == null) {
            if (active) manager.unregisterListener(this)
            active = false
        } else if (!active) {
            val sensor = manager.getDefaultSensor(Sensor.TYPE_GRAVITY)
                ?: manager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) ?: return
            active = manager.registerListener(this, sensor, 40000)
        }
    }

    @Suppress("DEPRECATION")
    override fun onSensorChanged(event: SensorEvent) {
        if (!active) return
        val x = event.values[0].toDouble()
        val y = event.values[1].toDouble()
        val z = event.values[2].toDouble()
        val (horizontal, vertical) = when (activity.windowManager.defaultDisplay.rotation) {
            Surface.ROTATION_90 -> -y to x
            Surface.ROTATION_180 -> -x to -y
            Surface.ROTATION_270 -> y to -x
            else -> x to y
        }
        sink?.success(listOf(horizontal, vertical, z))
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
}
