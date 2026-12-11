package com.wetcorp.agysha.voice

import java.util.Locale

internal object AdaVoiceReaction {
    private val naturalRelief = Regex(
        """^наконец-то\s+(?:получилось|сработало|разобрались|всё получилось)(?:[\s,.:;!?…—]|$)""",
        RegexOption.IGNORE_CASE,
    )
    /**
     * A rare audible exhale ("фух"), voiced by the same model inside the first
     * spoken phrase; no sound assets, queued utterance, or stage-direction text.
     * Do not add a reaction to neutral responses, quotes or difficult moments.
     */
    fun withOpeningReaction(text: String): String =
        if (naturalRelief.containsMatchIn(text)) {
            "Фух, " + text.replaceFirstChar { it.lowercase(Locale.ROOT) }
        } else {
            text
        }
}
