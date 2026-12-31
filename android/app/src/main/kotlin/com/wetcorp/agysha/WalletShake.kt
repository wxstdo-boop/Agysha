package com.wetcorp.agysha

import kotlin.math.sqrt

/** Detect alternating impulses, independently of screen orientation. Times in ms. */
internal class WalletShake {
    private val gravity = FloatArray(3)
    private var last = -1L
    private var first = -1L
    private var peak = -1L
    private var px = 0f
    private var py = 0f
    private var pz = 0f
    private var strongest = 0f
    private var triggered = -1L
    private var moving = -1L

    fun reset() {
        last = -1L
        triggered = -1L
        first = -1L
    }

    fun sample(t: Long, a: FloatArray): Boolean {
        val dt = t - last
        if (last < 0 || dt > 300 || dt < 0) {
            a.copyInto(gravity, endIndex = 3)
            first = -1L
            last = t
            if (dt < 0) triggered = -1L
            return false
        }
        if (dt == 0L) return false
        last = t
        val gain = dt / (165f + dt)
        for (i in 0..2) gravity[i] += (a[i] - gravity[i]) * gain
        val x = a[0] - gravity[0]
        val y = a[1] - gravity[1]
        val z = a[2] - gravity[2]
        val power = x*x + y*y + z*z
        if (power < 7f * 7f) return false
        // One toggle per burst. Quiet and cooldown are independent so another
        // intentional shake doesn't keep extending a long lockout.
        val quiet = t - moving
        moving = t
        if (triggered >= 0) {
            if (quiet < 235 || t - triggered < 570) return false
            triggered = -1L
        }
        if (first < 0 || t - peak > 290 || t - first > 520) {
            first = t
            strongest = power
        } else {
            strongest = maxOf(strongest, power)
            val previous = px*px + py*py + pz*pz
            if (t - peak < 45 || x*px + y*py + z*pz > -.35f * sqrt(power * previous)) return false
            if (peak != first && t - first >= 125 && strongest >= 9f * 9f) {
                triggered = t
                first = -1L
                return true
            }
        }
        px = x
        py = y
        pz = z
        peak = t
        return false
    }
}
