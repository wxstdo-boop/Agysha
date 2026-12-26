package com.wetcorp.agysha

import android.app.NotificationManager
import android.content.Context
import android.os.Build
import android.util.Log
import androidx.annotation.Keep
import androidx.core.app.NotificationManagerCompat
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequest
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequest
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit

/** No Activity, Dart callback handle or Flutter engine needed after an APK replacement. */
@Keep
class ReleaseCheckWorker(context: Context, params: WorkerParameters) : Worker(context, params) {
    companion object {
        private const val TASK = "agysha.update_check.periodic"
        private const val CHANNEL = "agysha_updates"
        private const val NOTIFIED = "flutter.update_notification_version"
        private fun prefs(ctx: Context) =
            ctx.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)

        private fun enabled(ctx: Context) = BuildConfig.SELF_UPDATE &&
            prefs(ctx).getBoolean("flutter.setting_update_notifications", true)

        fun schedule(ctx: Context) {
            val wm = WorkManager.getInstance(ctx)
            val catchUp = "agysha.update_check.catch_up"
            if (!enabled(ctx)) {
                wm.cancelUniqueWork(catchUp)
                wm.cancelUniqueWork(TASK)
                return
            }
            val request = PeriodicWorkRequest.Builder(
                ReleaseCheckWorker::class.java, 15, TimeUnit.MINUTES
            ).setConstraints(
                Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()
            ).build()
            wm.enqueueUniquePeriodicWork(TASK, ExistingPeriodicWorkPolicy.UPDATE, request)
            wm.enqueueUniqueWork(catchUp, ExistingWorkPolicy.KEEP,
                OneTimeWorkRequest.Builder(ReleaseCheckWorker::class.java)
                    .setInitialDelay(2, TimeUnit.MINUTES)
                    .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                    .build())

        }
    }

    override fun doWork(): Result = try {
        checkRelease()
        Result.success()
    } catch (e: Exception) {
        Log.w("ReleaseCheck", "Background check failed", e)
        if (runAttemptCount < 2) Result.retry() else Result.success()
    }

    private fun checkRelease() {
        val ctx = applicationContext
        if (!enabled(ctx) || !NotificationManagerCompat.from(ctx).areNotificationsEnabled()) return
        val manager = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26 &&
            manager.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE
        ) return

        val connection = URL("https://api.github.com/repos/wxstdo-boop/Agysha/releases/latest")
            .openConnection() as HttpURLConnection
        val release = try {
            connection.connectTimeout = 10000
            connection.readTimeout = 15000
            connection.setRequestProperty("User-Agent", "Agysha-Android")
            connection.setRequestProperty("Accept", "application/vnd.github+json")
            JSONObject(connection.inputStream.bufferedReader().use { it.readText() })
        } finally {
            connection.disconnect()
        }
        if (release.optBoolean("draft") || release.optBoolean("prerelease")) return
        val match = Regex("""v?(\d+\.\d+\.\d+)\+(\d+)""")
            .matchEntire(release.getString("tag_name")) ?: return
        val (version, code) = match.destructured
        val installed = BuildConfig.VERSION_NAME.split('.').map { it.toInt() }
        val difference = version.split('.').map { it.toInt() }.zip(installed)
            .firstOrNull { (a, b) -> a != b } ?: return
        if (difference.first < difference.second) return
        val prefs = prefs(ctx)
        if (prefs.getString(NOTIFIED, null) == version) return
        val assets = release.getJSONArray("assets")
        val abi = Build.SUPPORTED_ABIS.firstOrNull() ?: return
        val apk = (0 until assets.length()).map { assets.getJSONObject(it) }.firstOrNull {
            val name = it.getString("name")
            name.endsWith(".apk") && (name.contains(abi) || name.contains("universal"))
        } ?: return
        val url = apk.getString("browser_download_url")
        val sha = apk.optString("digest").removePrefix("sha256:")
        if (!url.startsWith("https://github.com/wxstdo-boop/Agysha/releases/download/", true) ||
            !sha.matches(Regex("[a-f0-9]{64}")) || isStopped || !enabled(ctx)
        ) return

        // Same contract as UpdateInfo.toJson so the button can use the verified digest offline.
        val info = JSONObject().put("versionName", version).put("versionCode", code.toInt())
            .put("downloadUrl", url).put("sha256", sha).put("size", apk.optLong("size"))
            .put("notes", release.optString("body")).put("releaseName", release.optString("name"))
        prefs.edit().putString("flutter.update_pending_json", info.toString()).apply()
        val (title, update, later) = when (prefs.getString("flutter.setting_locale", "ru")) {
            "en" -> Triple("Update available", "Update", "Later")
            "fr" -> Triple("Mise à jour disponible", "Mettre à jour", "Plus tard")
            else -> Triple("Доступна новая версия", "Обновить", "Позже")
        }
        if (isStopped || !enabled(ctx) || !NotificationManagerCompat.from(ctx).areNotificationsEnabled() ||
            prefs.getString(NOTIFIED, null) == version) return
        if (ShadeUpdate(ctx).offer(info, title, "Agysha $version", update, later)) {
            prefs.edit().putString(NOTIFIED, version).commit()
        }
    }
}
