package com.wetcorp.agysha.voice

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import androidx.annotation.Keep
import androidx.core.app.NotificationCompat
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequest
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import com.wetcorp.agysha.R
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.zip.ZipInputStream
import javax.net.ssl.HttpsURLConnection

/** Explicit tap only. The archive is Silero v5 (CC BY-NC-SA 4.0); nothing from the reply is uploaded. */
@Keep
internal class XeniaWorker(ctx: Context, params: WorkerParameters) : Worker(ctx, params) {
    private val manager = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    override fun doWork(): Result {
        val root = XeniaPack.root(applicationContext)
        val current = XeniaPack.current(root)
        val pending = File(root, "pending")
        val zip = File(applicationContext.cacheDir, "xenia-v5.zip")
        if (XeniaPack.complete(current)) return Result.success()
        status("Скачиваю голос Ксении…", true)
        try {
            if (current.exists() && !XeniaPack.complete(current)) current.deleteRecursively()
            check(pending.deleteRecursively() || !pending.exists())
            check(pending.mkdirs())
            download(
                "https://raw.githubusercontent.com/some1-in-here/silero-tts-onnx/v0.10.0/silero_onnx/data/exceptions.json",
                File(pending, "exceptions.json"),
                637_751L,
                "d69c828f741e82d18ee373d2f32adcef20a3d4fe2e1af06eb51b8f2d5fe46b6b",
            )
            download(
                "https://raw.githubusercontent.com/some1-in-here/silero-tts-onnx/v0.10.0/silero_onnx/data/ngrams.json",
                File(pending, "ngrams.json"),
                2_368_145L,
                "c61269800cc36d69264e7a5c6fb9dacea1e96a7125284aa266731227ff0907ba",
            )
            check(!isStopped)
            download(ZIP_URL, zip, ZIP_SIZE, ZIP_SHA)
            check(!isStopped)
            unpack(zip, pending)
            File(pending, "NOTICE.txt").writeText(
                "Silero TTS v5 Russian, speaker xenia.\n" +
                    "Weights: CC BY-NC-SA 4.0, https://github.com/snakers4/silero-models\n" +
                    "ONNX graphs: https://github.com/some1-in-here/silero-tts-onnx (v0.10.0)\n" +
                    "Fetched only after an explicit tap in Ada settings. Not part of the APK.\n",
            )
            check(XeniaPack.complete(pending))
            check(!isStopped)
            if (!pending.renameTo(current)) error("Could not activate Xenia")
            return Result.success()
        } catch (_: Exception) {
            pending.deleteRecursively()
            if (!isStopped) status("Не удалось скачать голос. Повтори в настройках Ады.", false)
            return Result.failure()
        } finally {
            zip.delete()
            if (XeniaPack.complete(current) || isStopped) manager.cancel(ID)
        }
    }

    private fun unpack(archive: File, dir: File) {
        val wanted = XeniaPack.onnx.toSet()
        val got = HashSet<String>()
        ZipInputStream(archive.inputStream().buffered()).use { zip ->
            while (true) {
                val entry = zip.nextEntry ?: break
                val name = entry.name
                if (name !in wanted) {
                    zip.closeEntry()
                    continue
                }
                check(!entry.isDirectory && '/' !in name && '\\' !in name && ".." !in name)
                val out = File(dir, name)
                out.outputStream().buffered().use { dest ->
                    val buffer = ByteArray(65536)
                    var written = 0L
                    while (!isStopped) {
                        val n = zip.read(buffer)
                        if (n < 0) break
                        written += n
                        check(written <= entry.size || entry.size < 0)
                        dest.write(buffer, 0, n)
                    }
                }
                check(out.length() > 1_000_000L)
                got.add(name)
                zip.closeEntry()
            }
        }
        check(got == wanted)
    }

    private fun download(url: String, dest: File, size: Long, sha: String) {
        dest.delete()
        val digest = MessageDigest.getInstance("SHA-256")
        val connection = open(URL(url))
        try {
            check(connection.contentLengthLong == -1L || connection.contentLengthLong == size)
            connection.inputStream.buffered().use { input ->
                dest.outputStream().buffered().use { output ->
                    val buffer = ByteArray(65536)
                    var total = 0L
                    var noted = 0L
                    while (!isStopped) {
                        val n = input.read(buffer)
                        if (n < 0) break
                        total += n
                        check(total <= size)
                        digest.update(buffer, 0, n)
                        output.write(buffer, 0, n)
                        if (size == ZIP_SIZE && total - noted >= 8L * 1024 * 1024) {
                            noted = total
                            status("Скачиваю голос Ксении… ${total * 100 / size}%", true)
                        }
                    }
                    check(!isStopped && total == size)
                }
            }
        } finally {
            connection.disconnect()
        }
        val actual = digest.digest().joinToString("") { "%02x".format(it) }
        check(actual == sha) { "hash" }
    }

    private fun open(url: URL, hop: Int = 0): HttpsURLConnection {
        val connection = url.openConnection() as HttpsURLConnection
        connection.instanceFollowRedirects = false
        connection.connectTimeout = 20_000
        connection.readTimeout = 60_000
        connection.setRequestProperty("User-Agent", "Agysha")
        connection.setRequestProperty("Accept", "*/*")
        connection.connect()
        val code = connection.responseCode
        if (code in 300..399 && hop < 4) {
            val next = connection.getHeaderField("Location") ?: error("redirect")
            connection.disconnect()
            val resolved = URL(url, next)
            check(resolved.protocol == "https")
            val host = resolved.host.lowercase()
            check(host == "github.com" || host.endsWith(".githubusercontent.com"))
            return open(resolved, hop + 1)
        }
        check(code == HttpURLConnection.HTTP_OK)
        return connection
    }

    private fun status(title: String, ongoing: Boolean) {
        runCatching {
            if (Build.VERSION.SDK_INT >= 26) {
                manager.createNotificationChannel(
                    NotificationChannel(CHANNEL, "Голос Ады", NotificationManager.IMPORTANCE_LOW),
                )
            }
            manager.notify(
                ID,
                NotificationCompat.Builder(applicationContext, CHANNEL)
                    .setSmallIcon(R.drawable.ic_notification)
                    .setOnlyAlertOnce(true)
                    .setContentTitle(title)
                    .setSilent(true)
                    .setShowWhen(false)
                    .setOngoing(ongoing)
                    .setAutoCancel(!ongoing)
                    .build(),
            )
        }
    }

    companion object {
        private const val CHANNEL = "agysha_voice"
        private const val ID = 4262
        private const val ZIP_URL =
            "https://github.com/some1-in-here/silero-tts-onnx/releases/download/v0.10.0/silero-v5_ru-onnx-48000.zip"
        private const val ZIP_SIZE = 162_702_833L
        private const val ZIP_SHA = "dd4fc7ff6798dd7bd2050a5ceb7d0eb51935fd3de797e0d482199ee2f91d5ad0"

        fun enqueue(context: Context): Boolean = runCatching {
            WorkManager.getInstance(context).enqueueUniqueWork(
                "agysha.voice.xenia.v5",
                ExistingWorkPolicy.KEEP,
                OneTimeWorkRequest.Builder(XeniaWorker::class.java).build(),
            )
            true
        }.getOrDefault(false)
    }
}
