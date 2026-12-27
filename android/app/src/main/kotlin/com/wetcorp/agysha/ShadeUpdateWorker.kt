package com.wetcorp.agysha

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.ColorMatrixColorFilter
import android.graphics.Paint
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.annotation.Keep
import androidx.core.app.NotificationCompat
import androidx.core.content.FileProvider
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequest
import androidx.work.OutOfQuotaPolicy
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import org.json.JSONObject
import java.io.File
import java.net.URL
import java.security.MessageDigest
import javax.net.ssl.HttpsURLConnection

internal class ShadeUpdate(private val ctx: Context) {
    private val id = 4242
    private val channel = "agysha_updates"
    private val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
    private val manager = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    private val prefs = ctx.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
    private fun label(ru: String, en: String, fr: String) =
        when (prefs.getString("flutter.setting_locale", "ru")) {
            "en" -> en
            "fr" -> fr
            else -> ru
        }

    // Tint the dark velvet, retaining white artwork, texture and rounded alpha.
    // Notification.color only affects the small Android status glyph.
    private val avatar by lazy {
        val source = BitmapFactory.decodeResource(ctx.resources, R.drawable.ic_notification_large)
        Bitmap.createBitmap(source.width, source.height, Bitmap.Config.ARGB_8888).also {
            val paint = Paint().apply {
                colorFilter = ColorMatrixColorFilter(floatArrayOf(
                    .57f,0f,0f,0f,110f,
                    0f,.96f,0f,0f,10f,
                    0f,0f,.925f,0f,19f,
                    0f,0f,0f,1f,0f
                ))
            }
            Canvas(it).drawBitmap(source, 0f, 0f, paint)
        }
    }

    private fun row(title: String, body: String? = null): NotificationCompat.Builder {
        if (Build.VERSION.SDK_INT >= 26 && manager.getNotificationChannel(channel) == null) {
            manager.createNotificationChannel(NotificationChannel(
                channel, label("Обновления Agysha", "Agysha updates", "Mises à jour Agysha"),
                NotificationManager.IMPORTANCE_HIGH
            ))
        }
        return NotificationCompat.Builder(ctx, channel)
            .setSmallIcon(R.drawable.ic_notification).setLargeIcon(avatar)
            .setColor(0xFFE01B2C.toInt()).setContentTitle(title)
            .apply { if (!body.isNullOrBlank() && body != title) setContentText(body) }
            .setOnlyAlertOnce(true)
    }

    private fun action(data: Data): PendingIntent {
        val intent = Intent(ctx, ShadeUpdateReceiver::class.java)
            .putExtra("release", data.getString("release"))
        return PendingIntent.getBroadcast(ctx, id, intent, flags)
    }

    fun offer(info: JSONObject, title: String, body: String, update: String, later: String): Boolean {
        if (!BuildConfig.SELF_UPDATE) return false
        val data = releaseData(info) ?: return false
        val version = info.getString("versionName")
        val open = Intent(ctx, MainActivity::class.java).setAction("SELECT_NOTIFICATION")
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            .putExtra("payload", "update:$version").putExtra("notificationId", id)
        val dismiss = Intent(ctx, ShadeUpdateReceiver::class.java).setAction("dismiss")
        manager.notify(id, row(title, body)
            .setAutoCancel(true).setContentIntent(PendingIntent.getActivity(ctx, id, open, flags))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .addAction(0, update, action(data))
            .addAction(0, later, PendingIntent.getBroadcast(ctx, id, dismiss, flags)).build())
        return true
    }

    fun progress(bytes: Long = 0, total: Long = 0): Boolean {
        if (!BuildConfig.SELF_UPDATE) return false
        val title = label("Скачиваю обновление…", "Downloading update…", "Téléchargement de la mise à jour…")
        val percent = if (total > 0) (bytes * 100 / total).coerceIn(0L, 99L).toInt() else 0
        manager.notify(id, row(title, if (total > 0) "$percent%" else null)
            .setOngoing(true).setSilent(true).setProgress(100, percent, total <= 0).build())
        return true
    }

