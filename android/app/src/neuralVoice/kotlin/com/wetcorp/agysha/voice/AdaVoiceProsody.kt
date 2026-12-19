package com.wetcorp.agysha.voice

import java.util.Locale

/** Small phrase-level changes to the same female voice, not another speaker preset. */
internal enum class AdaVoiceProsody(
    val speed: Float,
    val pitchShift: Float,
    val pitchRange: Float,
    val pauseAfterMs: Int,
) {
    // Мягкий, чуть томный женский голос: темп спокойнее, тон чуть ниже
    // исходного пресета F (207 Гц) — прошлые подъёмы давали «писклявость».
    // Диапазон умеренно живой (не 1.0, но и не театральный), чтобы речь не
    // звучала роботом. Лёгкое дыхание и тепло даёт warmFeminine/addAir.
    NEUTRAL(0.94f, -0.025f, 1.06f, 245),
    QUESTION(0.935f, -0.020f, 1.10f, 225),
    BRIGHT(0.95f, -0.018f, 1.10f, 210),
    GENTLE(0.925f, -0.035f, 1.05f, 280),
    PLAYFUL(0.945f, -0.015f, 1.11f, 220),
    REFLECTIVE(0.925f, -0.035f, 1.05f, 270),
    RELIEVED(0.935f, -0.030f, 1.06f, 260);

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
