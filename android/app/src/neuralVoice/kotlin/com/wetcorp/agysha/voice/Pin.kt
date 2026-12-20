package com.wetcorp.agysha.voice

import java.io.File
import java.security.MessageDigest

internal class InvalidVoicePackException(message: String) : IllegalArgumentException(message)

internal object Pin {
    data class Blob(val size:Long,val sha:String)
    val MODEL=Blob(18_579_710,"024e07e0c2d3bacde9ebbb1b0801642662a07fe769b0899471b0a44a62c70bae")
    val DICT=Blob(1436313,"5db248f5131abe59bf7b20a6ee1ffec8f946bfeb7e5bb69cbe6c6a6a1735e539")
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
