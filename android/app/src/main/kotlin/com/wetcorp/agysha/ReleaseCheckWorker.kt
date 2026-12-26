package com.wetcorp.agysha

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.os.Build
import android.util.Log
import androidx.annotation.Keep
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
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
        private const val ID = 4242
        private const val NOTIFIED = "flutter.update_notification_version"
        private fun prefs(ctx: Context) =
            ctx.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)

        private fun enabled(ctx: Context) = BuildConfig.SELF_UPDATE &&
            prefs(ctx).getBoolean("flutter.setting_update_notifications", true)

        fun schedule(ctx: Context) {
            val wm = WorkManager.getInstance(ctx)
            if (!enabled(ctx)) {
                wm.cancelUniqueWork(TASK)
                return
            }
            val request = PeriodicWorkRequest.Builder(
                ReleaseCheckWorker::class.java, 15, TimeUnit.MINUTES
            ).setConstraints(
                Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()
            ).build()
            wm.enqueueUniquePeriodicWork(TASK, ExistingPeriodicWorkPolicy.UPDATE, request)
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
        if (Build.VERSION.SDK_INT >= 26) {
            if (manager.getNotificationChannel(CHANNEL) == null) {
                manager.createNotificationChannel(
                    NotificationChannel(CHANNEL, title, NotificationManager.IMPORTANCE_HIGH)
                )
            }
            if (manager.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE) return
        }
        val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        fun open(button: Boolean): PendingIntent {
            val intent = Intent(ctx, MainActivity::class.java)
                .setAction(if (button) "SELECT_FOREGROUND_NOTIFICATION" else "SELECT_NOTIFICATION")
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                .putExtra("payload", "update:$version").putExtra("notificationId", ID)
            if (button) intent.putExtra("actionId", "update").putExtra("cancelNotification", false)
            return PendingIntent.getActivity(ctx, ID, intent, flags)
        }
        val dismiss = Intent().setClassName(ctx, "com.dexterous.flutterlocalnotifications.ActionBroadcastReceiver")
            .setAction("com.dexterous.flutterlocalnotifications.ActionBroadcastReceiver.ACTION_TAPPED")
            .putExtra("notificationId", ID).putExtra("actionId", "dismiss")
            .putExtra("cancelNotification", true)
        val notification = NotificationCompat.Builder(ctx, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setLargeIcon(BitmapFactory.decodeResource(ctx.resources, R.drawable.ic_notification_large))
            .setContentTitle(title).setContentText("Agysha $version")
            .setAutoCancel(true).setOnlyAlertOnce(true).setContentIntent(open(false))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .addAction(0, update, open(true))
            .addAction(0, later, PendingIntent.getBroadcast(ctx, ID, dismiss, flags)).build()
        if (isStopped || !enabled(ctx) || !NotificationManagerCompat.from(ctx).areNotificationsEnabled() ||
            prefs.getString(NOTIFIED, null) == version) return
        manager.notify(ID, notification)
        prefs.edit().putString(NOTIFIED, version).commit()
    }
}
