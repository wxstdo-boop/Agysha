package com.wetcorp.agysha

/** JVM-only verification: compile with AdaVoiceBargeGate.kt and run main. */
fun main() {
    with(AdaVoiceBargeGate.Companion) {
        check(!isolatedRoute(AdaVoiceBargeGate.Route.SPEAKER, aec = true))
        check(!isolatedRoute(AdaVoiceBargeGate.Route.UNKNOWN, aec = true))
        check(!isolatedRoute(AdaVoiceBargeGate.Route.RECEIVER, aec = false))
        check(isolatedRoute(AdaVoiceBargeGate.Route.RECEIVER, aec = true))
        check(isolatedRoute(AdaVoiceBargeGate.Route.HEADSET, aec = false))
        val answer = "Сначала проверь кабель. Потом перезагрузи компьютер."
        check(!plausible("потом перезагрузи компьютер", answer, .99f, 600))
        check(!plausible("Перезагрузи компьютер потом проверь быстро", answer, .99f, 600))
        check(!plausible("проверь кабель потом перезагрузи компьютер да", answer, .99f, 600))
        check(!plausible("Подожди", answer, .9f, 80))
        check(!plausible("Небо синее", answer, .2f, 300))
        check(!plausible("тишина", answer, null, 300))
        check(plausible("подожди", answer, .96f, 220))
        check(plausible("лучше расскажи про настройки", answer, null, 300))
    }
    val gate = AdaVoiceBargeGate()
    check(!gate.confirmPartial("лучше"))
    check(gate.confirmPartial("лучше расскажи"))
    gate.reset()
    check(!gate.confirmPartial("случайный звук"))
    check(!gate.confirmPartial("другая фраза"))
    check(gate.confirmPartial("другая фраза целиком"))
    println("Ada duplex gate: all checks passed")
}
