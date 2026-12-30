package com.wetcorp.agysha

/** Route selection is scoped to one call. No audio or transcript is retained. */
internal class AdaDirectMic(brand: String, manufacturer: String) {
    // Realme may accept EXTRA_AUDIO_SOURCE yet never return a transcript.
    // Let the recognizer own the mic instead of competing with AudioRecord.
    val bypassPipe = brand.equals("realme", true) || manufacturer.equals("realme", true)
    var preferLocal = bypassPipe
        private set
    private var missingLocal = false
    private var empty = 0
    private var proven = false

    fun heard(local: Boolean) {
        preferLocal = local
        empty = 0
        proven = true
    }

    fun noWords(local: Boolean) {
        // Try the other provider after a silent first session. Don't
        // discard a working engine on a single pause in conversation.
        if (proven && ++empty < 2) return
        preferLocal = !local && !missingLocal
        proven = false
        empty = 0
    }

    fun localUnavailable() {
        missingLocal = true
        preferLocal = false
        proven = false
        empty = 0
    }

    fun reset() {
        preferLocal = bypassPipe
        missingLocal = false
        proven = false
        empty = 0
    }
}
