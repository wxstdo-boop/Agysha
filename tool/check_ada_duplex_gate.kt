package com.wetcorp.agysha

/** JVM-only verification: compile with AdaVoiceBargeGate.kt and run main. */
fun main() {
    with(AdaVoiceBargeGate.Companion) {
        check(!isolatedRoute(AdaVoiceBargeGate.Route.SPEAKER, aec = true))
        check(!isolatedRoute(AdaVoiceBargeGate.Route.UNKNOWN, aec = true))
        check(!isolatedRoute(AdaVoiceBargeGate.Route.RECEIVER, aec = false))
        check(isolatedRoute(AdaVoiceBargeGate.Route.RECEIVER, aec = true))
        check(isolatedRoute(AdaVoiceBargeGate.Route.HEADSET, aec = false))
        val headset = AdaVoiceBargeGate.Route.HEADSET
        val speaker = AdaVoiceBargeGate.Route.SPEAKER
        val receiver = AdaVoiceBargeGate.Route.RECEIVER
        val unknown = AdaVoiceBargeGate.Route.UNKNOWN
        check(confirmedIsolatedRoute(headset, headset, aec = false))
        check(confirmedIsolatedRoute(receiver, receiver, aec = true))
        check(!confirmedIsolatedRoute(speaker, headset, aec = true))
        check(!confirmedIsolatedRoute(headset, speaker, aec = true))
        check(!confirmedIsolatedRoute(unknown, headset, aec = true))
        // TTS inference on speaker is quiet; observing mixer/direct queued
        // output or acoustic tail still blocks an unisolated microphone.
        check(canAdmitFrame(false, false, false)) // initial quiet user turn
        check(!canAdmitFrame(true, false, false)) // speaker/direct unknown
        check(!canAdmitFrame(false, true, false)) // previous audible drain
        check(canAdmitFrame(true, false, true)) // isolated, even before first segment
        check(!canAdmitFrame(true, true, true)) // isolated but still in tail
        check(!hasBargeEvidence(false, false, true, 95, false)) // no trusted partial
        check(!hasBargeEvidence(false, false, true, 95, true)) // legacy onResults
        check(hasBargeEvidence(true, false, true, 95, true)) // real first segment
        check(!hasBargeEvidence(true, false, true, -1, true)) // no admitted PCM
        check(!hasBargeEvidence(true, false, true, 851, true)) // stale voiced PCM
        check(!hasBargeEvidence(true, false, false, 95, true)) // route lost
        check(hasBargeEvidence(true, true, false, 1_500, true)) // in-flight final
        val answer = "Сначала проверь кабель. Потом перезагрузи компьютер."
        check(!plausible("потом перезагрузи компьютер", answer, .99f, 600))
        check(!plausible("Перезагрузи компьютер потом проверь быстро", answer, .99f, 600))
        check(!plausible("проверь кабель потом перезагрузи компьютер да", answer, .99f, 600))
        check(!plausible("Подожди", answer, .9f, 80))
        check(!plausible("Небо синее", answer, .2f, 300))
        check(!plausible("тишина", answer, null, 300))
        check(plausible("подожди", answer, .96f, 220))
        check(plausible("лучше расскажи про настройки", answer, null, 300))
        check(fastStop("СТОП!", answer, .91f, 200, 80))
        check(fastStop("stop.", answer, 1f, 220, 0))
        check(!fastStop("стоп", "Там кнопка Стоп", .99f, 220, 80))
        check(!fastStop("стоп", answer, null, 220, 80))
        check(!fastStop("стоп", answer, .89f, 220, 80))
        check(!fastStop("стоп", answer, .99f, 199, 80))
        check(!fastStop("стоп", answer, .99f, 220, 251))
        check(!fastStop("подожди", answer, .99f, 220, 80))
        check(plausible("Нет!", answer, .95f, 230))
        check(!plausible("нет", answer, null, 260))
        check(!plausible("нет", answer, .95f, 180))
        check(!plausible("нет", "Нет, сейчас уже поздно", .95f, 320))
        check(fastPhrase("Лучше расскажи", answer, .94f, 245, 100))
        check(!fastPhrase("Лучше расскажи", answer, null, 245, 100))
        check(!fastPhrase("Лучше расскажи", answer, .94f, 180, 100))
        check(!fastPhrase("Лучше расскажи", answer, .94f, 245, 300))
        check(!fastPhrase("Перезагрузи компьютер", answer, .99f, 350, 50))
        check(!fastPhrase("а вот", answer, .99f, 350, 50))
        check(!isExplicitStop("Стоп, включи будильник"))
    }
    val gate = AdaVoiceBargeGate()
    fun partial(text: String, at: Long, spoken: String = "Расскажу про настройки",
                confidence: Float? = null, voiced: Long = 220) =
        gate.confirmPartial(text, spoken, confidence, voiced, at)
    check(!partial("стоп", 1000))
    check(partial("СТОП!", 1100)) // fade before the final
    gate.reset()
    check(!partial("стоп", 2000, spoken = "Скажи стоп и я замолчу"))
    check(!partial("стоп", 2100, spoken = "Скажи стоп и я замолчу"))
    check(!partial("стоп", 2200))
    check(!partial("стоп", 2300, confidence = .25f))
    check(!partial("стоп", 2400))
    check(!partial("стоп", 3000)) // expired
    check(!partial("стоп", 3050, voiced = 140)) // acoustic evidence missing
    check(!partial("стоп", 3100))
    check(partial("стоп подожди", 3200))
    gate.reset()
    check(!partial("проверь кабель", 3500))
    check(!partial("другая фраза", 3600))
    check(partial("другая фраза целиком", 3700))
    println("Ada duplex gate: all checks passed")
}
