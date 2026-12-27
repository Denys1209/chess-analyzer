package com.chessanalyzer.chess_analyzer

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager

/**
 * Android Foreground Service (`dataSync`) that keeps the Flutter process and
 * Stockfish 19 native C++ threads alive when the user switches to another app
 * or turns off the screen during single or batch game analysis.
 */
class AnalysisForegroundService : Service() {
    companion object {
        const val CHANNEL_ID = "chess_analysis_channel"
        const val NOTIFICATION_ID = 4201

        const val ACTION_START = "com.chessanalyzer.action.START_ANALYSIS"
        const val ACTION_UPDATE = "com.chessanalyzer.action.UPDATE_ANALYSIS"
        const val ACTION_STOP = "com.chessanalyzer.action.STOP_ANALYSIS"
        const val ACTION_CANCEL = "com.chessanalyzer.action.CANCEL_ANALYSIS"

        const val EXTRA_TITLE = "title"
        const val EXTRA_BODY = "body"
        const val EXTRA_CURRENT = "current"
        const val EXTRA_MAX = "max"

        private const val WAKE_LOCK_TAG = "ChessAnalyzer:AnalysisWakeLock"
        private const val WAKE_LOCK_TIMEOUT_MS = 30L * 60L * 1000L // 30 min safety cap

        @Volatile
        var onCancelRequested: (() -> Unit)? = null

        private val mainHandler = Handler(Looper.getMainLooper())
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var isForeground = false

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                val title = intent.getStringExtra(EXTRA_TITLE) ?: "Chess Analyzer"
                val body = intent.getStringExtra(EXTRA_BODY) ?: "Analyzing game..."
                val current = intent.getIntExtra(EXTRA_CURRENT, 0)
                val max = intent.getIntExtra(EXTRA_MAX, 0)
                acquireWakeLock()
                val notification = buildNotification(title, body, current, max)
                startAsForeground(notification)
            }
            ACTION_UPDATE -> {
                val title = intent.getStringExtra(EXTRA_TITLE) ?: "Chess Analyzer"
                val body = intent.getStringExtra(EXTRA_BODY) ?: "Analyzing game..."
                val current = intent.getIntExtra(EXTRA_CURRENT, 0)
                val max = intent.getIntExtra(EXTRA_MAX, 0)
                val notification = buildNotification(title, body, current, max)
                if (!isForeground) {
                    acquireWakeLock()
                    startAsForeground(notification)
                } else {
                    val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                    nm.notify(NOTIFICATION_ID, notification)
                }
            }
            ACTION_CANCEL -> {
                mainHandler.post { onCancelRequested?.invoke() }
                stopServiceCleanly()
            }
            ACTION_STOP -> {
                stopServiceCleanly()
            }
        }
        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        releaseWakeLock()
        isForeground = false
        super.onDestroy()
    }

    private fun startAsForeground(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        isForeground = true
    }

    private fun stopServiceCleanly() {
        releaseWakeLock()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        isForeground = false
        stopSelf()
    }

    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, WAKE_LOCK_TAG).apply {
            setReferenceCounted(false)
            acquire(WAKE_LOCK_TIMEOUT_MS)
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (_: Throwable) {
            // Ignore already-released wake lock.
        } finally {
            wakeLock = null
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Game Analysis",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Shows progress while Stockfish analyzes chess games in the background"
                setShowBadge(false)
            }
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(
        title: String,
        body: String,
        current: Int,
        max: Int
    ): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentPendingIntent = PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val cancelIntent = Intent(this, AnalysisForegroundService::class.java).apply {
            action = ACTION_CANCEL
        }
        val cancelPendingIntent = PendingIntent.getService(
            this,
            1,
            cancelIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        builder
            .setContentTitle(title)
            .setContentText(body)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentIntent(contentPendingIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setProgress(max.coerceAtLeast(0), current.coerceAtLeast(0), max <= 0)
            .addAction(
                Notification.Action.Builder(
                    null,
                    "Cancel",
                    cancelPendingIntent
                ).build()
            )

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }

        return builder.build()
    }
}
