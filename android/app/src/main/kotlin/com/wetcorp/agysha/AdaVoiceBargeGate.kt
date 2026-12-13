package com.wetcorp.agysha

/** Route/evidence policy kept independent of Android so it can be exercised on JVM. */
internal class AdaVoiceBargeGate {
    enum class Route { RECEIVER, HEADSET, SPEAKER, UNKNOWN }

    companion object {
        fun isolatedRoute(route: Route, aec: Boolean): Boolean =
            route == Route.HEADSET || (route == Route.RECEIVER && aec)

        fun confirmedIsolatedRoute(actual: Route, communication: Route, aec: Boolean): Boolean =
            actual == communication && isolatedRoute(actual, aec)

        // A scheduled reply is not necessarily audible. During actual output
        // feed PCM only over a positively confirmed isolated route. This also
        // lets the injected stream produce its *first* segmented result while
        // Ada greets; withholding the frames would make confirmation circular.
        fun canAdmitFrame(
            outputMayBeAudible: Boolean,
            inAcousticTail: Boolean,
            isolated: Boolean,
        ): Boolean = !inAcousticTail && (!outputMayBeAudible || isolated)

        // Admission alone never authorizes callbacks. In particular an OEM
        // recognizer may ignore EXTRA_AUDIO_SOURCE and emit its own partials.
        fun hasBargeEvidence(
            segmented: Boolean,
            isBarging: Boolean,
            mayCaptureNow: Boolean,
            voiceAgeMs: Long,
            final: Boolean,
        ): Boolean = segmented && (isBarging || mayCaptureNow) &&
            voiceAgeMs in 0..(if (isBarging && final) 2_000L else 850L)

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

        /**
         * A recent, confidently recognized novel phrase can yield without
         * waiting for silence or for a provider to emit a second partial.
         * Capture only calls this when the actual output route is isolated.
         */
        fun fastPhrase(
            candidate: String,
            spoken: String,
            confidence: Float?,
            uninterruptedVoiceMs: Long,
            voiceAgeMs: Long,
        ): Boolean = confidence != null && confidence in .90f..1f &&
            uninterruptedVoiceMs >= 240 && voiceAgeMs in 0..250 &&
            words(candidate).let { it.size >= 2 && it.sumOf(String::length) >= 8 } &&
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
            if (heard.size == 1) {
                val word = heard.single()
                return if (word in shortInterrupts) {
                    uninterruptedVoiceMs >= 160
                } else {
                    // “Нет” or “ладно” is a natural interruption too. Grant
                    // a single novel word only with strong independent evidence.
                    word.length >= 3 && uninterruptedVoiceMs >= 220 &&
                        confidence != null && confidence in .88f..1f
                }
            }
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
