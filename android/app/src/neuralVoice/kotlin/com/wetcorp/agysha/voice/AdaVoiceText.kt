package com.wetcorp.agysha.voice

import java.util.Locale

/** Conservative local normalizer: known durations, clocks and app vocabulary only. */
internal object AdaVoiceText {
    private val commonStress = buildMap {
        val markedNouns = listOf(
            "звон+ок", "звонк+а", "звонк+у", "звонк+ом", "звонк+е",
            "звонк+и", "звонк+ов", "звонк+ам", "звонк+ами", "звонк+ах",
        )
        markedNouns.forEach { put(it.replace("+", ""), it) }
        // The preposition can lose its lexical stress naturally in a phrase,
        // but the frontend must never choose the first vowel when marked.
        put("ввиду", "ввид+у")
        // The generic lexicon also contains colloquial «свекла́».
        for (ending in listOf("а", "ы", "е", "у", "ой", "ою", "ам", "ами", "ах")) {
            put("свекл" + ending, "свёкл" + ending)
        }
        listOf(
            "г+олос", "г+олосу", "г+олосом", "г+олосе", "голос+ов", "голос+ами",
            "позвон+им", "перезвон+им", "перев+оды", "кошельк+а",
            "поп+олнить", "поп+олнила", "пров+ерка", "прив+ычка", "напомин+ание",
            "понял+а", "начал+а", "принял+а", "занял+а", "облегч+ить",
            "включ+ишь", "включ+ит", "отключ+ишь", "отключ+ит",
            "крас+ивее", "крас+ивей", "уд+обнее", "быстр+ее",
            "удар+ение", "удар+ения", "д+икция", "фон+етика",
            "проговор+ить", "произн+осит", "произн+осишь", "прозвуч+ит",
        ).forEach { put(it.replace("+", ""), it) }
        val markedVerbEndings = listOf(
            "+ить", "+ю", "+ишь", "+ит", "+им", "+ите", "+ят",
            "+ил", "+ила", "+ило", "+или", "+и",
        )
        for (prefix in listOf("", "по", "пере")) {
            for (ending in markedVerbEndings) {
                val marked = prefix + "звон" + ending
                put(marked.replace("+", ""), marked)
            }
        }
    }

    /** App vocabulary with unambiguous stress; keep explicit user accents intact. */
    fun stressForWord(lowercaseWord: String): String? = commonStress[lowercaseWord]

    private val beginningNounContexts = setOf(
        "с", "от", "до", "после", "около", "для",
        "самого", "этого", "любого", "нового",
        "основные", "первые",
    )
    private val smallCounts = setOf("два", "три", "четыре")
    private val pluralHouseVerbs = setOf("разрушили", "снесли")
    private val sweatVerbs = setOf("пахнет", "пахло", "пропахла")
    private val widthNouns = setOf("проход", "коридор", "дверь", "дорога", "улица", "тропа", "дорожка")
    private val widthComparisons = setOf("соседнего", "соседней", "прежнего", "прежней")
    private val healthyNeuters = setOf("животное", "сердце", "тело", "существо")
    private val greetingContext = Regex(
        """^\s*[,!]\s*[«"—]?\s*(?:""" +
            """(?:ада|агуша|дружище|ребята|друзья)(?:\s*[,!]\s*как\s+(?:дела|ты)\s*\?|\s*(?:[.!?…]|$))|""" +
            """как\s+(?:дела|ты)\s*\?)""",
    )
    private val greetingClauseStart = Regex("""(?:^|[.!?…])\s*[«"—]?\s*$""")
    private val splitGreeting = Regex(
        """((?:^|[.!?…])\s*[«"—]?\s*)здорово(?=!\s+как\s+(?:дела|ты)\s*\?)""",
        RegexOption.IGNORE_CASE,
    )

    /** Keep an unambiguous salutation together when the parser sees two sentences. */
    fun markSplitGreetings(text: String): String = splitGreeting.replace(text) { match ->
        val original = match.value.substring(match.groupValues[1].length)
        match.groupValues[1] + original.substring(0, 4) + "+" + original.substring(4)
    }

