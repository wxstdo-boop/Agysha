package com.wetcorp.agysha.voice

import java.util.Locale

/** Conservative front-end normalizer: pronounce time and the app name; reject unknown constructs. */
internal object AdaVoiceText {
    private val appName = Regex("""(?<![\p{L}\p{N}])Agysha(?![\p{L}\p{N}])""", RegexOption.IGNORE_CASE)
    private val clock = Regex("""(?<![\p{L}\p{N}:])(\d{1,2}):([0-5]\d)(?![\p{L}\p{N}:])""")
    private val inflectedClockBefore = Regex("""((?<![\p{L}])(?:к|до|после|около|с|от)\s+)$""", RegexOption.IGNORE_CASE)
    private val clockUnitAfter = Regex("""^\s+(?:час\w*|минут\w*|секунд\w*)""", RegexOption.IGNORE_CASE)
    private val words = listOf(
        "ноль", "один", "два", "три", "четыре", "пять", "шесть", "семь", "восемь", "девять",
        "десять", "одиннадцать", "двенадцать", "тринадцать", "четырнадцать", "пятнадцать",
        "шестнадцать", "семнадцать", "восемнадцать", "девятнадцать",
    )
    private val tens = listOf("", "", "двадцать", "тридцать", "сорок", "пятьдесят")

    private fun cardinal(value: Int): String =
        if (value < 20) words[value]
        else if (value % 10 == 0) tens[value / 10]
        else "${tens[value / 10]} ${words[value % 10]}"

    fun normalize(input: String): String {
        // Bound scans before touching complex regexes; the caller will fall back safely.
        require(input.length in 1..1600)
        val text = appName.replace(input, "Аг+уша")
        return clock.replace(text) { match ->
            val hour = match.groupValues[1].toInt()
            val minute = match.groupValues[2].toInt()
            val before = text.substring(0, match.range.first)
            val after = text.substring(match.range.last + 1)
            if (hour !in 0..23 || inflectedClockBefore.containsMatchIn(before.lowercase(Locale.ROOT)) ||
                clockUnitAfter.containsMatchIn(after)
            ) {
                // Genitive/date/unit syntax requires full language normalization; do not corrupt it.
                return@replace match.value
            }
            val hourText = cardinal(hour)
            val unit = when {
                hour == 1 || hour == 21 -> "час"
                hour in 2..4 || hour in 22..23 -> "часа"
                else -> "часов"
            }
            when (minute) {
                0 -> "$hourText $unit"
                in 1..9 -> "$hourText ноль ${cardinal(minute)}"
                else -> "$hourText ${cardinal(minute)}"
            }
        }
    }
}
