package com.wetcorp.agysha.voice

import java.util.Locale

/** Small phrase-level changes to the same female voice, not another speaker preset. */
internal enum class AdaVoiceProsody(
    val speed: Float,
    val pitchShift: Float,
    val pitchRange: Float,
    val pauseAfterMs: Int,
) {
    // Женственный голос даёт сам пресет F; сильный pitch_shift добавлял
    // «хрипоту» и писклявость. Держим умеренный подъём +0.04…+0.055 лог-F0
    // (≈ +0.7…+0.95 полутона, медиана ~220 Гц) и спокойный диапазон.
    NEUTRAL(0.98f, 0.045f, 1.07f, 205),
    QUESTION(0.975f, 0.055f, 1.13f, 185),
    BRIGHT(0.99f, 0.055f, 1.14f, 170),
    GENTLE(0.965f, 0.040f, 1.08f, 235),
    PLAYFUL(0.99f, 0.055f, 1.14f, 175),
    REFLECTIVE(0.965f, 0.040f, 1.08f, 225),
    RELIEVED(0.975f, 0.040f, 1.08f, 225);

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
