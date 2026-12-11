package com.wetcorp.agysha

/** JVM-only verification: compile with AdaContinuousRecovery.kt and run main. */
fun main() {
    val recovery = AdaContinuousRecovery()
    check(recovery.canTryContinuous)
    recovery.onLost(confirmedSessionMayRecover = true)
    check(recovery.canTryContinuous) // a confirmed session gets one safe restart
    recovery.onLost(confirmedSessionMayRecover = true)
    check(!recovery.canTryContinuous)
    recovery.onLost(confirmedSessionMayRecover = true)
    check(!recovery.canTryContinuous) // never spin the microphone in a loop

    recovery.reset()
    check(recovery.canTryContinuous)
    recovery.onLost(confirmedSessionMayRecover = false)
    check(!recovery.canTryContinuous) // unsupported engine has no retry

    recovery.reset()
    recovery.onLost(confirmedSessionMayRecover = true)
    check(recovery.canTryContinuous)
    recovery.onLost(confirmedSessionMayRecover = false)
    check(!recovery.canTryContinuous) // reopened engine still has to confirm support

    recovery.reset()
    recovery.onLost(confirmedSessionMayRecover = true)
    check(recovery.canTryContinuous) // the retry budget is per call
    println("Ada continuous recognition recovery: all checks passed")
}
