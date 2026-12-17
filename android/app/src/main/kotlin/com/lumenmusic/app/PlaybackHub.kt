package com.lumenmusic.app

import android.app.Notification
import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.Rating
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.os.PowerManager
import android.os.SystemClock

/**
 * Publishes the current song to the system: media session, notification,
 * floating lyrics and the vivo media card.
 *
 * Everything runs on its own thread, because the platform main thread is also
 * Flutter's UI thread. Nothing is sent unless it changed, and nothing is
 * scheduled while the screen is off.
 */
object PlaybackHub {
    const val NOTIFICATION_ID = 202612

    private const val CUSTOM_ACTION_TOGGLE_LYRICS = "com.lumenmusic.custom.TOGGLE_DESKTOP_LYRICS"
    private const val CUSTOM_ACTION_UNLOCK_LYRICS = "com.lumenmusic.custom.UNLOCK_DESKTOP_LYRICS"
    private const val LOADING_WAKE_LOCK_MS = 45_000L
    private const val MAX_COVER_PX = 480

    private val handler =
        Handler(HandlerThread("lumen-playback").apply { start() }.looper)

    /** Safe to read from any thread. */
    @Volatile
    var sessionToken: MediaSession.Token? = null
        private set

    @Volatile
    var isPlaying = false
        private set

    /** Mirrors [NowPlaying.notificationControls] for [placeholderNotification]. */
    @Volatile
    private var notificationControls = true

    /** Told which browsable list changed. Set by [MediaBrowseService]. */
    @Volatile
    var onListChanged: ((String) -> Unit)? = null

    // Set once by ensureSession(), which any thread may call.
    @Volatile
    private lateinit var app: Context

    @Volatile
    private var session: MediaSession? = null

    // Everything below belongs to the hub thread.
    private var service: MusicPlaybackService? = null
    private var serviceRequested = false
    private var now = NowPlaying()
    private var point = PlaybackPoint.ZERO
    private var lyricIndex = -1
    private var screenOn = true
    private var cover: Bitmap? = null
    private var coverPath: String? = null

    private var shownNotification: NotificationModel? = null
    private var shownState: StateModel? = null
    private var shownMetadata: MetadataModel? = null
    private var metadataPushedAt = 0L
    private var trackStartedAt = 0L

    // ---------------------------------------------------------------------
    // Entry points, callable from any thread
    // ---------------------------------------------------------------------

    fun update(context: Context, message: Map<*, *>) {
        ensureSession(context)
        val position = (message["positionMs"] as? Number)?.toLong() ?: 0L
        val receivedAt = SystemClock.elapsedRealtime()
        handler.post {
            val next = NowPlaying.fromMap(message, now)
            val advancing = next.isPlaying && !next.isBuffering
            val waited = if (advancing) SystemClock.elapsedRealtime() - receivedAt else 0L
            apply(next, PlaybackPoint(position + waited, advancing))
        }
    }

    fun requestFocus(context: Context) {
        ensureSession(context)
        handler.post { requestMediaAudioFocus() }
    }

    fun abandonFocus() {
        handler.post {
            pausedByTransientFocusLoss = false
            abandonMediaAudioFocus()
        }
    }

    /** Creates the session so that a media browser can connect to it. */
    @Synchronized
    fun ensureSession(context: Context): MediaSession.Token {
        sessionToken?.let { return it }
        app = context.applicationContext
        val created = MediaSession(app, "LumenMusicSession").apply {
            @Suppress("DEPRECATION")
            setFlags(
                MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or
                    MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS
            )
            setSessionActivity(PlaybackNotification.contentIntent(app))
            setRatingType(Rating.RATING_HEART)
            setCallback(SessionCallback, handler)
        }
        session = created
        sessionToken = created.sessionToken
        return created.sessionToken
    }

    fun stop() {
        handler.post { stopInternal() }
    }

    fun toggleDesktopLyrics() {
        handler.post { toggleDesktopLyricsInternal() }
    }

