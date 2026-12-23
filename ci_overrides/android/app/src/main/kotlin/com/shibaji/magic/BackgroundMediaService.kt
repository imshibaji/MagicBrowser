package com.shibaji.magic

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat

/**
 * Foreground mediaPlayback service that keeps Magic Browser audio playing
 * continuously when minimized or with the screen off (for any website or
 * local downloaded media), with Play/Pause and Stop notification actions.
 */
class BackgroundMediaService : Service() {
    companion object {
        const val CHANNEL_ID = "magic_browser_bg_media"
        const val NOTIFICATION_ID = 4201
        const val ACTION_START = "com.shibaji.magic.MEDIA_START"
        const val ACTION_UPDATE = "com.shibaji.magic.MEDIA_UPDATE"
        const val ACTION_STOP = "com.shibaji.magic.MEDIA_STOP"
        const val ACTION_TOGGLE_PLAY = "com.shibaji.magic.MEDIA_TOGGLE_PLAY"
        const val EXTRA_TITLE = "extra_title"
        const val EXTRA_SUBTITLE = "extra_subtitle"
        const val EXTRA_IS_PLAYING = "extra_is_playing"

        @Volatile
        var isRunning: Boolean = false

        var onRemoteAction: ((String) -> Unit)? = null
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var currentTitle: String = "Magic Browser"
    private var currentSubtitle: String = "Playing in background"
    private var currentPlaying: Boolean = true

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                onRemoteAction?.invoke("stop")
                releaseWakeLock()
                isRunning = false
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    stopForeground(STOP_FOREGROUND_REMOVE)
                } else {
                    @Suppress("DEPRECATION")
                    stopForeground(true)
                }
                stopSelf()
                return START_NOT_STICKY
            }

            ACTION_TOGGLE_PLAY -> {
                currentPlaying = !currentPlaying
                onRemoteAction?.invoke(if (currentPlaying) "play" else "pause")
                updateNotification()
                return START_STICKY
            }

            ACTION_UPDATE -> {
                currentTitle = intent.getStringExtra(EXTRA_TITLE) ?: currentTitle
                currentSubtitle = intent.getStringExtra(EXTRA_SUBTITLE) ?: currentSubtitle
                currentPlaying = intent.getBooleanExtra(EXTRA_IS_PLAYING, currentPlaying)
                if (isRunning) {
                    updateNotification()
                } else {
                    promoteToForeground()
                }
                return START_STICKY
            }

            ACTION_START -> {
                currentTitle = intent.getStringExtra(EXTRA_TITLE) ?: "Magic Browser"
                currentSubtitle = intent.getStringExtra(EXTRA_SUBTITLE) ?: "Playing in background"
                currentPlaying = intent.getBooleanExtra(EXTRA_IS_PLAYING, true)
                acquireWakeLock()
                promoteToForeground()
                return START_STICKY
            }
        }
        return START_NOT_STICKY
    }

    private fun promoteToForeground() {
        val notification = buildNotification()
        isRunning = true
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun updateNotification() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(NOTIFICATION_ID, buildNotification())
    }

    private fun buildNotification(): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPending = PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val toggleIntent = Intent(this, BackgroundMediaService::class.java).apply {
            action = ACTION_TOGGLE_PLAY
        }
        val togglePending = PendingIntent.getService(
            this,
            1,
            toggleIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val stopIntent = Intent(this, BackgroundMediaService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPending = PendingIntent.getService(
            this,
            2,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val playLabel = if (currentPlaying) "Pause" else "Play"
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(currentTitle)
            .setContentText(currentSubtitle)
            .setContentIntent(openPending)
            .setOngoing(currentPlaying)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .addAction(
                if (currentPlaying) android.R.drawable.ic_media_pause
                else android.R.drawable.ic_media_play,
                playLabel,
                togglePending
            )
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "Stop", stopPending)
            .build()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Background Media Playback",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Keeps audio playing when Magic Browser is minimized or screen is off"
            }
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.createNotificationChannel(channel)
        }
    }

    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "MagicBrowser::BgMediaWakeLock"
        ).apply {
            setReferenceCounted(false)
            acquire(6 * 60 * 60 * 1000L) // max 6h safety timeout
        }
    }

    private fun releaseWakeLock() {
        if (wakeLock?.isHeld == true) {
            wakeLock?.release()
        }
        wakeLock = null
    }

    override fun onDestroy() {
        releaseWakeLock()
        isRunning = false
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
