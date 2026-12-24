package com.islamws.all_in_one

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/// Keeps the app awake while YouTube Music plays in the app, so the song goes
/// on when the app is left or the screen is locked. Shows a notification with
/// Play/Pause and Stop.
class KeepAliveService : Service() {
    companion object {
        const val CHANNEL = "yt_music_bg2"
        const val ID = 4207
        /// Set by MainActivity: "toggle" or "stop" from the notification.
        var onAction: ((String) -> Unit)? = null

        fun update(ctx: Context, title: String, artist: String, playing: Boolean) {
            val i = Intent(ctx, KeepAliveService::class.java)
                .putExtra("title", title).putExtra("artist", artist).putExtra("playing", playing)
            try {
                if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
            } catch (e: Exception) {
                // Android 12+ refuses foreground-service starts from the
                // background (a song change with the screen off). The
                // service is already foreground then; a plain start just
                // refreshes its notification and locks.
                try { ctx.startService(i) } catch (e2: Exception) { }
            }
        }

        fun stop(ctx: Context) {
            ctx.stopService(Intent(ctx, KeepAliveService::class.java))
        }
    }

    private var wake: PowerManager.WakeLock? = null
    private var wifi: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            "toggle" -> { onAction?.invoke("toggle"); return START_NOT_STICKY }
            "stop" -> {
                onAction?.invoke("stop")
                stopSelf()
                return START_NOT_STICKY
            }
        }
        val title = intent?.getStringExtra("title")?.takeIf { it.isNotBlank() } ?: "YouTube Music"
        val artist = intent?.getStringExtra("artist") ?: ""
        val playing = intent?.getBooleanExtra("playing", true) ?: true
        val n = build(title, artist, playing)
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        } else {
            startForeground(ID, n)
        }
        if (playing) hold() else release()
        return START_NOT_STICKY
    }

    private fun build(title: String, artist: String, playing: Boolean): Notification {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(CHANNEL) == null) {
            // Normal importance but silent, like the music channel: Honor
            // hides "low" notifications from the status bar/lock screen,
            // which made the keep-alive look dead even while it ran.
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "YouTube Music",
                NotificationManager.IMPORTANCE_DEFAULT).apply {
                setShowBadge(false)
                setSound(null, null)
                enableVibration(false)
            })
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
        val open = packageManager.getLaunchIntentForPackage(packageName)
            ?.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
        val openPi = open?.let { PendingIntent.getActivity(this, 0, it, flags) }
        val togglePi = PendingIntent.getService(this, 1,
            Intent(this, KeepAliveService::class.java).setAction("toggle"), flags)
        val stopPi = PendingIntent.getService(this, 2,
            Intent(this, KeepAliveService::class.java).setAction("stop"), flags)
        var icon = resources.getIdentifier("ic_stat_music", "drawable", packageName)
        if (icon == 0) icon = android.R.drawable.ic_media_play
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL)
                else @Suppress("DEPRECATION") Notification.Builder(this)
        b.setSmallIcon(icon)
            .setContentTitle(title)
            .setContentText(if (artist.isNotBlank()) artist else "YouTube Music")
            .setOngoing(playing)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(Notification.Action.Builder(
                if (playing) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
                if (playing) "Pause" else "Play", togglePi).build())
            .addAction(Notification.Action.Builder(
                android.R.drawable.ic_menu_close_clear_cancel, "Stop", stopPi).build())
        if (openPi != null) b.setContentIntent(openPi)
        if (Build.VERSION.SDK_INT >= 24) b.setStyle(Notification.MediaStyle().setShowActionsInCompactView(0, 1))
        return b.build()
    }

    @Suppress("DEPRECATION")
    private fun hold() {
        // Re-acquire after the timed lock expires instead of trusting a
        // stale non-null reference (long screen-off sessions went to
        // sleep once the first six hours, or a release, had passed).
        if (wake?.isHeld != true) {
            wake = (getSystemService(Context.POWER_SERVICE) as PowerManager)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "AllInOne:ytmusic").apply {
                    setReferenceCounted(false)
                    acquire(6 * 60 * 60 * 1000L)
                }
        }
        if (wifi?.isHeld != true) {
            try {
                val mode = if (Build.VERSION.SDK_INT >= 29) WifiManager.WIFI_MODE_FULL_LOW_LATENCY
                           else WifiManager.WIFI_MODE_FULL_HIGH_PERF
                wifi = (applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager)
                    .createWifiLock(mode, "AllInOne:ytmusic").apply {
                        setReferenceCounted(false)
                        acquire()
                    }
            } catch (e: Exception) { }
        }
    }

    private fun release() {
        try { wake?.release() } catch (e: Exception) { }
        try { wifi?.release() } catch (e: Exception) { }
        wake = null
        wifi = null
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // The app was swiped away: the page is gone, so is the music.
        stopSelf()
    }

    override fun onDestroy() {
        release()
        super.onDestroy()
    }
}