    /** Spoken greeting is «здоро́во»; praise is «здо́рово». */
    fun stressZdorovo(before: CharSequence, after: CharSequence, previous: String?): String =
        if ((previous in healthyNeuters && after.trimStart().firstOrNull().let { it == null || it in ".!?,…" }) ||
            (greetingClauseStart.containsMatchIn(before) && greetingContext.containsMatchIn(after))
        ) "здор+ово" else "зд+орово"

    /** Only unambiguous local collocations; other homographs keep the lexicon default. */
    fun contextualStress(word: String, previous: String?, next: String?): String? = when (word) {
        "голоса" -> when {
            previous in setOf("слышны", "слышались", "звучат", "раздались", "разные", "ваши", "эти",
                "детские", "женские", "мужские", "знакомые", "слышу", "слышишь", "другие") ||
                next in setOf("звучат", "слышны", "раздались", "стихли", "людей", "детей", "птиц") -> "голос+а"
            previous in setOf("тембр", "громкость", "громкости", "тембра", "тон", "тона", "качество",
                "качества", "настройка", "настройки", "звучание", "звуки", "звука", "звук", "высота",
                "смена", "смены", "выбор", "моего", "твоего", "вашего", "своего", "без", "нет",
                "хрипота", "мягкость", "распознавание", "синтез", "запись", "два", "три", "четыре") -> "г+олоса"
            else -> null
        }
        "виду" -> if (previous == "в") "вид+у" else null
        // The feminine verb «начала́» is the default in replies, but not
        // after a preposition/adjective in «с (самого) нача́ла».
        "начала" -> if (previous in beginningNounContexts) "нач+ала" else null
        "жила" -> when (previous) {
            "я", "ты", "она", "кто" -> "жил+а"
            "медная", "алюминиевая", "кабельная" -> "ж+ила"
            else -> null
        }
        "пекла" -> when (previous) {
            "я", "ты", "она", "кто" -> "пекл+а"
            "из", "до" -> "п+екла"
            else -> null
        }
        "дорог" -> when (previous) {
            "мне", "тебе", "нам", "вам", "очень", "особенно" -> "д+орог"
            else -> null
        }
        "уже" -> if (previous in widthNouns && next in widthComparisons) "+уже" else null
        "часа" -> if (previous in smallCounts || previous == "полтора") "час+а" else null
        "дома" -> if (previous in pluralHouseVerbs && next == null) "дом+а" else null
        "потом" -> if (previous in sweatVerbs && next == null) "п+отом" else null
        "замок" -> when (previous) {
            "дверной", "навесной", "кодовый" -> "зам+ок"
            "средневековый", "королевский" -> "з+амок"
            else -> null
        }
        "плачу" -> when (next) {
            "картой", "наличными", "деньгами" -> "плач+у"
            "навзрыд" -> "пл+ачу"
            else -> null
        }
        "стоит" -> if (next in listOf("денег", "рублей", "евро")) "ст+оит" else null
        else -> null
    }

    private val spokenTerms = mapOf(
        "pin" to "п+ин",
        "wi-fi" to "вайф+ай",
        "wi‑fi" to "вайф+ай",
        "bluetooth" to "блют+уз",
        "3d" to "три-д+э",
        "apk" to "а-пэ-к+а",
        "realme" to "р+илми",
    )
    private val spokenTerm = Regex(
        """(?<![\p{L}\p{N}/._-])(?:PIN(?:[-‑]код(?:ами|ом|ов|ам|ах|а|у|е|ы)?)?|Wi[-‑]Fi|Bluetooth|3D|APK|Realme)(?![\p{L}\p{N}/_-])""",
        RegexOption.IGNORE_CASE,
    )

    // Chat decorations are visual only. Drop matched markers and ordinary
    // emoji, never unrecognized words, numbers, URLs, or mathematical signs.
    private val emphasis = Regex("""(?<![\p{L}\p{N}*])(\*\*|\*)([А-Яа-яЁё][^*\r\n]*?)\1(?![\p{L}\p{N}*])""")
    private val listMarker = Regex("""(?m)^[ \t]*[•*-][ \t]+(?=[А-Яа-яЁё*])""")
    private val pictograph = Regex(
        """[\x{1F300}-\x{1F6FF}\x{1F900}-\x{1FAFF}\u2600\u2639\u263A\u2665\u2728\u2764\u2B50](?:\uFE0F|[\x{1F3FB}-\x{1F3FF}])?""" +
            """(?:\u200D[\x{1F300}-\x{1F6FF}\x{1F900}-\x{1FAFF}\u2600\u2639\u263A\u2665\u2728\u2764\u2B50](?:\uFE0F|[\x{1F3FB}-\x{1F3FF}])?)*""",
    )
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

