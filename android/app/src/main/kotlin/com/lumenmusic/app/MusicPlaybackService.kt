package com.lumenmusic.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import io.flutter.plugin.common.MethodChannel
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

object AndroidPlaybackBridge {
    private val mainHandler = Handler(Looper.getMainLooper())
    @Volatile
    var mediaChannel: MethodChannel? = null

    fun dispatchAction(method: String, arg: Any? = null) {
        val ch = mediaChannel ?: return
        mainHandler.post {
            ch.invokeMethod(method, arg)
        }
    }
}

class MusicPlaybackService : Service() {
    companion object {
        const val ACTION_UPDATE = "com.lumenmusic.action.UPDATE"
        const val ACTION_PLAY_PAUSE = "com.lumenmusic.action.PLAY_PAUSE"
        const val ACTION_PREV = "com.lumenmusic.action.PREV"
        const val ACTION_NEXT = "com.lumenmusic.action.NEXT"
        const val ACTION_STOP = "com.lumenmusic.action.STOP"
        const val EXTRA_FROM_MEDIA_SESSION = "from_media_session"

        private const val CHANNEL_ID = "lumen_music_playback"
        private const val NOTIFICATION_ID = 202612
    }

    private var mediaSession: MediaSession? = null
    private val ioExecutor = Executors.newSingleThreadExecutor()

