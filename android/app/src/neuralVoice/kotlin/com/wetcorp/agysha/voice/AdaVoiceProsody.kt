package com.wetcorp.agysha.voice

import java.util.Locale

/** Small phrase-level changes to the same female voice, not another speaker preset. */
internal enum class AdaVoiceProsody(
    val speed: Float,
    val pitchShift: Float,
    val pitchRange: Float,
    val pauseAfterMs: Int,
) {
    NEUTRAL(1.0f, 0.0f, 1.0f, 195),
    QUESTION(0.99f, 0.010f, 1.10f, 175),
    BRIGHT(1.015f, 0.010f, 1.12f, 165),
    GENTLE(0.98f, 0.0f, 1.04f, 225),
    PLAYFUL(1.01f, 0.010f, 1.12f, 170),
    REFLECTIVE(0.98f, 0.0f, 1.05f, 215),
    RELIEVED(0.99f, 0.0f, 1.05f, 215);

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

        fun forPhrase(text: String): AdaVoiceProsody {
            val phrase = text.trim()
                .trimStart('«', '„', '“', '"', '\'', '(', '[', '—', ' ')
                .trimEnd('»', '”', '“', '"', '\'', ')', ']', ' ')
                .lowercase(Locale.ROOT)
            if (reliefInterjection.containsMatchIn(phrase) || naturalRelief.containsMatchIn(phrase)) {
                return RELIEVED
            }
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
