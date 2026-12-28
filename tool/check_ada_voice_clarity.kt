package com.wetcorp.agysha.voice

import java.io.File
import kotlin.math.abs
import kotlin.math.sqrt

/** Host check with the same pinned local model and frontend used by Android. */
fun main(args: Array<String>) {
    require(args.size == 3) { "Pass model.onnx, stress.txt.xz and accent.onnx" }
    val nominal = floatArrayOf(0f, 0.125f, -0.75f, 1f, -1f)
    check(TinyVocaVoice.modelPcm16(nominal).contentEquals(shortArrayOf(0, 4096, -24575, 32767, -32767)))
    val over = TinyVocaVoice.modelPcm16(floatArrayOf(0f, 0.55f, 1.10f, 1.20f, -0.60f, -1.05f))
    check(over.contentEquals(shortArrayOf(0, 15018, 30036, 32767, -16383, -28671))) {
        "Over-range model peaks must keep unequal crests with a single scale: ${over.toList()}"
    }
    check(runCatching { TinyVocaVoice.modelPcm16(floatArrayOf(Float.NaN)) }.isFailure)
    check(runCatching { TinyVocaVoice.modelPcm16(floatArrayOf(Float.NEGATIVE_INFINITY)) }.isFailure)
    val rate = TinyVocaVoice.SAMPLE_RATE
    fun response(hz: Int): Double {
        val tone = ShortArray(rate / 4) {
            (12000 * kotlin.math.sin(2 * Math.PI * hz * it / rate)).toInt().toShort()
        }
        AdaNeuralTone.warmFeminine(tone, rate) { true }
        return sqrt(tone.drop(rate / 16).map { it.toDouble() * it }.average() * 2) / 12000
    }
    check(response(11600) < 0.001)
    check(response(9500) < 0.15)
    check(response(210) in 0.88..1.80)
    check(response(3100) in 0.70..1.12)
    check(response(1000) in 0.88..1.20)
    check(response(5900) in 0.35..0.98)
    check(response(7000) in 0.40..1.08)
    check(AdaVoiceProsody.entries.all { it.pitchShift == 0f && it.pitchRange in 0.98f..1.025f })
    // Whistle on a voiced vowel should soften without turning down the vowel.
    val mixed = ShortArray(rate / 2) {
        (9000 * kotlin.math.sin(2 * Math.PI * 220 * it / rate) +
            3000 * kotlin.math.sin(2 * Math.PI * 3200 * it / rate)).toInt().toShort()
    }
    AdaNeuralTone.warmFeminine(mixed, rate) { true }
    fun component(hz: Int): Double {
        var x = 0.0
        var y = 0.0
        for (i in rate / 4 until mixed.size) {
            val angle = 2 * Math.PI * hz * i / rate
            x += mixed[i] * kotlin.math.cos(angle)
            y += mixed[i] * kotlin.math.sin(angle)
        }
        return sqrt(x * x + y * y) * 8 / rate
    }
    check(component(220) in 7600.0..11200.0)
    check(component(3200) in 850.0..5200.0)
    val burst = ShortArray(rate / 2) {
        val hz = if (it in rate / 8 until rate / 4) 5900 else 210
        (12000 * kotlin.math.sin(2 * Math.PI * hz * it / rate)).toInt().toShort()
    }
    AdaNeuralTone.warmFeminine(burst, rate) { true }
    fun rmsAt(start: Int) = sqrt((start until start + rate / 20)
        .map { burst[it].toDouble() * burst[it] }.average())
    check(rmsAt(rate / 6) < 0.7 * rmsAt(rate / 20))
    check(rmsAt(rate * 4 / 10) / rmsAt(rate / 20) in 0.96..1.04)
    check(runCatching { AdaNeuralTone.warmFeminine(burst, rate) { false } }.isFailure)
    val decay = ShortArray(rate / 2) {
        val amplitude = if (it < rate / 4) 14000 else 1100
        (amplitude * kotlin.math.sin(2 * Math.PI * 210 * it / rate)).toInt().toShort()
    }
    AdaNeuralTone.warmFeminine(decay, rate) { true }
    fun meanTail(start: Int) = decay.slice(start until start + rate / 20)
        .map { abs(it.toInt()) }.average()
    check(meanTail(rate * 29 / 100) < 0.9 * meanTail(rate * 44 / 100))
    val steady = ShortArray(rate / 3) { 4_000 }
    steady[steady.size / 2] = 31_000
    AdaNeuralTone.raisePlaybackLevel(steady, rate) { true }
    // A one-sample crest must not halve the surrounding syllable over one
    // short pitch period, while preserving the original headroom ceiling.
    val riseLimit = (1 until steady.size).filter {
        it != steady.size / 2 && it != steady.size / 2 + 1
    }.maxOf { abs(steady[it] - steady[it - 1]) }
    check(riseLimit in 1..13) { "Fast makeup envelope around crest: $riseLimit" }
    check(steady.maxOf { abs(it.toInt()) } <= 30_800)
    check(steady.first() > 7_000 && steady.last() > 7_000)

    val gap = ShortArray(rate) { if (it in rate / 3..rate * 2 / 3) 120 else 4000 }
    AdaNeuralTone.raisePlaybackLevel(gap, rate) { true }
    check(gap.first() > 8400 && gap.last() > 8400)
    check(gap[rate / 2] in 1..110)

    // Even when a loud utterance needs no makeup, do not bypass the ceiling.
    val loud = ShortArray(rate / 3) { 18_000 }
    loud[loud.size / 2] = 32_500
    AdaNeuralTone.raisePlaybackLevel(loud, rate) { true }
    check(loud.maxOf { abs(it.toInt()) } <= 30_800)
    check(loud.first() >= 17_750 && loud.last() >= 17_750)

    TinyVocaRussian.open(File(args[1]), File(args[2])).use { phones ->
        fun verifyStress(input: String, marked: String) {
            val actual = phones.tokenize(input)
            val expected = phones.tokenize(marked)
            check(actual.tokens.contentEquals(expected.tokens) && actual.stress.contentEquals(expected.stress)) {
                "Wrong stress in: $input"
            }
        }
        verifyStress("Ты мне очень дорог.", "Ты мне очень д+орог.")
        verifyStress("У меня было много дорог.", "У меня было много дор+ог.")
        verifyStress("Этот коридор уже соседнего.", "Этот коридор +уже соседнего.")
        verifyStress("Мне уже лучше.", "Мне уж+е лучше.")
        verifyStress("Здорово, Ада!", "Здор+ово, Ада!")
        verifyStress("Здорово, дружище!", "Здор+ово, дружище!")
        verifyStress("Здорово, как дела?", "Здор+ово, как дела?")
        verifyStress("Здорово!", "Зд+орово!")
        verifyStress("Здорово, как ты это сделала!", "Зд+орово, как ты это сделала!")
        verifyStress("Здорово, Ада, что ты позвонила!", "Зд+орово, Ада, что ты позвонила!")
        verifyStress("Это здорово!", "Это зд+орово!")
        verifyStress("Как здорово получилось!", "Как зд+орово получилось!")
        verifyStress("Животное здорово.", "Животное здор+ово.")
        verifyStress("Врач сказал, что сердце здорово.", "Врач сказал, что сердце здор+ово.")
        verifyStress("Здоро́во!", "Здор+ово!")
        verifyStress("Здо́рово, Ада!", "Зд+орово, Ада!")
        verifyStress("Животное здорово прыгнуло.", "Животное зд+орово прыгнуло.")
        val beforeGreetingPause = phones.plan("Здорово! Как дела?").first()
        val explicitlyStressedGreeting = phones.tokenize("Здор+ово!")
        check(beforeGreetingPause.tokens.contentEquals(explicitlyStressedGreeting.tokens))
        check(beforeGreetingPause.stress.contentEquals(explicitlyStressedGreeting.stress))
        verifyStress("Я поняла.", "Я понял+а.")
        verifyStress("Тембр голоса.", "Тембр г+олоса.")
        verifyStress("Слышны голоса.", "Слышны голос+а.")
        verifyStress("Изменить громкость голоса.", "Изменить громкость г+олоса.")
        verifyStress("Голоса птиц.", "Голос+а птиц.")
        verifyStress("С начала недели.", "С нач+ала недели.")
        verifyStress("С самого начала понятно.", "С самого нач+ала понятно.")
        verifyStress("Я начала разговор.", "Я начал+а разговор.")
        verifyStress("Она жила рядом.", "Она жил+а рядом.")
        verifyStress("Медная жила.", "Медная ж+ила.")
        verifyStress("Я пекла хлеб.", "Я пекл+а хлеб.")
        verifyStress("Вышла из пекла.", "Вышла из п+екла.")
        verifyStress("Ввиду погоды останусь дома.", "Ввид+у погоды останусь д+ома.")
        verifyStress("Имей в виду, я дома.", "Имей в вид+у, я д+ома.")
        verifyStress("Что ты имела в виду?", "Что ты имела в вид+у?")
        verifyStress("Догадалась по виду.", "Догадалась по в+иду.")
        verifyStress("Построили три дома.", "Построили три д+ома.")
        verifyStress("После пожара снесли дома.", "После пожара снесли дом+а.")
        verifyStress("Мои туфли стоят дома.", "Мои туфли стоят д+ома.")
        verifyStress("Через два часа.", "Через два час+а.")
        verifyStress("До часа всё готово.", "До ч+аса всё готово.")
        verifyStress("Потом расскажу.", "Пот+ом расскажу.")
        verifyStress("Рубашка пахнет потом.", "Рубашка пахнет п+отом.")
        verifyStress("Свекла уже готова.", "Свёкла уже готова.")
        verifyStress("Она включит.", "Она включ+ит.")
        verifyStress("Дверной замок.", "Дверной зам+ок.")
        verifyStress("Королевский замок.", "Королевский з+амок.")
        verifyStress("Плачу картой.", "Плач+у картой.")
        verifyStress("Плачу навзрыд.", "Пл+ачу навзрыд.")
        verifyStress("Это стоит денег.", "Это ст+оит денег.")
        // Explicit accent overrides automatic collocation rules.
        val explicit = phones.tokenize("Пл+ачу картой.")
        check(!explicit.stress.contentEquals(phones.tokenize("Плачу картой.").stress))
        check(AdaVoiceText.normalize("PIN-код и Wi‑Fi, Bluetooth.") == "пин-к+од и вайф+ай, блют+уз.")
        check(AdaVoiceText.normalize("Ада, номер 0042.") == "Ада, номер 0042.")
        check(runCatching { phones.plan("Ада, номер 0042.") }.exceptionOrNull() is IllegalArgumentException)

        // Formatting shouldn't switch a Russian reply to an unrelated system voice.
        val decorated = phones.plan("• **Я слушаю** 😊.")
        val plainReply = phones.plan("Я слушаю.")
        check(decorated.single().tokens.contentEquals(plainReply.single().tokens))
        check(decorated.single().stress.contentEquals(plainReply.single().stress))
        check(AdaVoiceText.normalize("3D, APK и Realme.") == "три-д+э, А-пэ-к+а и Р+илми.")
        check(phones.plan("3D пока нет. APK можно открыть на Realme.").size == 2)
        check(runCatching { phones.plan("Проверь https://example.com/Realme.") }.exceptionOrNull() is IllegalArgumentException)
        check(runCatching { phones.plan("Счёт 3+5.") }.exceptionOrNull() is IllegalArgumentException)
        check(runCatching { phones.plan("Три ✖ два ➕ один.") }.exceptionOrNull() is IllegalArgumentException)
        check(AdaVoiceText.normalize("Три ✖️ два ➗ один.") == "Три ✖️ два ➗ один.")

        for (text in listOf("Открой Telegram и Android.", "У тебя 7 NFT.", "Три плюс три = 6.", "В ChatGPT есть AI.")) {
            val prose = checkNotNull(AdaVoiceText.spokenProse(text))
            check(phones.plan(prose).isNotEmpty())
        }
        val sentence = "Наконец-то получилось."
        val plan = phones.plan("$sentence Проверим ещё раз.")
        val plain = phones.tokenize(sentence)
        check(plan.size == 2 && plan.first().tokens.contentEquals(plain.tokens))
        check(plan.first().prosody == AdaVoiceProsody.RELIEVED)
        val neutral = phones.plan("Я слушаю. Расскажи, как прошёл твой день.")
        TinyVocaVoice.open(File(args[0])).use { voice ->
            fun verifyPause(utterances: List<TinyVocaVoice.Utterance>) {
                val clips = utterances.map { voice.speak(it) }
                val requested = utterances.map { it.prosody.pauseAfterMs }
                val flat = TinyVocaVoice.joinPhrases(clips, requested) { true }
                val maxGap = TinyVocaVoice.SAMPLE_RATE * requested.first() / 1000
                val gap = flat.size - clips.sumOf { it.size }
                check(gap in (TinyVocaVoice.SAMPLE_RATE * 24 / 1000) until maxGap)
                check(flat.copyOfRange(0, clips.first().size).contentEquals(clips.first()))
                check(flat.copyOfRange(clips.first().size, clips.first().size + gap)
                    .all { it == 0.toShort() })
                check(flat.copyOfRange(clips.first().size + gap, flat.size).contentEquals(clips.last()))
                val rms = sqrt(flat.map { it.toDouble() * it }.average())
                check(rms > 1_000.0)
                AdaNeuralTone.raisePlaybackLevel(flat, TinyVocaVoice.SAMPLE_RATE) { true }
                check(flat.maxOf { abs(it.toInt()) } <= 32_767)
            }
            verifyPause(plan)
            verifyPause(neutral)
            val energetic = ShortArray(4_800) { if (it % 2 == 0) 3_000 else -3_000 }
            val noNativePadding = TinyVocaVoice.joinPhrases(listOf(energetic, energetic), listOf(195, 195)) { true }
            check(noNativePadding.size == 2 * energetic.size + TinyVocaVoice.SAMPLE_RATE * 195 / 1000)
            check(TinyVocaVoice.joinPhrases(listOf(energetic), listOf(195)) { true }.contentEquals(energetic))
            val stressSamples = listOf(
                "Имей в виду, я дома.",
                "Ввиду погоды потом позвоню.",
                "Построили три дома.",
                "Свекла уже готова.",
                "Здорово, Ада! Как дела?",
                "Здорово, как об этом рассказали.",
                "С самого начала было так.",
                "Этот коридор уже соседнего.",
                "Ты мне очень дорог.",
                "Я начала разговор.",
                "• **Я слушаю** 😊.",
                "APK можно открыть на Realme.",
            )
            for (text in stressSamples) {
                val pcm = voice.speakPlan(phones.plan(text)) { true }
                check(pcm.isNotEmpty() && pcm.any { abs(it.toInt()) > 1_000 })
            }
            check(runCatching { voice.speakPlan(plan) { false } }.isFailure)
            check(voice.speakPlan(phones.plan("Помогу с PIN-кодом и Bluetooth.")) { true }.isNotEmpty())
        }
    }
    println("Voice A: exact stress, no spoken sigh token, natural silent pauses, level/cancel, app abbreviations passed.")
}