    private enum class DurationCase { NOMINATIVE, ACCUSATIVE, GENITIVE }

    private data class DurationUnit(
        val nominative: String,
        val paucal: String,
        val plural: String,
        val feminineAccusative: String? = null,
        val genitiveSingular: String = paucal,
    ) {
        fun agrees(value: Int, form: String, case: DurationCase): Boolean {
            val ending = if (value % 100 in 11..14) 0 else value % 10
            val wanted = when {
                ending == 1 && case == DurationCase.GENITIVE -> genitiveSingular
                ending == 1 && case == DurationCase.ACCUSATIVE ->
                    feminineAccusative ?: nominative
                ending == 1 -> nominative
                ending in 2..4 && case != DurationCase.GENITIVE -> paucal
                else -> plural
            }
            return form == wanted
        }
    }

    private val durationUnits = listOf(
        DurationUnit("секунда", "секунды", "секунд", "секунду"),
        DurationUnit("минута", "минуты", "минут", "минуту"),
        DurationUnit("неделя", "недели", "недель", "неделю"),
        DurationUnit("час", "часа", "часов"),
        DurationUnit("день", "дня", "дней"),
        DurationUnit("месяц", "месяца", "месяцев"),
    )
    private val unitForms = durationUnits.flatMap {
        listOfNotNull(it.nominative, it.paucal, it.plural, it.feminineAccusative)
    }.distinct().sortedByDescending { it.length }.joinToString("|")
    private val duration = Regex(
        """(?<![\p{L}\p{N}.,/:+−–-])([0-9]{1,2})[ \u00A0\u202F]+($unitForms)(?![\p{L}\p{N}]|[.-][0-9])""",
        RegexOption.IGNORE_CASE,
    )
    private val durationCases = listOf(
        DurationCase.GENITIVE to Regex(
            """(?<![\p{L}])(?:в течение|в пределах|после|до|около|больше|меньше|не более|не менее)[ \u00A0\u202F]+$""",
            RegexOption.IGNORE_CASE,
        ),
        DurationCase.ACCUSATIVE to Regex(
            """(?<![\p{L}])(?:через|за)[ \u00A0\u202F]+$""",
            RegexOption.IGNORE_CASE,
        ),
        DurationCase.NOMINATIVE to Regex(
            """(?<![\p{L}])(?:остал(?:ся|ась|ось|ись)|прош(?:ёл|ел|ла|ло|ли)|понадоб(?:ится|ятся)|потребу(?:ется|ются))[ \u00A0\u202F]+$""",
            RegexOption.IGNORE_CASE,
        ),
    )
    private val genitiveWords = listOf(
        "нуля", "одного", "двух", "трёх", "четырёх", "пяти", "шести", "семи", "восьми", "девяти",
        "десяти", "одиннадцати", "двенадцати", "тринадцати", "четырнадцати", "пятнадцати",
        "шестнадцати", "семнадцати", "восемнадцати", "девятнадцати",
    )
    private val genitiveTens = listOf("", "", "двадцати", "тридцати", "сорока", "пятидесяти")

    private fun durationNumber(value: Int, unit: DurationUnit, case: DurationCase): String {
        if (case == DurationCase.GENITIVE) {
            val final = value % 10
            val feminineOne = unit.feminineAccusative != null && final == 1
            if (value < 20) return if (value == 1 && feminineOne) "одной" else genitiveWords[value]
            val stem = genitiveTens[value / 10]
            return if (final == 0) stem
            else "$stem ${if (feminineOne) "одной" else genitiveWords[final]}"
        }

        if (unit.feminineAccusative == null || value in 11..19 || value % 10 !in 1..2) {
            return cardinal(value)
        }
        val tail = if (value % 10 == 2) "две"
        else if (case == DurationCase.ACCUSATIVE) "одну" else "одна"
        return if (value < 20) tail else "${tens[value / 10]} $tail"
    }

