package com.wetcorp.agysha.voice

import java.util.Locale

/** Small phrase-level changes to the same female voice, not another speaker preset. */
internal enum class AdaVoiceProsody(
    val speed: Float,
    val pitchShift: Float,
    val pitchRange: Float,
    val pauseAfterMs: Int,
) {
    // Женственный голос даёт сам пресет F (≈207 Гц). Любой заметный
    // pitch_shift в этой модели добавлял сипящий призвук, поэтому подъём
    // почти убран (+0.01…+0.025 лог-F0), диапазон спокойный. Мягкость и
    // тепло добавляет уже не сдвиг, а EQ в AdaNeuralTone.warmFeminine.
    NEUTRAL(0.975f, 0.018f, 1.04f, 210),
    QUESTION(0.97f, 0.025f, 1.08f, 190),
    BRIGHT(0.98f, 0.025f, 1.09f, 175),
    GENTLE(0.96f, 0.010f, 1.04f, 240),
    PLAYFUL(0.98f, 0.025f, 1.09f, 180),
    REFLECTIVE(0.96f, 0.010f, 1.04f, 230),
    RELIEVED(0.97f, 0.010f, 1.04f, 230);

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
