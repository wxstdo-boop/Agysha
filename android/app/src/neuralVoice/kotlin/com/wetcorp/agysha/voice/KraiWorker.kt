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
import java.net.URL
import javax.net.ssl.HttpsURLConnection

/** Explicit, single-flight download. No utterance, account or device ID is sent. */
@Keep
internal class KraiWorker(ctx: Context, params: WorkerParameters) : Worker(ctx, params) {
    companion object {
        private const val CHANNEL = "agysha_voice"
        private const val ID = 4261
        private const val URL_ROOT = "https://raw.githubusercontent.com/wxstdo-boop/Agysha/"
        private const val PATH = "main/voicepacks/krai-v1.agyvoice"
        private val approved = Pin.Blob(32519183L, "0def2a2a4a8552520f2552cef54a30d13cc60de8ae0367bbda94c40f28fbbf4c")
        fun enqueue(ctx: Context): Boolean = runCatching {
            WorkManager.getInstance(ctx).enqueueUniqueWork(
                "agysha.voice.krai.v1", ExistingWorkPolicy.KEEP,
                OneTimeWorkRequest.Builder(KraiWorker::class.java).build()
            )
            true
        }.getOrDefault(false)
    }

    private val manager = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    private fun status(title: String, ongoing: Boolean) {
        runCatching {
            if (Build.VERSION.SDK_INT >= 26) manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "Голос Ады", NotificationManager.IMPORTANCE_LOW))
            manager.notify(ID, NotificationCompat.Builder(applicationContext, CHANNEL)
                .setSmallIcon(R.drawable.ic_notification).setOnlyAlertOnce(true)
                .setContentTitle(title).setSilent(true).setShowWhen(false)
                .setOngoing(ongoing).setAutoCancel(!ongoing).build())
        }
    }

    override fun doWork(): Result {
        val pack = LocalVoicePack(File(applicationContext.noBackupFilesDir, "ada-tone"))
        val tmp = File(applicationContext.cacheDir, "krai.part")
        status("Скачиваю голос...", true)
        try {
            if (pack.installed) return Result.success()
            val connection = URL(URL_ROOT + PATH).openConnection() as HttpsURLConnection
            try {
                connection.connectTimeout = 14000
                connection.readTimeout = 22000
                connection.instanceFollowRedirects = false
                check(connection.responseCode == 200)
                connection.inputStream.buffered().use { input ->
                    tmp.outputStream().buffered().use { out ->
                        val buf = ByteArray(65536)
                        var total = 0L
                        while (!isStopped) {
                            val n = input.read(buf)
                            if (n < 0) break
                            total += n
                            check(total <= approved.size)
                            out.write(buf, 0, n)
                        }
                    }
                }
            } finally {
                connection.disconnect()
            }
            check(!isStopped)
            Pin.requireApproved(tmp, approved)
            synchronized(LocalVoicePack::class.java) {
                if (!isStopped && !pack.installed) pack.replace(tmp)
            }
            return Result.success()
        } catch (_: Exception) {
            if (!isStopped) status("Не удалось скачать голос. Повтори в настройках Ады.", false)
            return Result.failure()
        } finally {
            tmp.delete()
            if (pack.installed || isStopped) manager.cancel(ID)
        }
    }
}
