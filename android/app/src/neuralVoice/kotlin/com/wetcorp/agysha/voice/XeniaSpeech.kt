package com.wetcorp.agysha.voice

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import org.json.JSONObject
import java.io.File
import java.nio.LongBuffer

/** Russian front of Silero v5: numbers, the n-gram stress model, then symbol ids.
 * Homograph BERT is intentionally not shipped; the n-gram accentor covers ordinary words. */
internal class XeniaSpeech(
    private val ngrams: Map<String, Int>,
    private val exceptions: Map<String, IntArray>,
) {
    fun phrases(text: String): List<LongArray> {
        val clean = expandNumbers(expandAbbr(text.replace(Regex("\\s+"), " ").trim()))
        if (clean.isEmpty()) throw IllegalArgumentException("empty")
        val parts = if (clean.length <= 140) listOf(clean) else clean.split(Regex("(?<=[.!?…])\\s+"))
        val ids = parts.map { it.trim() }.filter { it.isNotEmpty() }.map { idsOf(it) }.filter { it.size > 2 }
        if (ids.isEmpty()) throw IllegalArgumentException("unspeakable")
        return ids
    }

    fun idsOf(sentence: String): LongArray {
        val stressed = stress(sentence)
        val ids = ArrayList<Long>(stressed.length + 2)
        ids.add(SOS)
        for (ch in stressed.lowercase().replace('—', '–')) {
            SYMBOLS[ch]?.let { ids.add(it) }
        }
        ids.add(EOS)
        return ids.toLongArray()
    }

    fun stress(sentence: String): String {
        val tokens = ArrayList<String>()
        val clean = ArrayList<String>()
        val mask = ArrayList<Boolean>()
        for (word in split(sentence)) {
            val parts = word.split('-')
            val cur: List<String>
            val predict: List<Boolean>
            if (parts.size == 1) {
                cur = parts
                predict = listOf(true)
            } else {
                cur = parts.dropLast(1).map { "$it-" } + parts.last()
                predict = List(parts.size - 1) { true } + (parts.last() != "то")
            }
            val letters = cur.map { NON_LETTER.replace(it.lowercase(), "") }
            tokens.addAll(cur)
            clean.addAll(letters)
            for (i in cur.indices) mask.add(letters[i].isNotEmpty() && predict[i])
        }
        if (tokens.isEmpty()) return sentence
        val (stressLogits, yoLogits) = predict(clean)
        val out = ArrayList<String>(tokens.size)
        for (i in tokens.indices) {
            var raw = tokens[i]
            val bare = clean[i]
            if (!mask[i]) {
                out.add(raw)
                continue
            }
            val lower = raw.lowercase()
            val haveStress = '+' in lower
            val haveYo = 'ё' in lower
            if (haveStress && haveYo) {
                out.add(raw)
                continue
            }
            if (!haveStress && haveYo) {
                if (lower.count { it in VOWELS } == 1) {
                    out.add(raw)
                    continue
                }
                val yoAt = lower.indices.filter { lower[it] == 'ё' }
                for ((shift, at) in yoAt.withIndex()) raw = insertAt(raw, at + shift, "+")
                out.add(raw)
                continue
            }
            val conversational = conversationStress[bare]
            if (!haveStress && conversational != null && lower == bare) {
                out.add(insertAt(raw, conversational, "+"))
                continue
            }
            val known = exceptions[bare]
            if (known != null) {
                out.add(applyException(raw, known[0], known[1], haveStress))
                continue
            }
            var stressOk = stressLogits[i][argmax(stressLogits[i])] > 0f
            val yoOk = yoLogits[i][argmax(yoLogits[i])] > 0f
            var stressIds = intArrayOf(argmax(stressLogits[i]))
            if (haveStress) {
                stressIds = lower.split('+').map { part -> part.count { it in VOWELS } }.toIntArray()
            }
            val vowels = lower.indices.filter { lower[it] in VOWELS }
            val yes = lower.indices.filter { lower[it] == 'е' }
            if (vowels.isEmpty()) {
                out.add(raw)
                continue
            }
            val stressPos = ArrayList<Int>(stressIds.size)
            for (id in stressIds) {
                if (id >= 0 && id < vowels.size) stressPos.add(vowels[id])
            }
            val yoClass = argmax(yoLogits[i])
            val yoAt = if (yoClass > 0 && yoClass - 1 < yes.size) yes[yoClass - 1] else -1
            if (yoAt >= 0 && yoAt in stressPos && yoOk && lower[yoAt] == 'е') {
                val letter = if (raw[yoAt].isLowerCase()) "ё" else "Ё"
                raw = raw.replaceRange(yoAt, yoAt + 1, letter)
            }
            var placed = stressPos
            if (vowels.size == 1) {
                placed = arrayListOf(vowels[0])
                stressOk = true
            }
            if (!haveStress && stressOk) {
                for (index in placed.indices) raw = insertAt(raw, placed[index] + index, "+")
            }
            out.add(raw)
        }
        return out.joinToString("")
    }

    private fun predict(words: List<String>): Pair<Array<FloatArray>, Array<FloatArray>> {
        val (index, offsets) = featurize(words)
        OnnxTensor.createTensor(env, LongBuffer.wrap(index), longArrayOf(index.size.toLong())).use { ind ->
            OnnxTensor.createTensor(env, LongBuffer.wrap(offsets), longArrayOf(offsets.size.toLong())).use { offs ->
                session.run(mapOf("ind" to ind, "offsets" to offs)).use { result ->
                    val stress = result.get("stress_logits").get().value as Array<FloatArray>
                    val yo = result.get("yo_logits").get().value as Array<FloatArray>
                    require(stress.size == words.size && yo.size == words.size)
                    return stress to yo
                }
            }
        }
    }

    private fun featurize(words: List<String>): Pair<LongArray, LongArray> {
        val ids = ArrayList<Long>(words.size * 8)
        val offsets = LongArray(words.size)
        var total = 0
        for (wi in words.indices) {
            val wrapped = "<${words[wi]}>"
            val start = ids.size
            for (n in 1..4) {
                if (wrapped.length < n) continue
                for (i in 0..wrapped.length - n) {
                    ngrams[wrapped.substring(i, i + n)]?.let { ids.add(it.toLong()) }
                }
            }
            if (ids.size == start) ids.add(UNK)
            offsets[wi] = total.toLong()
            total = ids.size
        }
        return ids.toLongArray() to offsets
    }

    private lateinit var env: OrtEnvironment
    private lateinit var session: OrtSession

    fun bind(environment: OrtEnvironment, ngram: OrtSession) {
        env = environment
        session = ngram
    }

    private fun applyException(raw: String, stressAt: Int, yoAt: Int, haveStress: Boolean): String {
        if (haveStress) {
            val marks = raw.indices.filter { raw[it] == '+' }
            var out = raw.replace("+", "")
            if (yoAt != -1 && yoAt + 1 in marks && yoAt < out.length) {
                val letter = if (out[yoAt].isLowerCase()) "ё" else "Ё"
                out = out.replaceRange(yoAt, yoAt + 1, letter)
            }
            var shifted = out
            for ((extra, at) in marks.withIndex()) shifted = insertAt(shifted, at + extra, "+")
            return shifted
        }
        var out = raw
        if (yoAt != -1 && yoAt < out.length) {
            val letter = if (out[yoAt].isLowerCase()) "ё" else "Ё"
            out = out.replaceRange(yoAt, yoAt + 1, letter)
        }
        return if (stressAt in out.indices) insertAt(out, stressAt, "+") else out
    }

    private fun insertAt(raw: String, at: Int, piece: String): String =
        if (at !in 0..raw.length) raw else raw.substring(0, at) + piece + raw.substring(at)

    companion object {
        private val conversationStress = listOf(
            "дел+а", "поболт+ать", "прив+ет", "р+ада", "сл+ышать", "теб+я",
            "поговор+ить", "сег+одня", "поболт+аем", "х+очешь", "расскаж+и",
            "поболт+али", "поговор+им", "расск+ажешь", "позвон+ишь",
            "прив+ычка", "прив+ычки", "зад+ача", "зад+ачи", "буд+ильник", "пров+ерка",
            "хорош+о", "прекр+асно", "спок+ойной", "н+очи", "д+оброе", "+утро", "в+ечер",
            "самоч+увствие", "сег+одняшний", "вчер+а", "з+автра", "немн+ого", "кон+ечно",
            "г+олос", "г+олосом", "г+олосе", "тих+онько", "сл+ышишь", "сл+ышно", "прод+олжим",
            "сл+ушаю", "настро+ение", "отл+ично", "спас+ибо", "дав+ай",
        ).associate { it.replace("+", "") to it.indexOf('+') }

        private const val UNK = 126521L
        private const val SOS = 2L
        private const val EOS = 1L
        private const val VOWELS = "аоуыэиеяёю"
        private val NON_LETTER = Regex("[^А-Яа-яёЁ]")
        private val SPLIT = Regex("([\\s.,!?;:<>=()/\\\\]+)")
        private val NUMBER = Regex("\\d+(?:[.,]\\d+)?")
        private val MINUS = Regex("(?<![\\d.,\\w])-(?=\\d)")
        private val SYMBOLS = mapOf(
            '_' to 0L, '~' to 1L, '|' to 2L, '!' to 3L, '+' to 4L, ',' to 5L, '-' to 6L,
            '.' to 7L, ':' to 8L, ';' to 9L, '?' to 10L, 'а' to 11L, 'б' to 12L, 'в' to 13L,
            'г' to 14L, 'д' to 15L, 'е' to 16L, 'ж' to 17L, 'з' to 18L, 'и' to 19L, 'й' to 20L,
            'к' to 21L, 'л' to 22L, 'м' to 23L, 'н' to 24L, 'о' to 25L, 'п' to 26L, 'р' to 27L,
            'с' to 28L, 'т' to 29L, 'у' to 30L, 'ф' to 31L, 'х' to 32L, 'ц' to 33L, 'ч' to 34L,
            'ш' to 35L, 'щ' to 36L, 'ъ' to 37L, 'ы' to 38L, 'ь' to 39L, 'э' to 40L, 'ю' to 41L,
            'я' to 42L, 'ё' to 43L, '–' to 44L, '…' to 45L, ' ' to 46L,
        )
        private val ABBR = listOf(
            "т.д." to "так далее", "т.е." to "то есть", "т.к." to "так как", "т.н." to "так называемый",
            "руб." to "рублей", "мин." to "минут", "сек." to "секунд", "кг." to "килограмм",
            "км." to "километров", "шт." to "штук",
        )
        private val ONES = arrayOf("", "один", "два", "три", "четыре", "пять", "шесть", "семь", "восемь", "девять")
        private val TEENS = arrayOf(
            "десять", "одиннадцать", "двенадцать", "тринадцать", "четырнадцать",
            "пятнадцать", "шестнадцать", "семнадцать", "восемнадцать", "девятнадцать",
        )
        private val TENS = arrayOf("", "", "двадцать", "тридцать", "сорок", "пятьдесят", "шестьдесят", "семьдесят", "восемьдесят", "девяносто")
        private val HUNDREDS = arrayOf("", "сто", "двести", "триста", "четыреста", "пятьсот", "шестьсот", "семьсот", "восемьсот", "девятьсот")
        private val DIGITS = arrayOf("ноль", "один", "два", "три", "четыре", "пять", "шесть", "семь", "восемь", "девять")

        fun load(ngramFile: File, exceptionFile: File): XeniaSpeech {
            val grams = HashMap<String, Int>(130_000)
            val gramJson = JSONObject(ngramFile.readText(Charsets.UTF_8))
            val gramKeys = gramJson.keys()
            while (gramKeys.hasNext()) {
                val key = gramKeys.next()
                grams[key] = gramJson.getInt(key)
            }
            val known = HashMap<String, IntArray>(20_000)
            val exceptionJson = JSONObject(exceptionFile.readText(Charsets.UTF_8))
            val exceptionKeys = exceptionJson.keys()
            while (exceptionKeys.hasNext()) {
                val key = exceptionKeys.next()
                val pair = exceptionJson.getJSONArray(key)
                known[key] = intArrayOf(pair.getInt(0), pair.getInt(1))
            }
            return XeniaSpeech(grams, known)
        }

        private fun expandAbbr(text: String): String {
            var out = text
            for ((from, to) in ABBR) out = out.replace(from, to, ignoreCase = true)
            return out
        }

        private fun expandNumbers(text: String): String =
            NUMBER.replace(MINUS.replace(text, "минус ")) { spellToken(it.value) }

        private fun spellToken(token: String): String {
            val value = token.replace(',', '.')
            if ('.' in value) {
                val bits = value.split('.', limit = 2)
                val whole = bits[0].toLongOrNull() ?: return token
                if (whole !in 0..999_999_999) return token
                val digits = ArrayList<String>()
                for (ch in bits.getOrElse(1) { "" }) {
                    if (ch.isDigit()) digits.add(DIGITS[ch - '0'])
                }
                val frac = digits.joinToString(" ")
                val words = spell(whole)
                return if (frac.isEmpty()) words else "$words целых $frac"
            }
            val whole = value.toLongOrNull() ?: return token
            return if (whole in 0..999_999_999) spell(whole) else token
        }

        private fun spell(n: Long): String {
            if (n == 0L) return "ноль"
            val millions = (n / 1_000_000).toInt()
            val thousands = ((n / 1_000) % 1_000).toInt()
            val rest = (n % 1_000).toInt()
            val parts = ArrayList<String>(8)
            if (millions > 0) {
                parts.add(chunk(millions, feminine = false))
                parts.add(plural(millions, "миллион", "миллиона", "миллионов"))
            }
            if (thousands > 0) {
                parts.add(chunk(thousands, feminine = true))
                parts.add(plural(thousands, "тысяча", "тысячи", "тысяч"))
            }
            if (rest > 0) parts.add(chunk(rest, feminine = false))
            return parts.joinToString(" ")
        }

        private fun chunk(n: Int, feminine: Boolean): String {
            val parts = ArrayList<String>(3)
            if (n >= 100) parts.add(HUNDREDS[n / 100])
            val rest = n % 100
            if (rest in 10..19) {
                parts.add(TEENS[rest - 10])
            } else {
                if (rest >= 20) parts.add(TENS[rest / 10])
                val one = rest % 10
                if (one > 0) {
                    parts.add(if (feminine && one == 1) "одна" else if (feminine && one == 2) "две" else ONES[one])
                }
            }
            return parts.joinToString(" ")
        }

        private fun plural(n: Int, one: String, few: String, many: String): String {
            val tail = n % 100
            val last = n % 10
            return when {
                tail in 11..14 -> many
                last == 1 -> one
                last in 2..4 -> few
                else -> many
            }
        }

        private fun split(sentence: String): List<String> {
            val out = ArrayList<String>()
            var at = 0
            for (match in SPLIT.findAll(sentence)) {
                if (match.range.first > at) out.add(sentence.substring(at, match.range.first))
                out.add(match.value)
                at = match.range.last + 1
            }
            if (at < sentence.length) out.add(sentence.substring(at))
            return out
        }

        private fun argmax(row: FloatArray): Int {
            var best = 0
            for (i in 1 until row.size) if (row[i] > row[best]) best = i
            return best
        }
    }
}