    fun unlockDesktopLyrics() {
        handler.post {
            FloatingLyricsManager.setLocked(false)
            AppChannels.dispatch("unlockDesktopLyrics")
            apply(now.copy(desktopLyricsLocked = false), point)
        }
    }

    fun onServiceCreated(created: MusicPlaybackService) {
        handler.post {
            service = created
            shownNotification = null
            screenOn = app.getSystemService(PowerManager::class.java)?.isInteractive != false
            registerScreenReceiver()
            session?.isActive = true
            refresh()
        }
    }

    fun onServiceDestroyed(destroyed: MusicPlaybackService) {
        handler.post {
            serviceRequested = false
            if (service !== destroyed) return@post
            service = null
            handler.removeCallbacks(lyricTick)
            handler.removeCallbacks(vivoLyricsTick)
            unregisterScreenReceiver()
            pausedByTransientFocusLoss = false
            abandonMediaAudioFocus()
            releaseLoadingWakeLock()
            session?.isActive = false
        }
    }

    // ---------------------------------------------------------------------
    // Applying a new state
    // ---------------------------------------------------------------------

    private fun apply(next: NowPlaying, nextPoint: PlaybackPoint) {
        val previous = now
        val trackChanged = next.mediaId != previous.mediaId
        now = next
        point = nextPoint
        isPlaying = next.isPlaying
        notificationControls = next.notificationControls
        if (trackChanged) trackStartedAt = SystemClock.elapsedRealtime()
        if (trackChanged || next.coverPath != coverPath) loadCover(next.coverPath)

        if (next.isPlaying) {
            pausedByTransientFocusLoss = false
            if (!previous.isPlaying || !hasAudioFocus) requestMediaAudioFocus()
        }
        if (next.isBuffering) {
            // Audio is silent while a song loads, so nothing else keeps the CPU up
            // and the next song would not start until the screen is turned on.
            if (trackChanged || !previous.isBuffering) holdLoadingWakeLock()
        } else {
            releaseLoadingWakeLock()
        }
        if (next.isPlaying || next.isBuffering) startService()

        FloatingLyricsManager.setNowPlaying(next, nextPoint)
        refresh()

        if (next.queueRevision != previous.queueRevision) {
            onListChanged?.invoke(MediaBrowseService.LIST_QUEUE)
        }
        if (next.favoriteRevision != previous.favoriteRevision) {
            onListChanged?.invoke(MediaBrowseService.LIST_FAVORITE)
        }
        if (next.localRevision != previous.localRevision) {
            onListChanged?.invoke(MediaBrowseService.LIST_LOCAL)
        }
    }

    /** Brings every output up to date; each one skips itself when unchanged. */
    private fun refresh() {
        if (!now.hasSong) return
        lyricIndex = now.lyrics.indexAt(point.now())
        pushState()
        pushMetadataWhenDue()
        pushNotification()
        scheduleLyricTick()
        scheduleVivoLyrics()
    }

    private val lyricTick = Runnable {
        lyricIndex = now.lyrics.indexAt(point.now())
        pushMetadataWhenDue()
        pushNotification()
        scheduleLyricTick()
    }

    private fun scheduleLyricTick() {
        handler.removeCallbacks(lyricTick)
        if (!screenOn || service == null || !point.advancing || !showsLyricLines()) return
        val delay = now.lyrics.millisToNextLine(point.now()) ?: return
        handler.postDelayed(lyricTick, delay.coerceAtLeast(1L) + 10L)
    }

