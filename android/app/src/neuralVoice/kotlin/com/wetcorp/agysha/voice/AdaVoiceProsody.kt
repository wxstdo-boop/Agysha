package com.wetcorp.agysha.voice

import java.util.Locale

/** Small phrase-level changes to the same female voice, not another speaker preset. */
internal enum class AdaVoiceProsody(
    val speed: Float,
    val pitchShift: Float,
    val pitchRange: Float,
    val pauseAfterMs: Int,
) {
    NEUTRAL(1.0f, 0.0f, 1.04f, 185),
    QUESTION(0.99f, 0.018f, 1.22f, 170),
    BRIGHT(1.035f, 0.032f, 1.28f, 145),
    GENTLE(0.94f, -0.020f, 0.95f, 230),
    PLAYFUL(1.015f, 0.024f, 1.26f, 155),
    REFLECTIVE(0.96f, -0.008f, 1.07f, 215),
    RELIEVED(0.98f, -0.012f, 1.14f, 175);

    companion object {
        private val soft = Regex(
            """^(?:мне (?:очень )?жаль|мне правда жаль|сочувствую|понимаю, как (?:тяжело|больно)|""" +
                """прости|держись|не (?:торопись|спеши))(?:[\s,.:;!?…—]|$)""",
        )
        private val playful = Regex(
            """^(?:ха(?:[ -]ха)+|хе(?:[ -]хе)+|ой, ну ладно|ну и ну|да ладно)(?:[\s,.:;!?…—]|$)""",
        )
        private val reliefInterjection = Regex("""^(?:фух|уф)(?:[\s,.:;!?…—]|$)""")
        private val naturalRelief = Regex(
            """^наконец-то\s+(?:получилось|сработало|разобрались|всё получилось)(?:[\s,.:;!?…—]|$)""",
            RegexOption.IGNORE_CASE,
        )
        private val ending = Regex("""[!?]+$""")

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

        fun forPhrase(text: String): AdaVoiceProsody {
            val phrase = text.trim()
                .trimStart('«', '„', '“', '"', '\'', '(', '[', '—', ' ')
                .trimEnd('»', '”', '“', '"', '\'', ')', ']', ' ')
                .lowercase(Locale.ROOT)
            if (reliefInterjection.containsMatchIn(phrase)) return RELIEVED
            if (soft.containsMatchIn(phrase)) return GENTLE
            if (playful.containsMatchIn(phrase)) return PLAYFUL
            val tail = ending.find(phrase)?.value.orEmpty()
            return when {
                '?' in tail -> QUESTION
                '!' in tail -> BRIGHT
                phrase.endsWith('…') || phrase.endsWith("...") -> REFLECTIVE
                else -> NEUTRAL
            }
        }
    }
}
