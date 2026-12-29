package com.wetcorp.agysha.voice

import java.io.File
import java.security.MessageDigest

internal class InvalidVoicePackException(message: String) : IllegalArgumentException(message)

internal object Pin {
    data class Blob(val size:Long,val sha:String)
    val MODEL=Blob(21_398_935,"52427c7cba5cd0ae92634d93fd52ed7fb42935617bb3393f0d89a9d069210f42")
    val TONE=Blob(32518119,"c7e834ce9a4e0a609142c59610eec1fed41dd09d5c6f9af79dac7d1ab2d0c534")
    val DICT=Blob(1009752,"276151d01372dc5d297d6683d504b1ab9459771d09e27b13162646ed6da0a149")
    val ACCENT=Blob(803402,"4e393144e45626f6f1062a0784ef06f921b97321a8e7b87ac2a09a892286500a")

    fun requireApproved(file:File, pin:Blob) {
        if (!file.isFile || file.length() != pin.size) {
            throw InvalidVoicePackException("Voice pack missing or wrong size")
        }
        val digest=MessageDigest.getInstance("SHA-256")
        file.inputStream().buffered().use { stream ->
            val bytes=ByteArray(64*1024)
            while(true) {
                val n=stream.read(bytes)
                if(n==-1) break
                digest.update(bytes,0,n)
            }
        }
        val approved=pin.sha.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
        if (!MessageDigest.isEqual(digest.digest(), approved)) {
            throw InvalidVoicePackException("Voice pack integrity check failed")
        }
    }
}
