package com.wetcorp.agysha

fun main() {
    val mic = AdaDirectMic("RealMe", "OPPO")
    check(mic.bypassPipe && mic.preferLocal)
    check(AdaDirectMic("other", "realme").bypassPipe)
    mic.noWords(local = true)
    check(!mic.preferLocal)
    mic.heard(local = false)
    mic.noWords(local = false)
    check(!mic.preferLocal)
    mic.noWords(local = false)
    check(mic.preferLocal)
    mic.localUnavailable()
    repeat(5) {
        mic.noWords(local = false)
        check(!mic.preferLocal)
    }
    mic.reset()
    check(mic.preferLocal)
    val fallback = AdaDirectMic("other", "other")
    check(!fallback.bypassPipe && !fallback.preferLocal)
    fallback.noWords(local = false)
    check(fallback.preferLocal)
    println("Direct microphone routing passed")
}
