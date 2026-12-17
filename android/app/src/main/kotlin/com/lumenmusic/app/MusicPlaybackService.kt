package com.lumenmusic.app

import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper

/**
 * Keeps the process in the foreground while music plays and receives taps on the
 * notification buttons. All state lives in [PlaybackHub].
 */
class MusicPlaybackService : Service() {
    companion object {
        const val ACTION_PLAY_PAUSE = "com.lumenmusic.action.PLAY_PAUSE"
        const val ACTION_PREV = "com.lumenmusic.action.PREV"
        const val ACTION_NEXT = "com.lumenmusic.action.NEXT"
        const val ACTION_UNLOCK_LYRICS = "com.lumenmusic.action.UNLOCK_LYRICS"
        const val ACTION_TOGGLE_DESKTOP_LYRICS = "com.lumenmusic.action.TOGGLE_DESKTOP_LYRICS"
    }

    private var inForeground = false

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        enterForeground()
        when (intent?.action) {
            ACTION_PLAY_PAUSE -> AppChannels.dispatch("togglePlayPause")
            ACTION_PREV -> AppChannels.dispatch("previous")
            ACTION_NEXT -> AppChannels.dispatch("next")
            ACTION_UNLOCK_LYRICS -> PlaybackHub.unlockDesktopLyrics()
            ACTION_TOGGLE_DESKTOP_LYRICS -> PlaybackHub.toggleDesktopLyrics()
        }
        // After the process was killed there is no player left to resume.
        return START_NOT_STICKY
    }

    private fun enterForeground() {
        if (inForeground) return
        PlaybackNotification.createChannels(this)
        val notification = PlaybackHub.placeholderNotification(this)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    PlaybackHub.NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                )
            } else {
                startForeground(PlaybackHub.NOTIFICATION_ID, notification)
            }
        } catch (_: Throwable) {
            // Android 12+ throws when started from the background by a stale tap.
            stopSelf()
            return
        }
        inForeground = true
        PlaybackHub.onServiceCreated(this)
    }

    /** Callable from any thread. */
    fun shutDown() {
        Handler(Looper.getMainLooper()).post {
            @Suppress("DEPRECATION")
            stopForeground(true)
            stopSelf()
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        if (!PlaybackHub.isPlaying) shutDown()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        PlaybackHub.onServiceDestroyed(this)
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
