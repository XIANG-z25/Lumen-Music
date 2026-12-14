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
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Bundle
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
    @Volatile
    var mediaSessionToken: MediaSession.Token? = null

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
        const val ACTION_UNLOCK_LYRICS = "com.lumenmusic.action.UNLOCK_LYRICS"
        const val ACTION_TOGGLE_DESKTOP_LYRICS = "com.lumenmusic.action.TOGGLE_DESKTOP_LYRICS"
        const val ACTION_REQUEST_FOCUS = "com.lumenmusic.action.REQUEST_FOCUS"
        const val ACTION_ABANDON_FOCUS = "com.lumenmusic.action.ABANDON_FOCUS"
        const val ACTION_STOP = "com.lumenmusic.action.STOP"
        const val EXTRA_FROM_MEDIA_SESSION = "from_media_session"

        private const val CUSTOM_ACTION_TOGGLE_LYRICS = "com.lumenmusic.custom.TOGGLE_DESKTOP_LYRICS"
        private const val CUSTOM_ACTION_UNLOCK_LYRICS = "com.lumenmusic.custom.UNLOCK_DESKTOP_LYRICS"
        private const val CHANNEL_ID = "lumen_music_playback"
        private const val NOTIFICATION_ID = 202612
    }

    private var mediaSession: MediaSession? = null
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val audioManager by lazy {
        getSystemService(Context.AUDIO_SERVICE) as AudioManager
    }
    private var audioFocusRequest: AudioFocusRequest? = null
    private var hasAudioFocus: Boolean = false
    private var pausedByTransientFocusLoss: Boolean = false

    private val focusChangeListener = AudioManager.OnAudioFocusChangeListener { focusChange ->
        when (focusChange) {
            AudioManager.AUDIOFOCUS_GAIN -> {
                hasAudioFocus = true
                AndroidPlaybackBridge.dispatchAction("audioFocusDuck", false)
                if (pausedByTransientFocusLoss) {
                    pausedByTransientFocusLoss = false
                    AndroidPlaybackBridge.dispatchAction("play")
                }
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                AndroidPlaybackBridge.dispatchAction("audioFocusDuck", true)
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                pausedByTransientFocusLoss = isPlaying
                hasAudioFocus = false
                if (isPlaying) {
                    AndroidPlaybackBridge.dispatchAction("pause")
                }
            }
            AudioManager.AUDIOFOCUS_LOSS -> {
                pausedByTransientFocusLoss = false
                hasAudioFocus = false
                if (isPlaying) {
                    AndroidPlaybackBridge.dispatchAction("pause")
                }
                abandonMediaAudioFocus()
            }
        }
    }

    private var currentTitle: String = "Lumen Music"
    private var currentArtist: String = ""
    private var currentAlbum: String = ""
    private var currentCoverUrl: String = ""
    private var cachedBitmap: Bitmap? = null
    private var cachedBitmapUrl: String = ""
    private var isPlaying: Boolean = false
    private var positionMs: Long = 0L
    private var durationMs: Long = 0L
    private var currentLyricLine: String = ""
    private var globalLyricsEnabled: Boolean = false
    private var globalLyricMode: String = "subtitle"
    private var desktopLyricsEnabled: Boolean = false
    private var desktopLyricsLocked: Boolean = false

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
                    requestMediaAudioFocus()
                    AndroidPlaybackBridge.dispatchAction("play")
                }

                override fun onPause() {
                    pausedByTransientFocusLoss = false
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

                override fun onCustomAction(action: String, extras: Bundle?) {
                    when (action) {
                        CUSTOM_ACTION_TOGGLE_LYRICS -> toggleDesktopLyricsFromSystem()
                        CUSTOM_ACTION_UNLOCK_LYRICS -> unlockDesktopLyricsFromSystem()
                    }
                }
            })
            isActive = true
            AndroidPlaybackBridge.mediaSessionToken = sessionToken
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_PLAY_PAUSE -> AndroidPlaybackBridge.dispatchAction("togglePlayPause")
            ACTION_PREV -> AndroidPlaybackBridge.dispatchAction("previous")
            ACTION_NEXT -> AndroidPlaybackBridge.dispatchAction("next")
            ACTION_UNLOCK_LYRICS -> unlockDesktopLyricsFromSystem()
            ACTION_TOGGLE_DESKTOP_LYRICS -> toggleDesktopLyricsFromSystem()
            ACTION_REQUEST_FOCUS -> {
                requestMediaAudioFocus()
            }
            ACTION_ABANDON_FOCUS -> {
                pausedByTransientFocusLoss = false
                abandonMediaAudioFocus()
            }
            ACTION_STOP -> {
                pausedByTransientFocusLoss = false
                abandonMediaAudioFocus()
                FloatingLyricsManager.destroy()
                stopForegroundCompat()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_UPDATE -> {
                currentTitle = intent.getStringExtra("title")?.ifEmpty { "Lumen Music" } ?: "Lumen Music"
                currentArtist = intent.getStringExtra("artist") ?: ""
                currentAlbum = intent.getStringExtra("album") ?: ""
                val coverUrl = intent.getStringExtra("coverUrl") ?: ""
                val wasPlaying = isPlaying
                isPlaying = intent.getBooleanExtra("isPlaying", false)
                if (isPlaying) {
                    pausedByTransientFocusLoss = false
                    if (!wasPlaying || !hasAudioFocus) {
                        requestMediaAudioFocus()
                    }
                }
                positionMs = intent.getLongExtra("positionMs", 0L)
                durationMs = intent.getLongExtra("durationMs", 0L)
                currentLyricLine = intent.getStringExtra("lyricLine") ?: ""
                globalLyricsEnabled = intent.getBooleanExtra("globalLyricsEnabled", false)
                globalLyricMode = intent.getStringExtra("globalLyricMode") ?: "subtitle"
                desktopLyricsEnabled = intent.getBooleanExtra("desktopLyricsEnabled", false)
                desktopLyricsLocked = intent.getBooleanExtra("desktopLyricsLocked", false)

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
        pausedByTransientFocusLoss = false
        abandonMediaAudioFocus()
        mediaSession?.isActive = false
        AndroidPlaybackBridge.mediaSessionToken = null
        mediaSession?.release()
        mediaSession = null
        ioExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun requestMediaAudioFocus(): Boolean {
        if (hasAudioFocus) return true
        val res = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                .build()
            val req = audioFocusRequest ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(attrs)
                .setAcceptsDelayedFocusGain(true)
                .setWillPauseWhenDucked(false)
                .setOnAudioFocusChangeListener(focusChangeListener)
                .build()
                .also { audioFocusRequest = it }
            audioManager.requestAudioFocus(req)
        } else {
            @Suppress("DEPRECATION")
            audioManager.requestAudioFocus(
                focusChangeListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN
            )
        }
        hasAudioFocus = res == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        return hasAudioFocus
    }

    private fun abandonMediaAudioFocus() {
        if (!hasAudioFocus && audioFocusRequest == null) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            audioFocusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
        } else {
            @Suppress("DEPRECATION")
            audioManager.abandonAudioFocus(focusChangeListener)
        }
        hasAudioFocus = false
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
        val hasGlobalLyric = globalLyricsEnabled && currentLyricLine.isNotEmpty()
        val isTitlePriority = hasGlobalLyric && globalLyricMode == "titlePriority"
        val displayTitle = if (isTitlePriority) "♪ $currentLyricLine" else currentTitle
        val displayArtist = if (isTitlePriority) {
            if (currentArtist.isNotEmpty()) "$currentTitle · $currentArtist" else currentTitle
        } else {
            currentArtist
        }
        val metaBuilder = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, displayTitle)
            .putString(MediaMetadata.METADATA_KEY_ARTIST, displayArtist)
            .putString(
                MediaMetadata.METADATA_KEY_ALBUM,
                if (hasGlobalLyric && !isTitlePriority) "♪ $currentLyricLine" else currentAlbum
            )
            .putLong(MediaMetadata.METADATA_KEY_DURATION, durationMs.coerceAtLeast(0L))
        if (hasGlobalLyric && Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            metaBuilder.putString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE, "♪ $currentLyricLine")
        }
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
        val stateBuilder = PlaybackState.Builder()
            .setActions(actions)
            .setState(stateCode, positionMs.coerceAtLeast(0L), if (isPlaying) 1.0f else 0.0f)
            .addCustomAction(
                PlaybackState.CustomAction.Builder(
                    CUSTOM_ACTION_TOGGLE_LYRICS,
                    if (desktopLyricsEnabled) "关闭桌面歌词" else "开启桌面歌词",
                    if (desktopLyricsEnabled) R.drawable.ic_lyrics_on else R.drawable.ic_lyrics_off
                ).build()
            )
        if (desktopLyricsLocked) {
            stateBuilder.addCustomAction(
                PlaybackState.CustomAction.Builder(
                    CUSTOM_ACTION_UNLOCK_LYRICS,
                    "解锁桌面歌词",
                    R.drawable.ic_lyrics_unlock
                ).build()
            )
        }
        session.setPlaybackState(stateBuilder.build())
    }

    private fun unlockDesktopLyricsFromSystem() {
        desktopLyricsLocked = false
        FloatingLyricsManager.setLocked(false)
        AndroidPlaybackBridge.dispatchAction("unlockDesktopLyrics")
        updateSessionMetadataAndState()
        refreshForegroundNotification()
    }

    private fun toggleDesktopLyricsFromSystem() {
        if (desktopLyricsEnabled) {
            desktopLyricsEnabled = false
            desktopLyricsLocked = false
            FloatingLyricsManager.setVisible(this, false)
            AndroidPlaybackBridge.dispatchAction("setDesktopLyricsEnabled", false)
            updateSessionMetadataAndState()
            refreshForegroundNotification()
        } else {
            if (FloatingLyricsManager.hasOverlayPermission(this)) {
                desktopLyricsEnabled = true
                FloatingLyricsManager.setVisible(this, true)
                AndroidPlaybackBridge.dispatchAction("setDesktopLyricsEnabled", true)
                updateSessionMetadataAndState()
                refreshForegroundNotification()
            } else {
                AndroidPlaybackBridge.dispatchAction("setDesktopLyricsEnabled", true)
            }
        }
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

        val toggleLyricsAction = Notification.Action.Builder(
            if (desktopLyricsEnabled) R.drawable.ic_lyrics_on else R.drawable.ic_lyrics_off,
            if (desktopLyricsEnabled) "关闭歌词" else "桌面歌词",
            buildServicePendingIntent(ACTION_TOGGLE_DESKTOP_LYRICS, 5)
        ).build()

        val hasGlobalLyric = globalLyricsEnabled && isPlaying && currentLyricLine.isNotEmpty()
        val isTitlePriority = hasGlobalLyric && globalLyricMode == "titlePriority"
        val notifTitle = if (isTitlePriority) "♪ $currentLyricLine" else currentTitle
        val notifText = when {
            isTitlePriority -> if (currentArtist.isNotEmpty()) "$currentTitle · $currentArtist" else currentTitle
            hasGlobalLyric -> "♪ $currentLyricLine"
            else -> currentArtist.ifEmpty { "Lumen Music" }
        }
        val notifSub = when {
            hasGlobalLyric && !isTitlePriority -> currentArtist.ifEmpty { currentAlbum }.ifEmpty { null }
            else -> currentAlbum.ifEmpty { null }
        }

        builder
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle(notifTitle)
            .setContentText(notifText)
            .setSubText(notifSub)
            .setTicker(if (hasGlobalLyric) currentLyricLine else null)
            .setContentIntent(buildContentPendingIntent())
            .setOngoing(isPlaying)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_TRANSPORT)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(prevAction)
            .addAction(playPauseAction)
            .addAction(nextAction)
            .addAction(toggleLyricsAction)
        if (desktopLyricsLocked) {
            val unlockAction = Notification.Action.Builder(
                R.drawable.ic_lyrics_unlock,
                "解锁歌词",
                buildServicePendingIntent(ACTION_UNLOCK_LYRICS, 4)
            ).build()
            builder.addAction(unlockAction)
        }
        builder.setStyle(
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
