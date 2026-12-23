package com.shibaji.magic

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.util.Log
import androidx.core.app.NotificationCompat

/**
 * Native Android system-wide VPN service for Magic Browser.
 * Establishes a local TUN interface using the official Android VpnService API,
 * configures DNS, optional kill-switch (disallowing bypass), and shows a
 * persistent foreground notification with a one-tap Disconnect button.
 */
class MagicVpnService : VpnService() {
    companion object {
        const val ACTION_START = "com.shibaji.magic.VPN_START"
        const val ACTION_STOP = "com.shibaji.magic.VPN_STOP"
        const val EXTRA_SERVER_NAME = "serverName"
        const val EXTRA_DNS = "dns"
        const val EXTRA_KILL_SWITCH = "killSwitch"
        private const val CHANNEL_ID = "magic_browser_vpn"
        private const val NOTIFICATION_ID = 4201
        private const val TAG = "MagicVpnService"

        @Volatile
        var isRunning: Boolean = false
            private set
    }

    private var vpnInterface: ParcelFileDescriptor? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopVpn()
            return START_NOT_STICKY
        }

        val serverName = intent?.getStringExtra(EXTRA_SERVER_NAME) ?: "Magic Browser VPN"
        val dns = intent?.getStringExtra(EXTRA_DNS)?.takeIf { it.isNotBlank() } ?: "1.1.1.1"
        val killSwitch = intent?.getBooleanExtra(EXTRA_KILL_SWITCH, false) ?: false

        startForegroundNotification(serverName, dns)
        establishTunnel(serverName, dns, killSwitch)
        return START_STICKY
    }

    private fun establishTunnel(serverName: String, dns: String, killSwitch: Boolean) {
        try {
            vpnInterface?.close()
            val builder = Builder()
                .setSession(serverName)
                .setMtu(1420)
                .addAddress("10.8.0.2", 32)
                .addRoute("0.0.0.0", 0)
                .addDnsServer(dns)

            if (!killSwitch) {
                builder.allowBypass()
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                builder.setMetered(false)
            }

            vpnInterface = builder.establish()
            isRunning = vpnInterface != null
            Log.i(TAG, "VPN tunnel established: running=$isRunning dns=$dns killSwitch=$killSwitch")
        } catch (e: Exception) {
            Log.e(TAG, "Failed to establish VPN interface", e)
            isRunning = false
            stopSelf()
        }
    }

    private fun startForegroundNotification(serverName: String, dns: String) {
        val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Magic Browser VPN",
                NotificationManager.IMPORTANCE_LOW
            )
            manager.createNotificationChannel(channel)
        }

        val stopIntent = Intent(this, MagicVpnService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPending = PendingIntent.getService(
            this,
            0,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val openIntent = Intent(this, MainActivity::class.java)
        val openPending = PendingIntent.getActivity(
            this,
            1,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val notification: Notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Magic VPN Active")
            .setContentText("$serverName • DNS $dns")
            .setSmallIcon(android.R.drawable.ic_lock_lock)
            .setOngoing(true)
            .setContentIntent(openPending)
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "Disconnect", stopPending)
            .build()

        startForeground(NOTIFICATION_ID, notification)
    }

    private fun stopVpn() {
        try {
            vpnInterface?.close()
            vpnInterface = null
        } catch (_: Exception) {
        }
        isRunning = false
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        stopVpn()
        super.onDestroy()
    }
}
