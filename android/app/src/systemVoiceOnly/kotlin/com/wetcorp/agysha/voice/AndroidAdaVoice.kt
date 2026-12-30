@file:Suppress("UNUSED_PARAMETER")

package com.wetcorp.agysha.voice

import android.content.Context
import com.wetcorp.agysha.AdaCallPlayback
import java.io.Closeable

/** F-Droid build: no precompiled neural runtime and no voice model downloads. */
internal class AndroidAdaVoice(context: Context, playback: AdaCallPlayback) : Closeable {
    fun downloadTone() = false
    val hasTone get() = false
    val hasXenia get() = false
    fun setTone(path: String?, done: (Boolean) -> Unit): Boolean = false
    val supported get() = false
    val downloaded get() = false

    fun installOnExplicitTap(onDone: (Boolean) -> Unit): Boolean = false
    fun remove(onDone: (Boolean) -> Unit): Boolean = false
    fun prefetch(text: String, rate: Float) = Unit
    fun clearPreview() = Unit
    fun prepare() = Unit
    fun speak(
        text: String,
        rate: Float = 0.98f,
        onStarted: () -> Unit,
        onDone: (AdaVoiceOutcome) -> Unit,
    ): Boolean = false
    fun cancelPending() = Unit
    override fun close() = Unit
}