    private fun startService() {
        if (service != null || serviceRequested) return
        val intent = Intent(app, MusicPlaybackService::class.java)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                app.startForegroundService(intent)
            } else {
                app.startService(intent)
            }
            serviceRequested = true
        } catch (_: Throwable) {
            // Android 12+ refuses this from the background; playback still works.
        }
    }

    private fun stopInternal() {
        pausedByTransientFocusLoss = false
        abandonMediaAudioFocus()
        FloatingLyricsManager.destroy()
        service?.shutDown()
    }

    private fun toggleDesktopLyricsInternal() {
        val enable = !now.desktopLyricsEnabled
        AppChannels.dispatch("setDesktopLyricsEnabled", enable)
        // Without the permission Dart opens the system settings instead.
        if (enable && !FloatingLyricsManager.hasOverlayPermission(app)) return
        FloatingLyricsManager.setVisible(app, enable)
        apply(
            now.copy(
                desktopLyricsEnabled = enable,
                desktopLyricsLocked = enable && now.desktopLyricsLocked
            ),
            point
        )
    }

    private fun loadCover(path: String?) {
        coverPath = path
        cover = null
        if (path == null) return
        try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            val shorter = minOf(bounds.outWidth, bounds.outHeight)
            if (shorter <= 0) return
            var sample = 1
            while (shorter / (sample * 2) >= MAX_COVER_PX) sample *= 2
            val decoded = BitmapFactory.decodeFile(
                path,
                BitmapFactory.Options().apply { inSampleSize = sample }
            ) ?: return
            val scale = MAX_COVER_PX.toFloat() / minOf(decoded.width, decoded.height)
            cover = if (scale >= 1f) decoded else Bitmap.createScaledBitmap(
                decoded,
                (decoded.width * scale).toInt().coerceAtLeast(1),
                (decoded.height * scale).toInt().coerceAtLeast(1),
                true
            )
        } catch (_: Throwable) {
        }
    }

    // ---------------------------------------------------------------------
    // Lyrics shown in the notification and, optionally, in the title
    // ---------------------------------------------------------------------

    private fun globalLyricLine(): String =
        if (now.globalLyricsEnabled && lyricIndex >= 0) now.lyrics.text(lyricIndex) else ""

    /** Whether the notification or the metadata changes from one line to the next. */
    private fun showsLyricLines(): Boolean = now.globalLyricsEnabled &&
        (now.notificationControls || now.lyricsInTitle || !VivoMusicCard.isSupported)

    private fun titleWithArtist(): String =
        if (now.artist.isNotEmpty()) "${now.title} · ${now.artist}" else now.title

    // ---------------------------------------------------------------------
    // Playback state
    // ---------------------------------------------------------------------

    private data class StateModel(
        val playing: Boolean,
        val advancing: Boolean,
        val canLike: Boolean,
        val lyricsEnabled: Boolean,
        val lyricsLocked: Boolean,
        val point: PlaybackPoint
    )

    private fun pushState() {
        val model = StateModel(
            playing = now.isPlaying,
            advancing = point.advancing,
            canLike = now.liked != null,
            lyricsEnabled = now.desktopLyricsEnabled,
            lyricsLocked = now.desktopLyricsLocked,
            point = point
        )
        if (model == shownState) return
        shownState = model

        var actions = PlaybackState.ACTION_PLAY or
            PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or
            PlaybackState.ACTION_SKIP_TO_NEXT or
            PlaybackState.ACTION_SKIP_TO_PREVIOUS or
            PlaybackState.ACTION_SEEK_TO or
            PlaybackState.ACTION_PLAY_FROM_MEDIA_ID
        if (model.canLike) actions = actions or PlaybackState.ACTION_SET_RATING

        val builder = PlaybackState.Builder()
            .setActions(actions)
            .setState(
                if (model.playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                point.now(),
                if (model.advancing) 1f else 0f
            )
            .addCustomAction(
                PlaybackState.CustomAction.Builder(
                    CUSTOM_ACTION_TOGGLE_LYRICS,
                    if (model.lyricsEnabled) "关闭桌面歌词" else "开启桌面歌词",
                    if (model.lyricsEnabled) R.drawable.ic_lyrics_on else R.drawable.ic_lyrics_off
                ).build()
            )
        if (model.lyricsLocked) {
            builder.addCustomAction(
                PlaybackState.CustomAction.Builder(
                    CUSTOM_ACTION_UNLOCK_LYRICS,
                    "解锁桌面歌词",
                    R.drawable.ic_lyrics_unlock
                ).build()
            )
        }
        session?.setPlaybackState(builder.build())
    }

    // ---------------------------------------------------------------------
    // Metadata
    // ---------------------------------------------------------------------

    private data class MetadataModel(
        val mediaId: String,
        val title: String,
        val artist: String,
        val album: String,
        val subtitle: String?,
        val durationMs: Long,
        val coverUrl: String,
        val cover: Bitmap?,
        val liked: Boolean?,
        val loopMode: Int,
        val lyricsRevision: Int
    )

    private val pushMetadata = Runnable { pushMetadataNow() }

    private fun metadataModel(): MetadataModel {
        val line = globalLyricLine()
        val inTitle = line.isNotEmpty() && now.lyricsInTitle
        // The vivo card redraws itself on every metadata change and reads lyrics
        // elsewhere, so the per-line subtitle is left out there.
        val inSubtitle = line.isNotEmpty() && !inTitle && !VivoMusicCard.isSupported
        return MetadataModel(
            mediaId = now.mediaId,
            title = if (inTitle) "♪ $line" else now.title,
            artist = if (inTitle) titleWithArtist() else now.artist,
            album = if (inSubtitle) "♪ $line" else now.album,
            subtitle = if (inTitle || inSubtitle) "♪ $line" else null,
            durationMs = now.durationMs,
            coverUrl = now.coverUrl,
            cover = cover,
            liked = now.liked,
            loopMode = now.loopMode,
            lyricsRevision = if (VivoMusicCard.isSupported) now.lyrics.revision else 0
        )
    }

    private fun pushMetadataWhenDue() {
        handler.removeCallbacks(pushMetadata)
        if (metadataModel() == shownMetadata) return
        val delay = if (VivoMusicCard.isSupported) {
            VivoMusicCard.metadataDelay(
                now = SystemClock.elapsedRealtime(),
                trackStartedAt = trackStartedAt,
                lastPushAt = metadataPushedAt,
                pushedForTrack = shownMetadata?.mediaId == now.mediaId,
                complete = !now.lyricsPending && (now.coverUrl.isEmpty() || cover != null)
            )
        } else {
            0L
        }
        if (delay <= 0L) pushMetadataNow() else handler.postDelayed(pushMetadata, delay)
    }

    private fun pushMetadataNow() {
        val target = session ?: return
        val model = metadataModel()
        if (model == shownMetadata) return
        shownMetadata = model
        metadataPushedAt = SystemClock.elapsedRealtime()

        val builder = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_MEDIA_ID, model.mediaId)
            .putString(MediaMetadata.METADATA_KEY_TITLE, model.title)
            .putString(MediaMetadata.METADATA_KEY_ARTIST, model.artist)
            .putString(MediaMetadata.METADATA_KEY_ALBUM, model.album)
            .putLong(MediaMetadata.METADATA_KEY_DURATION, model.durationMs)
        model.subtitle?.let {
            builder.putString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE, it)
        }
        if (model.coverUrl.isNotEmpty()) {
            builder.putString(MediaMetadata.METADATA_KEY_ART_URI, model.coverUrl)
            builder.putString(MediaMetadata.METADATA_KEY_ALBUM_ART_URI, model.coverUrl)
        }
        model.cover?.let { builder.putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, it) }
        model.liked?.let {
            builder.putRating(MediaMetadata.METADATA_KEY_RATING, Rating.newHeartRating(it))
        }
        if (VivoMusicCard.isSupported) VivoMusicCard.addMetadata(builder, now)
        target.setMetadata(builder.build())
        // The card drops lyrics whose song it does not know yet, so they follow.
        scheduleVivoLyrics()
    }

    // ---------------------------------------------------------------------
    // vivo media card
    // ---------------------------------------------------------------------

    private val vivoLyricsTick = Runnable { sendVivoLyrics() }

    private fun scheduleVivoLyrics() {
        if (!VivoMusicCard.isSupported) return
        handler.removeCallbacks(vivoLyricsTick)
        handler.post(vivoLyricsTick)
    }

    private fun sendVivoLyrics() {
        if (now.lyrics.isEmpty || now.lyricsPending || shownMetadata?.mediaId != now.mediaId) return
        session?.setExtras(VivoMusicCard.lyricsEvent(now))
        // The card forgets the lyrics whenever its process restarts and has no way
        // to ask for them again.
        if (screenOn && point.advancing && service != null) {
            handler.postDelayed(vivoLyricsTick, VivoMusicCard.LYRICS_REPEAT_MS)
        }
    }

    // ---------------------------------------------------------------------
    // Notification
    // ---------------------------------------------------------------------

    private fun notificationModel(): NotificationModel {
        if (!now.notificationControls) {
            return NotificationModel(
                title = now.title.ifEmpty { "Lumen Music" },
                text = now.artist,
                playing = now.isPlaying,
                controls = false
            )
        }
        val line = if (now.isPlaying) globalLyricLine() else ""
        val inTitle = line.isNotEmpty() && now.lyricsInTitle
        return NotificationModel(
            title = (if (inTitle) "♪ $line" else now.title).ifEmpty { "Lumen Music" },
            text = when {
                inTitle -> titleWithArtist()
                line.isNotEmpty() -> "♪ $line"
                else -> now.artist.ifEmpty { "Lumen Music" }
            },
            subText = if (line.isNotEmpty() && !inTitle) {
                now.artist.ifEmpty { now.album }
            } else {
                now.album
            },
            ticker = line,
            cover = cover,
            playing = now.isPlaying,
            lyricsEnabled = now.desktopLyricsEnabled,
            lyricsLocked = now.desktopLyricsLocked
        )
    }

    private fun pushNotification() {
        val target = service ?: return
        val model = notificationModel()
        if (model == shownNotification) return
        shownNotification = model
        val token = sessionToken ?: return
        app.getSystemService(NotificationManager::class.java)
            ?.notify(NOTIFICATION_ID, PlaybackNotification.build(target, model, token))
    }

    /** First notification of the service, which may not wait for the hub thread. */
    fun placeholderNotification(context: Context): Notification = PlaybackNotification.build(
        context,
        NotificationModel(
            title = "Lumen Music",
            text = "正在准备播放",
            controls = notificationControls
        ),
        ensureSession(context)
    )

    // ---------------------------------------------------------------------
    // Session callbacks
    // ---------------------------------------------------------------------

    private object SessionCallback : MediaSession.Callback() {
        override fun onPlay() {
            requestMediaAudioFocus()
            AppChannels.dispatch("play")
        }

        override fun onPause() {
            pausedByTransientFocusLoss = false
            AppChannels.dispatch("pause")
        }

        override fun onStop() = onPause()

        override fun onSkipToNext() = AppChannels.dispatch("next")

        override fun onSkipToPrevious() = AppChannels.dispatch("previous")

        override fun onSeekTo(pos: Long) = AppChannels.dispatch("seekTo", pos)

        override fun onSetRating(rating: Rating) {
            if (rating.ratingStyle == Rating.RATING_HEART) {
                AppChannels.dispatch("setLiked", rating.hasHeart())
            }
        }

        override fun onPlayFromMediaId(mediaId: String?, extras: Bundle?) {
            if (!mediaId.isNullOrEmpty()) AppChannels.dispatch("playFromMediaId", mediaId)
        }

        override fun onCustomAction(action: String, extras: Bundle?) {
            when (action) {
                CUSTOM_ACTION_TOGGLE_LYRICS -> toggleDesktopLyricsInternal()
                CUSTOM_ACTION_UNLOCK_LYRICS -> unlockDesktopLyrics()
                else -> VivoMusicCard.loopModeFrom(action, extras)?.let {
                    AppChannels.dispatch("setLoopMode", it)
                }
            }
        }
    }

    // ---------------------------------------------------------------------
    // Screen state
    // ---------------------------------------------------------------------

    private var screenReceiver: BroadcastReceiver? = null

    private fun registerScreenReceiver() {
        if (screenReceiver != null) return
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                screenOn = intent.action == Intent.ACTION_SCREEN_ON
                FloatingLyricsManager.setScreenOn(screenOn)
                if (screenOn) {
                    refresh()
                } else {
                    handler.removeCallbacks(lyricTick)
                    handler.removeCallbacks(vivoLyricsTick)
                }
            }
        }
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_SCREEN_OFF)
        }
        app.registerReceiver(receiver, filter, null, handler)
        screenReceiver = receiver
        FloatingLyricsManager.setScreenOn(screenOn)
    }

    private fun unregisterScreenReceiver() {
        screenReceiver?.let { app.unregisterReceiver(it) }
        screenReceiver = null
        screenOn = true
        FloatingLyricsManager.setScreenOn(true)
    }

    // ---------------------------------------------------------------------
    // Wake lock while a song loads
    // ---------------------------------------------------------------------

    private var loadingWakeLock: PowerManager.WakeLock? = null

    private fun holdLoadingWakeLock() {
        val lock = loadingWakeLock ?: app.getSystemService(PowerManager::class.java)
            ?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "lumen:loading")
            ?.apply { setReferenceCounted(false) }
            ?.also { loadingWakeLock = it }
        lock?.acquire(LOADING_WAKE_LOCK_MS)
    }

    private fun releaseLoadingWakeLock() {
        loadingWakeLock?.takeIf { it.isHeld }?.release()
    }

    // ---------------------------------------------------------------------
    // Audio focus
    // ---------------------------------------------------------------------

    private var audioFocusRequest: AudioFocusRequest? = null
    private var hasAudioFocus = false
    private var pausedByTransientFocusLoss = false

    private val focusChangeListener = AudioManager.OnAudioFocusChangeListener { change ->
        // Before Android 8 this arrives on the main thread.
        handler.post { onFocusChange(change) }
    }

    private fun onFocusChange(change: Int) {
        when (change) {
            AudioManager.AUDIOFOCUS_GAIN -> {
                hasAudioFocus = true
                AppChannels.dispatch("audioFocusDuck", false)
                if (pausedByTransientFocusLoss) {
                    pausedByTransientFocusLoss = false
                    AppChannels.dispatch("play")
                }
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK ->
                AppChannels.dispatch("audioFocusDuck", true)
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                pausedByTransientFocusLoss = now.isPlaying
                hasAudioFocus = false
                if (now.isPlaying) AppChannels.dispatch("pause")
            }
            AudioManager.AUDIOFOCUS_LOSS -> {
                pausedByTransientFocusLoss = false
                hasAudioFocus = false
                if (now.isPlaying) AppChannels.dispatch("pause")
                abandonMediaAudioFocus()
            }
        }
    }

    private fun requestMediaAudioFocus() {
        if (hasAudioFocus) return
        val audioManager = app.getSystemService(AudioManager::class.java) ?: return
        val result = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = audioFocusRequest
                ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                            .build()
                    )
                    .setAcceptsDelayedFocusGain(true)
                    .setWillPauseWhenDucked(false)
                    .setOnAudioFocusChangeListener(focusChangeListener, handler)
                    .build()
                    .also { audioFocusRequest = it }
            audioManager.requestAudioFocus(request)
        } else {
            @Suppress("DEPRECATION")
            audioManager.requestAudioFocus(
                focusChangeListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN
            )
        }
        hasAudioFocus = result == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
    }

    private fun abandonMediaAudioFocus() {
        if (!::app.isInitialized || (!hasAudioFocus && audioFocusRequest == null)) return
        val audioManager = app.getSystemService(AudioManager::class.java) ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            audioFocusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
        } else {
            @Suppress("DEPRECATION")
            audioManager.abandonAudioFocus(focusChangeListener)
        }
        hasAudioFocus = false
    }
}
