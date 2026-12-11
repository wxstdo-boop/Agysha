package com.wetcorp.agysha

/** Route/evidence policy kept independent of Android so it can be exercised on JVM. */
internal class AdaVoiceBargeGate {
    enum class Route { RECEIVER, HEADSET, SPEAKER, UNKNOWN }

    companion object {
        fun isolatedRoute(route: Route, aec: Boolean): Boolean =
            route == Route.HEADSET || (route == Route.RECEIVER && aec)

        private val token = Regex("[\\p{L}\\p{N}]+")
        private val shortInterrupts = setOf(
            "стоп", "подожди", "погоди", "секунду", "stop", "wait", "attends",
        )

        private fun words(text: String): List<String> =
            token.findAll(text.lowercase().replace('ё', 'е')).map { it.value }.toList()

        fun plausible(
            candidate: String,
            spoken: String,
            confidence: Float?,
            uninterruptedVoiceMs: Long,
        ): Boolean {
            val heard = words(candidate)
            if (heard.isEmpty() || heard.size > 200 || uninterruptedVoiceMs < 120) {
                return false
            }
            if (confidence != null && confidence in 0f..1f && confidence < 0.58f) return false
            val counters = words(spoken)
            val echo = counters.toSet()
            // Reject a suffix, a reordered echo, and almost entirely repeated
            // punctuation-free speaker words. Novel short commands are allowed.
            if (heard.count { it in echo } * 5 >= heard.size * 4) return false
            if (heard.size == 1) return heard.single() in shortInterrupts &&
                uninterruptedVoiceMs >= 160
            return heard.joinToString("").length >= 5
        }
    }

    private var previousPartial: List<String> = emptyList()

    fun confirmPartial(text: String): Boolean {
        val next = words(text)
        val sharesStart = previousPartial.isNotEmpty() &&
            next.take(previousPartial.size) == previousPartial
        previousPartial = next
        // Single partial callbacks are often recognizer guesses; require the
        // next partial to preserve the same words before fading playback.
        return sharesStart && next.size >= 2
    }

    fun reset() {
        previousPartial = emptyList()
    }
}
