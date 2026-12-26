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
import java.io.IOException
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

        fun schedule(ctx: Context, awaitEnqueue: Boolean = false) {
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
            val periodic = wm.enqueueUniquePeriodicWork(TASK, ExistingPeriodicWorkPolicy.UPDATE, request)
            val once = wm.enqueueUniqueWork(catchUp, ExistingWorkPolicy.KEEP,
                OneTimeWorkRequest.Builder(ReleaseCheckWorker::class.java)
                    .setInitialDelay(2, TimeUnit.MINUTES)
                    .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                    .build())
            if (awaitEnqueue) {
                periodic.result.get(3, TimeUnit.SECONDS)
                once.result.get(3, TimeUnit.SECONDS)
            }

        }
    }

    override fun doWork(): Result = try {
        checkRelease()
        Result.success()
    } catch (e: Exception) {
        Log.w("ReleaseCheck", "Background check failed", e)
        if (runAttemptCount < 2) Result.retry() else Result.success()
    }

    private fun apkFor(release: JSONObject, abi: String): JSONObject? {
        val assets = release.getJSONArray("assets")
        val files = (0 until assets.length()).map { assets.getJSONObject(it) }
        return files.firstOrNull { it.optString("name").endsWith("-$abi.apk") }
            ?: files.firstOrNull { it.optString("name").endsWith("-universal.apk") }
    }

    private fun request(url: String, redirect: Boolean = false): String {
        val conn = URL(url).openConnection() as HttpURLConnection
        try {
            conn.connectTimeout = 10000
            conn.readTimeout = 15000
            conn.useCaches = false
            conn.instanceFollowRedirects = !redirect
            conn.setRequestProperty("User-Agent", "Agysha-Android")
            if (redirect) {
                if (conn.responseCode !in 300..399) throw IOException("Expected stable release redirect")
                return conn.getHeaderField("Location") ?: throw IOException("Missing stable release tag")
            }
            return conn.inputStream.bufferedReader().use { it.readText() }
        } finally {
            conn.disconnect()
        }
    }

    private fun checkRelease() {
        val ctx = applicationContext
        if (!enabled(ctx) || !prefs(ctx).getBoolean("flutter.notifications_enabled", true) || !NotificationManagerCompat.from(ctx).areNotificationsEnabled()) return
        val manager = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26 &&
            manager.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE
        ) return

        val abi = Build.SUPPORTED_ABIS.firstOrNull() ?: return
        val release = try {
            val api = request("https://api.github.com/repos/wxstdo-boop/Agysha/releases/latest")
            val result = JSONObject(api)
            val apk = apkFor(result, abi)
            if (apk == null || !apk.optString("digest").matches(Regex("sha256:[a-f0-9]{64}"))) {
                throw IOException("Missing verified release asset")
            }
            result
        } catch (e: Exception) {
            if (isStopped) return
            // Mobile networks often share a rate-limited GitHub API address.
            // Verify the stable tag separately: Atom also lists pre-releases.
            val location = request("${ReleaseFeed.REPO}/releases/latest", redirect = true)
            val xml = request("${ReleaseFeed.REPO}/releases.atom")
            val pkg = ReleaseFeed.parse(location, xml, abi) ?: throw IOException("No verified feed asset", e)
            val apk = JSONObject().put("name", pkg.url.substringAfterLast('/'))
                .put("browser_download_url", pkg.url).put("digest", "sha256:${pkg.sha}")
            JSONObject().put("tag_name", pkg.tag).put("assets", org.json.JSONArray().put(apk))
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
        val apk = apkFor(release, abi) ?: return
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
        if (ShadeUpdate(ctx).offer(info, title, "v$version", update, later)) {
            prefs.edit().putString(NOTIFIED, version).commit()
        }
    }
}
