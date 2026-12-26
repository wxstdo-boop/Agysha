package com.wetcorp.agysha.voice

import java.util.Locale

/** Small phrase-level changes to the same female voice, not another speaker preset. */
internal enum class AdaVoiceProsody(
    val speed: Float,
    val pitchShift: Float,
    val pitchRange: Float,
    val pauseAfterMs: Int,
) {
    // Голос пресета F уже женственный. Любой ненулевой pitch_shift (вверх
    // или вниз) добавлял модели сипящий «инопланетный» призвук, поэтому
    // высота не сдвигается вовсе; мягкость даёт только ровный темп и
    // умеренно живой диапазон интонации.
    NEUTRAL(0.97f, 0.0f, 1.00f, 220),
    QUESTION(0.965f, 0.0f, 1.015f, 200),
    BRIGHT(0.975f, 0.0f, 1.015f, 185),
    GENTLE(0.955f, 0.0f, 0.995f, 250),
    PLAYFUL(0.975f, 0.0f, 1.02f, 190),
    REFLECTIVE(0.955f, 0.0f, 0.995f, 240),
    RELIEVED(0.965f, 0.0f, 1.00f, 240);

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
