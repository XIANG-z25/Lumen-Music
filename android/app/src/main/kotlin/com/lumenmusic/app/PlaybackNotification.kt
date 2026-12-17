package com.lumenmusic.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.media.session.MediaSession
import android.os.Build

/** What the notification shows. Equal models need no new notification. */
data class NotificationModel(
    val title: String,
    val text: String,
    val subText: String = "",
    val ticker: String = "",
    val cover: Bitmap? = null,
    val playing: Boolean = false,
    val lyricsEnabled: Boolean = false,
    val lyricsLocked: Boolean = false,
    /** Without controls the system shows no player for it, only a plain line. */
    val controls: Boolean = true
)

object PlaybackNotification {
    private const val CHANNEL_ID = "lumen_music_playback"

    /** Separate, so that blocking it in the system settings leaves the player alone. */
    const val QUIET_CHANNEL_ID = "lumen_music_background"

    // Creating one is a round trip to the system server, so they are kept.
    private val actionIntents = HashMap<String, PendingIntent>()

    fun createChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "音乐播放控制",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "展示当前播放歌曲与后台控制按钮"
            setShowBadge(false)
        }
        val quiet = NotificationChannel(
            QUIET_CHANNEL_ID,
            "后台播放提示",
            NotificationManager.IMPORTANCE_MIN
        ).apply {
            description = "关闭「通知栏播放控件」后留下的一行提示。在这里关掉它不影响播放"
            setShowBadge(false)
        }
        context.getSystemService(NotificationManager::class.java)
            ?.createNotificationChannels(listOf(channel, quiet))
    }

    fun contentIntent(context: Context): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            action = Intent.ACTION_MAIN
            addCategory(Intent.CATEGORY_LAUNCHER)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(MainActivity.EXTRA_FROM_MEDIA_SESSION, true)
        }
        return PendingIntent.getActivity(
            context,
            100,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    fun build(
        context: Context,
        model: NotificationModel,
        token: MediaSession.Token
    ): Notification {
        val app = context.applicationContext
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(app, if (model.controls) CHANNEL_ID else QUIET_CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(app)
        }
        builder
            .setSmallIcon(app.applicationInfo.icon)
            .setContentTitle(model.title)
            .setContentText(model.text)
            .setSubText(model.subText.ifEmpty { null })
            .setTicker(model.ticker.ifEmpty { null })
            .setContentIntent(synchronizedIntent("content") { contentIntent(app) })
            .setOngoing(model.playing)
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
        if (!model.controls) {
            return builder.setCategory(Notification.CATEGORY_SERVICE).build()
        }
        builder
            .setCategory(Notification.CATEGORY_TRANSPORT)
            .addAction(
                action(app, android.R.drawable.ic_media_previous, "上一首", MusicPlaybackService.ACTION_PREV)
            )
            .addAction(
                action(
                    app,
                    if (model.playing) android.R.drawable.ic_media_pause
                    else android.R.drawable.ic_media_play,
                    if (model.playing) "暂停" else "播放",
                    MusicPlaybackService.ACTION_PLAY_PAUSE
                )
            )
            .addAction(
                action(app, android.R.drawable.ic_media_next, "下一首", MusicPlaybackService.ACTION_NEXT)
            )
            .addAction(
                action(
                    app,
                    if (model.lyricsEnabled) R.drawable.ic_lyrics_on else R.drawable.ic_lyrics_off,
                    if (model.lyricsEnabled) "关闭歌词" else "桌面歌词",
                    MusicPlaybackService.ACTION_TOGGLE_DESKTOP_LYRICS
                )
            )
        if (model.lyricsLocked) {
            builder.addAction(
                action(
                    app,
                    R.drawable.ic_lyrics_unlock,
                    "解锁歌词",
                    MusicPlaybackService.ACTION_UNLOCK_LYRICS
                )
            )
        }
        builder.setStyle(
            Notification.MediaStyle()
                .setMediaSession(token)
                .setShowActionsInCompactView(0, 1, 2)
        )
        model.cover?.let { builder.setLargeIcon(it) }
        return builder.build()
    }

    private fun action(
        app: Context,
        icon: Int,
        title: String,
        serviceAction: String
    ): Notification.Action {
        val intent = synchronizedIntent(serviceAction) {
            PendingIntent.getService(
                app,
                0,
                Intent(app, MusicPlaybackService::class.java).setAction(serviceAction),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }
        @Suppress("DEPRECATION")
        return Notification.Action.Builder(icon, title, intent).build()
    }

    private fun synchronizedIntent(key: String, create: () -> PendingIntent): PendingIntent =
        synchronized(actionIntents) { actionIntents.getOrPut(key, create) }
}