    fun failed(data: Data) {
        val retry = action(data)
        manager.notify(id, row(label("Не удалось скачать обновление", "Download failed",
            "Échec du téléchargement")).setContentIntent(retry)
            .addAction(0, label("Повторить", "Retry", "Réessayer"), retry).build())
    }

    fun ready(file: File, version: String) {
        val uri = FileProvider.getUriForFile(ctx, "${ctx.packageName}.fileprovider", file)
        val install = Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
        val tap = PendingIntent.getActivity(ctx, id, install, flags)
        val result = row(label("Обновление скачано", "Update downloaded", "Mise à jour téléchargée"),
            "v$version").setContentIntent(tap)
        if (Build.VERSION.SDK_INT >= 26 && !ctx.packageManager.canRequestPackageInstalls()) {
            val settings = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${ctx.packageName}"))
            result.addAction(0, label("Разрешить", "Allow", "Autoriser"),
                PendingIntent.getActivity(ctx, id, settings, flags))
        }
        manager.notify(id, result.addAction(0, label("Установить", "Install", "Installer"), tap).build())
    }

    companion object {
        const val LIMIT = 300L * 1024 * 1024
        fun releaseData(info: JSONObject): Data? {
            val url = info.optString("downloadUrl")
            val hash = info.optString("sha256").lowercase()
            val version = info.optString("versionName")
            if (!url.startsWith("https://github.com/wxstdo-boop/Agysha/releases/download/", true) ||
                url.length > 2048 || !hash.matches(Regex("[a-f0-9]{64}")) ||
                !version.matches(Regex("""\d+\.\d+\.\d+""")) ||
                info.optLong("size") !in 0..LIMIT) return null
            // Split APK version codes have ABI offsets. Compare semantic versions.
            val newer = version.split('.').map { it.toInt() }
                .zip(BuildConfig.VERSION_NAME.split('.').map { it.toInt() })
                .firstOrNull { (a, b) -> a != b } ?: return null
            if (newer.first < newer.second) return null
            val payload = JSONObject().put("downloadUrl", url).put("sha256", hash)
                .put("versionName", version).put("size", info.optLong("size"))
            return Data.Builder().putString("release", payload.toString()).build()
        }
    }
}

class ShadeUpdateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (!BuildConfig.SELF_UPDATE) return
        if (intent.action == "dismiss") {
            (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(4242)
            return
        }
        val release = intent.getStringExtra("release") ?: return
        val data = ShadeUpdate.releaseData(JSONObject(release)) ?: return
        val shade = ShadeUpdate(context)
        val pending = goAsync()
        try {
            shade.progress()
            val work = OneTimeWorkRequest.Builder(ShadeUpdateWorker::class.java).setInputData(data)
            if (Build.VERSION.SDK_INT >= 31) {
                work.setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
            }
            val result = WorkManager.getInstance(context)
                .enqueueUniqueWork("agysha.shade.download", ExistingWorkPolicy.REPLACE, work.build()).result
            result.addListener({
                try { result.get() } catch (_: Exception) { shade.failed(data) }
                finally { pending.finish() }
            }, java.util.concurrent.Executor { it.run() })
        } catch (_: Exception) {
            pending.finish()
            shade.failed(data)
        }
    }
}

