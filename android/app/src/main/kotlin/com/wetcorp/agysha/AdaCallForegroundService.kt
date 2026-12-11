package com.wetcorp.agysha

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat

/** Grants an explicitly started call background mic access while showing Android controls. */
class AdaCallForegroundService : Service() {
    private var running: Request? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val token = intent?.getIntExtra(EXTRA_TOKEN, 0) ?: 0
        val current = request
        if (intent?.action == HANG_UP) {
            if (current != null && current === running && current.token == token) {
                request = null
                current.hangUp()
                stopSelf()
            } else if (running == null) {
                stopSelf(startId)
            }
            return START_NOT_STICKY
        }
        if (current == null || current.token != token) {
            if (running == null && current == null) stopSelf(startId)
            return START_NOT_STICKY
        }
        return try {
            val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            } else {
                0
            }
            ServiceCompat.startForeground(this, NOTIFICATION_ID, notification(token), type)
            running = current
            current.ready()
            START_NOT_STICKY
        } catch (e: RuntimeException) {
            Log.w(TAG, "Cannot continue Ada call in background", e)
            request = null
            current.lost()
            stopSelf(startId)
            START_NOT_STICKY
        }
    }

    private fun notification(token: Int): android.app.Notification {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(
                    CHANNEL,
                    getString(R.string.ada_background_call),
                    NotificationManager.IMPORTANCE_LOW,
                ),
            )
        }
        val hangUp = PendingIntent.getService(
            this, token,
            Intent(this, AdaCallForegroundService::class.java)
                .setAction(HANG_UP)
                .putExtra(EXTRA_TOKEN, token),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val openApp = packageManager.getLaunchIntentForPackage(packageName)?.let { intent ->
            PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_IMMUTABLE)
        }
        // A text heart belongs to the call title, not the monochrome status icon
        // or the persistent notification-channel name.
        val heart = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) "🤍" else "♥️"
        return NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_ada)
            .setContentTitle("${getString(R.string.ada_background_call)} $heart")
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setContentIntent(openApp)
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .addAction(0, getString(R.string.ada_background_hang_up), hangUp)
            .build()
    }

    override fun onDestroy() {
        val current = running
        running = null
        if (current != null && request === current) {
            request = null
            current.lost()
        }
        super.onDestroy()
    }

    private class Request(
        val owner: Any,
        val token: Int,
        val ready: () -> Unit,
        val lost: () -> Unit,
        val hangUp: () -> Unit,
    )

    companion object {
        private const val TAG = "AgyshaAdaCall"
        private const val CHANNEL = "agysha_ada_call"
        private const val NOTIFICATION_ID = 0xADA1
        private const val EXTRA_TOKEN = "adaCallToken"
        private const val HANG_UP = "com.wetcorp.agysha.ADA_HANG_UP"
        // Called only on Android's main thread. No persistent restart or recording.
        private var token = 0
        private var request: Request? = null

        fun begin(
            context: Context,
            owner: Any,
            ready: () -> Unit,
            lost: () -> Unit,
            hangUp: () -> Unit,
        ) {
            if (request?.owner === owner) return
            val current = Request(owner, ++token, ready, lost, hangUp)
            request = current
            try {
                ContextCompat.startForegroundService(
                    context,
                    Intent(context, AdaCallForegroundService::class.java)
                        .putExtra(EXTRA_TOKEN, current.token),
                )
            } catch (e: RuntimeException) {
                Log.w(TAG, "Foreground Ada call unavailable", e)
                if (request === current) request = null
                lost()
            }
        }

        fun end(context: Context, owner: Any) {
            if (request?.owner !== owner) return
            request = null
            context.stopService(Intent(context, AdaCallForegroundService::class.java))
        }
    }
}
