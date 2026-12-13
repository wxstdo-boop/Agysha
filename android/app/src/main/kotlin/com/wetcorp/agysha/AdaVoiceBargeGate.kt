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

        private val explicitStopWords = setOf("стоп", "stop")
        fun isExplicitStop(text: String): Boolean =
            words(text).singleOrNull() in explicitStopWords

        fun fastStop(
            candidate: String,
            spoken: String,
            confidence: Float?,
            uninterruptedVoiceMs: Long,
            voiceAgeMs: Long,
        ): Boolean = isExplicitStop(candidate) &&
            confidence != null && confidence in .90f..1f &&
            uninterruptedVoiceMs >= 200 && voiceAgeMs in 0..250 &&
            plausible(candidate, spoken, confidence, uninterruptedVoiceMs)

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
    private var previousPartialAt: Long? = null

    fun confirmPartial(
        text: String,
        spoken: String,
        confidence: Float?,
        uninterruptedVoiceMs: Long,
        now: Long,
    ): Boolean {
        if (!plausible(text, spoken, confidence, uninterruptedVoiceMs)) {
            reset()
            return false
        }
        val next = words(text)
        val precedingAt = previousPartialAt
        val sharesStart = precedingAt != null && now - precedingAt in 0..550 &&
            previousPartial.isNotEmpty() && next.take(previousPartial.size) == previousPartial
        previousPartial = next
        previousPartialAt = now
        // A single ASR update can be a guess. Two close and independently
        // plausible updates may confirm an isolated “stop”; no need to wait
        // for the recognizer to finalize it after its silence timeout.
        return sharesStart
    }

    fun reset() {
        previousPartial = emptyList()
        previousPartialAt = null
    }
}
