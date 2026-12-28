package com.wetcorp.agysha

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel
import kotlin.math.abs
import kotlin.math.tanh
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.roundToInt

/** Warm, smooth call tone matched to the reference take: chest near 170 Hz, air eased above 3 kHz. No pitch shift and no baked clip. */
internal object AdaVoiceTone {
    fun soften(input: FileChannel, output: FileChannel, cancelled: () -> Boolean) {
        val size = input.size()
        if (size !in 44..8_388_608) return
        val header = ByteBuffer.allocate(16).order(ByteOrder.LITTLE_ENDIAN)
        if (!read(input, header, 0, 12) || header.getInt(0) != RIFF ||
            header.getInt(8) != WAVE
        ) return
        val end = 8L + (header.getInt(4).toLong() and 0xffffffffL)
        if (end > size) return
        var position = 12L
        var rate = 0
        var channels = 0
        // Skip optional metadata and odd-byte RIFF padding, without editing it.
        while (position + 8 <= end && !cancelled()) {
            if (!read(input, header, position, 8)) return
            val tag = header.getInt(0)
            val length = header.getInt(4).toLong() and 0xffffffffL
            val start = position + 8
            if (start + length > end) return
            when (tag) {
                FMT -> {
                    if (length < 16 || !read(input, header, start, 16)) return
                    channels = header.getShort(2).toInt()
                    rate = header.getInt(4)
                    // Leave float, compressed or exceptional OEM output alone.
                    if (header.getShort(0).toInt() != 1 || channels !in 1..2 ||
                        rate !in 16_000..96_000 ||
                        header.getShort(12).toInt() != 2 * channels ||
                        header.getShort(14).toInt() != 16
                    ) return
                }
                DATA -> {
                    if (channels != 0 && length % (2 * channels) == 0L) {
                        process(input, output, start, length, rate, channels, cancelled)
                    }
                    return
                }
            }
            position = start + length + (length and 1)
        }
    }

    private fun process(
        input: FileChannel,
        output: FileChannel,
        start: Long,
        length: Long,
        rate: Int,
        channels: Int,
        cancelled: () -> Boolean,
    ) {
        val block = ByteBuffer.allocate(8192).order(ByteOrder.LITTLE_ENDIAN)
        val low = DoubleArray(channels)
        val smooth = DoubleArray(channels)
        // Body of the reference sits between the fundamental and about 1 kHz.
        val upper = DoubleArray(channels)
        val lower = DoubleArray(channels)
        val upperBlend = 1 - exp(-2 * PI * 980 / rate)
        val lowerBlend = 1 - exp(-2 * PI * 180 / rate)
        val hiss = DoubleArray(channels)
        val attack = 1 - exp(-1.0 / (0.004 * rate))
        val release = 1 - exp(-1.0 / (0.065 * rate))
        val lowBlend = 1 - exp(-2 * PI * 140 / rate)
        val smoothBlend = 1 - exp(-2 * PI * 3200 / rate)
        var offset = 0L
        while (offset < length && !cancelled()) {
            val count = minOf(block.capacity().toLong(), length - offset).toInt()
            check(read(input, block, start + offset, count))
            for (i in 0 until count step 2) {
                val channel = (i / 2) % channels
                val sample = block.getShort(i).toDouble()
                // Тёплый грудной тембр образца: низ оставляем, середину не вырезаем,
                // верх выше ~3 кГц сглаживаем. Высоту не двигаем.
                low[channel] += lowBlend * (sample - low[channel])
                smooth[channel] += smoothBlend * (sample - smooth[channel])
                upper[channel] += upperBlend * (sample - upper[channel])
                lower[channel] += lowerBlend * (sample - lower[channel])
                val warm = sample + low[channel] * 0.20 + 0.14 * (upper[channel] - lower[channel])
                // Ease sibilants and lift quiet speech by 4 dB. A continuous
                // knee preserves headroom on loud vowels without hard clipping.
                val edge = abs(sample - smooth[channel])
                val blend = if (edge > hiss[channel]) attack else release
                hiss[channel] += blend * (edge - hiss[channel])
                // Постоянная доля сглаживания держит «мягкий» верх, шипящие гасятся сильнее.
                val soft = 0.24 + 0.48 * (hiss[channel] / 2100.0).coerceIn(0.0, 1.0)
                val mixed = (warm + soft * (smooth[channel] - warm)) * 1.585
                val level = abs(mixed)
                val limited = if (level <= 20500.0) mixed else Math.copySign(
                    20500.0 + 10000.0 * tanh((level - 20500.0) / 10000.0), mixed,
                )
                block.putShort(i, limited.roundToInt().toShort())
            }
            var written = 0
            while (block.hasRemaining()) {
                val n = output.write(block, start + offset + written)
                check(n > 0)
                written += n
            }
            offset += count
        }
    }

    private fun read(channel: FileChannel, buffer: ByteBuffer, at: Long, length: Int): Boolean {
        buffer.clear()
        buffer.limit(length)
        while (buffer.hasRemaining()) if (channel.read(buffer, at + buffer.position()) <= 0) return false
        buffer.flip()
        return true
    }

    private const val RIFF = 0x46464952
    private const val WAVE = 0x45564157
    private const val FMT = 0x20746d66
    private const val DATA = 0x61746164
}