@Keep
class ShadeUpdateWorker(context: Context, params: WorkerParameters) : Worker(context, params) {
    override fun doWork(): Result {
        if (!BuildConfig.SELF_UPDATE) return Result.failure()
        val info = JSONObject(inputData.getString("release") ?: return Result.failure())
        if (ShadeUpdate.releaseData(info) == null) return Result.failure()
        val shade = ShadeUpdate(applicationContext)
        val dir = File(applicationContext.cacheDir, "shade-updates").apply { mkdirs() }
        val sha = info.getString("sha256").lowercase()
        val part = File(dir, "$sha.part")
        val apk = File(dir, "$sha.apk")
        val expected = info.getLong("size")
        return try {
            // A second tap can replace queued work, but cannot open the same file twice.
            synchronized(ShadeUpdateWorker::class.java) {
                check(!isStopped)
                if (!verified(apk, expected, sha)) {
                    var complete = false
                    for (attempt in 0..2) {
                        check(!isStopped)
                        if (part.length() >= ShadeUpdate.LIMIT ||
                            (expected > 0 && part.length() >= expected)) {
                            if (verified(part, expected, sha)) {
                                complete = true
                                break
                            }
                            part.delete()
                        }
                        try {
                            download(info.getString("downloadUrl"), part, expected, shade)
                            if (verified(part, expected, sha)) {
                                complete = true
                                break
                            }
                            part.delete()
                        } catch (e: java.io.IOException) {
                            if (attempt == 2) throw e
                        }
                    }
                    check(complete && !isStopped && part.renameTo(apk))
                }
                check(!isStopped)
                shade.ready(apk, info.getString("versionName"))
                dir.listFiles()?.filter { it != apk }?.forEach { it.delete() }
            }
            Result.success()
        } catch (e: Exception) {
            if (!isStopped) shade.failed(inputData)
            Result.failure()
        }
    }

    private fun verified(file: File, expected: Long, sha: String): Boolean {
        if (!file.isFile || file.length() !in 1L..ShadeUpdate.LIMIT ||
            (expected > 0 && file.length() != expected)) return false
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().buffered().use { source ->
            val buffer = ByteArray(65536)
            while (true) {
                check(!isStopped)
                val n = source.read(buffer)
                if (n < 0) break
                digest.update(buffer, 0, n)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) } == sha
    }

    private fun download(url: String, part: File, expected: Long, shade: ShadeUpdate) {
        val offset = part.length()
        val conn = URL(url).openConnection() as HttpsURLConnection
        try {
            conn.setRequestProperty("User-Agent", "Agysha")
            conn.setRequestProperty("Accept-Encoding", "identity")
            conn.setRequestProperty("Cache-Control", "no-cache")
            if (offset > 0) conn.setRequestProperty("Range", "bytes=$offset-")
            conn.connectTimeout = 12000
            conn.readTimeout = 15000
            val code = conn.responseCode
            val append = code == 206
            if (code == 416 || (append &&
                conn.getHeaderField("Content-Range")?.startsWith("bytes $offset-") != true)) {
                part.delete()
                throw java.io.IOException("Invalid APK range")
            }
            if (!append && code != 200) throw java.io.IOException("APK HTTP $code")
            var total = if (append) offset else 0L
            val length = conn.getHeaderField("Content-Length")?.toLongOrNull() ?: 0L
            val target = if (expected > 0) expected else if (length > 0) total + length else 0L
            var last = android.os.SystemClock.elapsedRealtime()
            shade.progress(total, target)
            conn.inputStream.buffered().use { source ->
                java.io.FileOutputStream(part, append).use { sink ->
                    val buffer = ByteArray(65536)
                    while (true) {
                        check(!isStopped)
                        val count = source.read(buffer)
                        if (count < 0) break
                        total += count
                        if (total > ShadeUpdate.LIMIT || (target > 0 && total > target)) {
                            part.delete()
                            throw java.io.IOException("Unexpected APK length")
                        }
                        sink.write(buffer, 0, count)
                        val now = android.os.SystemClock.elapsedRealtime()
                        if (now - last >= 750 && !isStopped) {
                            shade.progress(total, target)
                            last = now
                        }
                    }
                    if (total == 0L || (target > 0 && total < target)) {
                        throw java.io.IOException("Incomplete APK")
                    }
                }
            }
        } finally { conn.disconnect() }
    }
}
