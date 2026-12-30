package com.wetcorp.agysha

fun main() {
    val input = AdaMicInput()
    val pcm = ByteArray(640)
    fun feed(amplitude: Int, allowed: Boolean = true, playback: Boolean = false) {
        val samples = ShortArray(320) { (if (it % 2 == 0) amplitude else -amplitude).toShort() }
        input.encode(samples, samples.size, pcm, allowed, playback)
    }
    fun first() = (pcm[0].toInt() and 255) or (pcm[1].toInt() shl 8)
    repeat(80) { feed(7); check(!input.voice) }
    feed(12000)
    check(!input.voice)
    repeat(15) { feed(7) }
    repeat(18) { feed(24) }
    check(input.voice && input.level >= .22f && first() in 280..336)
    println("Quiet input 24 -> ${first()}")
    feed(32000)
    check(first() == 32000)
    repeat(10) { feed(6) }
    check(!input.voice)
    feed(2000, allowed = false)
    check(!input.voice && pcm.all { it == 0.toByte() })
    repeat(20) { feed(24, playback = true) }
    check(first() == 24 && !input.voice)
    repeat(180) { feed(60) }
    check(!input.voice)
}
