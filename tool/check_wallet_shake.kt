package com.wetcorp.agysha

import kotlin.math.sin

fun main() {
    for (period in listOf(16L, 32L, 40L)) {
        for (axis in 0..2) {
            val detector = WalletShake()
            var t = 0L
            fun samples(ms: Long, motion: (Long) -> Float): Int {
                val start = t
                var count = 0
                while (t - start < ms) {
                    val a = floatArrayOf(0f, 0f, 9.81f)
                    a[axis] += motion(t - start)
                    if (detector.sample(t, a)) count++
                    t += period
                }
                return count
            }
            fun wave(ms: Long, strength: Float) = samples(ms) {
                strength * sin(it * Math.PI / 110).toFloat()
            }
            check(wave(900, 6f) == 0)
            check(samples(800) { if (it == 0L) 24f else 0f } == 0)
            check(wave(1500, 15f) == 1)
            check(wave(450, 0f) == 0)
            check(wave(550, 13f) == 1)
            detector.reset()
            check(wave(450, 0f) == 0)
            check(wave(500, 18f) == 1)
        }
    }
    println("Wallet shake checks passed")
}
