package com.wetcorp.agysha.voice;

import java.io.DataInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import org.tukaani.xz.SingleXZInputStream;

/** Обратная перестановка байтов tool/pack_voice.py без загрузки всей модели в память. */
final class VoicePlanes {
    private VoicePlanes() {}

    static void decode(InputStream source, OutputStream target, long size,
                       java.util.function.BooleanSupplier cancelled) throws IOException {
        byte[] planes = new byte[262144];
        byte[] block = new byte[planes.length];
        try (DataInputStream input = new DataInputStream(new SingleXZInputStream(source, 16384))) {
            while (size > 0) {
                if (cancelled.getAsBoolean()) throw new IOException("Voice install cancelled");
                int n = (int) Math.min(size, block.length);
                input.readFully(planes, 0, n);
                int p = 0;
                for (int lane = 0; lane < 4; lane++) {
                    for (int i = lane; i < n; i += 4) block[i] = planes[p++];
                }
                target.write(block, 0, n);
                size -= n;
            }
            if (input.read() != -1) throw new IOException("Unexpected model length");
        }
    }
}
