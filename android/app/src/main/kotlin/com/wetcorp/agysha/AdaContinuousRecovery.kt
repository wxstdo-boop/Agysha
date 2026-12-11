package com.wetcorp.agysha

/**
 * One optional reconnect per call after a proven segmented engine temporarily
 * ends. Unproven support and repeated failures still use the existing fallback.
 * All access is on the activity/recognizer callback thread.
 */
internal class AdaContinuousRecovery {
    var canTryContinuous = true
        private set
    private var recoveryUsed = false

    fun onLost(confirmedSessionMayRecover: Boolean) {
        if (!canTryContinuous) return
        if (confirmedSessionMayRecover && !recoveryUsed) {
            recoveryUsed = true
        } else {
            canTryContinuous = false
        }
    }

    fun reset() {
        canTryContinuous = true
        recoveryUsed = false
    }
}