    private var currentTitle: String = "Lumen Music"
    private var currentArtist: String = ""
    private var currentAlbum: String = ""
    private var currentCoverUrl: String = ""
    private var cachedBitmap: Bitmap? = null
    private var cachedBitmapUrl: String = ""
    private var isPlaying: Boolean = false
    private var positionMs: Long = 0L
    private var durationMs: Long = 0L

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        mediaSession = MediaSession(this, "LumenMusicSession").apply {
            @Suppress("DEPRECATION")
            setFlags(
                MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or
                    MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS
            )
            setSessionActivity(buildContentPendingIntent())
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() {
                    AndroidPlaybackBridge.dispatchAction("play")
                }

                override fun onPause() {
                    AndroidPlaybackBridge.dispatchAction("pause")
                }

                override fun onSkipToNext() {
                    AndroidPlaybackBridge.dispatchAction("next")
                }

                override fun onSkipToPrevious() {
                    AndroidPlaybackBridge.dispatchAction("previous")
                }

                override fun onSeekTo(pos: Long) {
                    AndroidPlaybackBridge.dispatchAction("seekTo", pos)
                }
            })
            isActive = true
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_PLAY_PAUSE -> AndroidPlaybackBridge.dispatchAction("togglePlayPause")
            ACTION_PREV -> AndroidPlaybackBridge.dispatchAction("previous")
            ACTION_NEXT -> AndroidPlaybackBridge.dispatchAction("next")
            ACTION_STOP -> {
                stopForegroundCompat()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_UPDATE -> {
                currentTitle = intent.getStringExtra("title")?.ifEmpty { "Lumen Music" } ?: "Lumen Music"
                currentArtist = intent.getStringExtra("artist") ?: ""
                currentAlbum = intent.getStringExtra("album") ?: ""
                val coverUrl = intent.getStringExtra("coverUrl") ?: ""
                isPlaying = intent.getBooleanExtra("isPlaying", false)
                positionMs = intent.getLongExtra("positionMs", 0L)
                durationMs = intent.getLongExtra("durationMs", 0L)

                updateSessionMetadataAndState()
                refreshForegroundNotification()

                if (coverUrl != currentCoverUrl) {
                    currentCoverUrl = coverUrl
                    if (coverUrl.startsWith("http")) {
                        loadCoverArtAsync(coverUrl)
                    } else {
                        cachedBitmap = null
                        cachedBitmapUrl = ""
                    }
                }
            }
        }
        return START_STICKY
    }

    override fun onDestroy() {
        mediaSession?.isActive = false
        mediaSession?.release()
        mediaSession = null
        ioExecutor.shutdownNow()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onTaskRemoved(rootIntent: Intent?) {
        if (!isPlaying) {
            stopForegroundCompat()
            stopSelf()
        }
        super.onTaskRemoved(rootIntent)
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "音乐播放控制",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "展示当前播放歌曲与后台控制按钮"
                setShowBadge(false)
            }
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.createNotificationChannel(channel)
        }
    }

    private fun updateSessionMetadataAndState() {
        val session = mediaSession ?: return
        val metaBuilder = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, currentTitle)
            .putString(MediaMetadata.METADATA_KEY_ARTIST, currentArtist)
            .putString(MediaMetadata.METADATA_KEY_ALBUM, currentAlbum)
            .putLong(MediaMetadata.METADATA_KEY_DURATION, durationMs.coerceAtLeast(0L))
        if (cachedBitmapUrl == currentCoverUrl && cachedBitmap != null) {
            metaBuilder.putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, cachedBitmap)
        }
        session.setMetadata(metaBuilder.build())

        val actions = PlaybackState.ACTION_PLAY or
            PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or
            PlaybackState.ACTION_SKIP_TO_NEXT or
            PlaybackState.ACTION_SKIP_TO_PREVIOUS or
            PlaybackState.ACTION_SEEK_TO
        val stateCode = if (isPlaying) {
            PlaybackState.STATE_PLAYING
        } else {
            PlaybackState.STATE_PAUSED
        }
        val playbackState = PlaybackState.Builder()
            .setActions(actions)
            .setState(stateCode, positionMs.coerceAtLeast(0L), if (isPlaying) 1.0f else 0.0f)
            .build()
        session.setPlaybackState(playbackState)
    }

    private fun buildServicePendingIntent(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(this, MusicPlaybackService::class.java).apply {
            this.action = action
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        return PendingIntent.getService(this, requestCode, intent, flags)
    }

    private fun buildContentPendingIntent(): PendingIntent {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            action = Intent.ACTION_MAIN
            addCategory(Intent.CATEGORY_LAUNCHER)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(EXTRA_FROM_MEDIA_SESSION, true)
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        return PendingIntent.getActivity(this, 100, launchIntent, flags)
    }

    private fun refreshForegroundNotification() {
        val session = mediaSession ?: return
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        val prevAction = Notification.Action.Builder(
            android.R.drawable.ic_media_previous,
            "上一首",
            buildServicePendingIntent(ACTION_PREV, 1)
        ).build()
        val playPauseAction = Notification.Action.Builder(
            if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
            if (isPlaying) "暂停" else "播放",
            buildServicePendingIntent(ACTION_PLAY_PAUSE, 2)
        ).build()
        val nextAction = Notification.Action.Builder(
            android.R.drawable.ic_media_next,
            "下一首",
            buildServicePendingIntent(ACTION_NEXT, 3)
        ).build()

        builder
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle(currentTitle)
            .setContentText(currentArtist.ifEmpty { "Lumen Music" })
            .setSubText(currentAlbum.ifEmpty { null })
            .setContentIntent(buildContentPendingIntent())
            .setOngoing(isPlaying)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_TRANSPORT)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(prevAction)
            .addAction(playPauseAction)
            .addAction(nextAction)
            .setStyle(
                Notification.MediaStyle()
                    .setMediaSession(session.sessionToken)
                    .setShowActionsInCompactView(0, 1, 2)
            )

        if (cachedBitmapUrl == currentCoverUrl && cachedBitmap != null) {
            builder.setLargeIcon(cachedBitmap)
        }

        val notification = builder.build()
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

    private fun loadCoverArtAsync(url: String) {
        ioExecutor.execute {
            try {
                val secureUrl = url.replaceFirst("http://", "https://")
                val conn = (URL(secureUrl).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 6000
                    readTimeout = 6000
                    setRequestProperty(
                        "User-Agent",
                        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/130.0.0.0"
                    )
                    setRequestProperty("Referer", "https://music.163.com/")
                }
                conn.inputStream.use { stream ->
                    val bmp = BitmapFactory.decodeStream(stream)
                    if (bmp != null) {
                        val scaled = if (bmp.width > 512 || bmp.height > 512) {
                            Bitmap.createScaledBitmap(bmp, 320, 320, true)
                        } else {
                            bmp
                        }
                        Handler(Looper.getMainLooper()).post {
                            if (currentCoverUrl == url) {
                                cachedBitmap = scaled
                                cachedBitmapUrl = url
                                updateSessionMetadataAndState()
                                refreshForegroundNotification()
                            }
                        }
                    }
                }
                conn.disconnect()
            } catch (_: Throwable) {
            }
        }
    }
}