    private fun normalizeDurations(text: String): String = duration.replace(text) { match ->
        val number = match.groupValues[1]
        val value = number.toIntOrNull() ?: return@replace match.value
        if (value !in 0..59 || (number.length > 1 && number.startsWith('0'))) return@replace match.value
        val before = text.substring(0, match.range.first)
        val case = durationCases.firstOrNull { (_, marker) -> marker.containsMatchIn(before) }?.first
            ?: return@replace match.value
        val originalUnit = match.groupValues[2]
        val unit = durationUnits.firstOrNull {
            it.agrees(value, originalUnit.lowercase(Locale.ROOT), case)
        } ?: return@replace match.value
        "${durationNumber(value, unit, case)} $originalUnit"
    }

    // Only after the regular grammar (times, durations, dates) has failed.
    // Keep every digit in identifiers and leading zeroes, never read a URL.
    fun spokenNumbers(input: String): String? {
        if (input.length !in 1..1600 || "://" in input || '`' in input) return null
        val normalized = normalize(input)
        val expanded = Regex("[0-9]+").replace(normalized) { match ->
            val literal = match.value
            val n = literal.toIntOrNull()
            if (n != null && n in 0..59 && literal == n.toString()) cardinal(n)
            else literal.map { words[it - '0'] }.joinToString(" ")
        }.replace("№", " номер ").replace("%", " процентов ")
            .replace('−', '—').replace('–', '—').replace('‑', '-')
        return expanded.takeIf { it != normalized && it.length <= 1600 }
    }

    // Second pass for mixed-language replies. Preserve unknown acronyms by
    // spelling their letters; never give an unsupported symbol to the model.
    private val letters = "эй би си ди и эф джи эйч ай джей кей эл эм эн о пи кью ар эс ти ю ви дабл-ю икс уай зэд".split(" ")
    private val names = mapOf(
        "android" to "андро́ид", "telegram" to "телегра́м", "youtube" to "юту́б",
        "iphone" to "айфо́н", "google" to "гу́гл", "chatgpt" to "чат джи пи ти",
        "nft" to "эн эф ти", "ai" to "эй ай", "openai" to "о́пен эй ай",
        "github" to "гитха́б", "windows" to "ви́ндоус", "ok" to "оке́й",
    )
    fun spokenProse(input: String): String? {
        if (input.length !in 1..1600 || "://" in input || '`' in input) return null
        val expanded = spokenNumbers(input) ?: normalize(input)
        val words = Regex("[A-Za-z]+").replace(expanded) { token ->
            val lower = token.value.lowercase(Locale.ROOT)
            names[lower] ?: lower.map { letters[it - 'a'] }.joinToString(" ")
        }
        val clean = words.replace(Regex("""\+(?![АЕЁИОУЫЭЮЯаеёиоуыэюя])"""), " плюс ")
            .replace("=", " равно ").replace("×", " умножить на ").replace("/", " дробь ")
            .replace("₽", " рублей ").replace("&", " и ").replace("°", " градусов ")
            .replace(Regex("""[\[\]{}|•#_*~\u200B\uFE0F]"""), " ")
            .replace(Regex("""\s+"""), " ").trim()
        return clean.takeIf { it.isNotEmpty() && it.length <= 1600 && it != input }
    }

    fun normalize(input: String): String {
        // Bound scans before touching complex regexes; the caller will fall back safely.
        require(input.length in 1..1600)
        // Do not mistake literal symbols inside code for decoration.
        val decorated = if ('`' in input || "://" in input) input else {
            pictograph.replace(emphasis.replace(listMarker.replace(input, ""), "$2"), " ")
                .replace(Regex("[ \\t]+"), " ")
                .replace(Regex("[ \\t]+(?=[,.!?;:…])"), "")
                .trim()
        }
        val text = spokenTerm.replace(appName.replace(decorated, "Аг+уша")) {
            val term = it.value.lowercase(Locale.ROOT)
            if (term.startsWith("pin") && term.length > 3) "пин-к+од" + term.drop(7)
            else {
                val spoken = spokenTerms.getValue(term)
                if (term in setOf("apk", "realme") && it.value.first().isUpperCase()) {
                    spoken.replaceFirstChar { c -> c.uppercaseChar() }
                } else spoken
            }
        }
        val withClock = clock.replace(text) { match ->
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
        return normalizeDurations(withClock)
    }
}
