package com.wetcorp.agysha

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.ryanheise.audioservice.AudioService
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Keep the existing Dart engine alive only until the typed reply is on disk. */
class AdaReplyService : Service() {
    companion object {
        private const val CHANNEL = "ada_typed_reply"
        private val main = Handler(Looper.getMainLooper())
        private var token = 0
        private var active = false
        private var detached = false

        fun bindEngine(context: Context, messenger: BinaryMessenger) {
            detached = false
            MethodChannel(messenger, "com.wetcorp.agysha/typed_reply")
                .setMethodCallHandler { call, result ->
                    when (call.method) {
                        "begin" -> {
                            val lease = ++token
                            val intent = Intent(context, AdaReplyService::class.java)
                            try {
                                if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent)
                                else context.startService(intent)
                                active = true
                                main.postDelayed({ if (token == lease) finish(context) }, 165_000L)
                            } catch (e: RuntimeException) {
                                finish(context)
                                result.error("foreground", e.message, null)
                                return@setMethodCallHandler
                            }
                        }
                        "end" -> finish(context)
                        else -> return@setMethodCallHandler result.notImplemented()
                    }
                    result.success(null)
                }
        }

        fun deferShutdown(): Boolean {
            detached = active
            return active
        }

        private fun finish(context: Context) {
            if (!active) return
            active = false
            token++
            context.stopService(Intent(context, AdaReplyService::class.java))
            // Let the platform channel complete and check for a reattached activity.
            main.postDelayed({
                if (detached && !active) {
                    detached = false
                    context.stopService(Intent(context, AudioService::class.java))
                    AudioServicePlugin.disposeFlutterEngine()
                }
            }, 500L)
        }
    }

    override fun onBind(intent: Intent?) = null

    @Suppress("DEPRECATION")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val title = getString(R.string.ada_background_reply)
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL, title, NotificationManager.IMPORTANCE_LOW)
            )
            Notification.Builder(this, CHANNEL)
        } else Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
        startForeground(17429, builder.setContentTitle(title).setSmallIcon(R.drawable.ic_ada)
            .setOnlyAlertOnce(true).setOngoing(true).build())
        if (!active) stopSelf(startId)
        return START_NOT_STICKY
    }
}
