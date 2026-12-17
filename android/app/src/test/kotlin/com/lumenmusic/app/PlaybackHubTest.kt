package com.lumenmusic.app

import android.app.Application
import android.app.Notification
import android.app.NotificationManager
import android.content.Intent
import android.media.MediaMetadata
import android.media.session.PlaybackState
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.android.controller.ServiceController
import org.robolectric.annotation.Config
import org.robolectric.util.ReflectionHelpers
import java.time.Duration

@RunWith(RobolectricTestRunner::class)
@Config(
    sdk = [34],
    application = Application::class,
    shadows = [RecordingMediaSession::class]
)
class PlaybackHubTest {
    private val app: Application = RuntimeEnvironment.getApplication()
    private val hubLooper: Looper =
        ReflectionHelpers.getStaticField<Handler>(PlaybackHub::class.java, "handler").looper
    private var service: ServiceController<MusicPlaybackService>? = null

    private val lyrics = mapOf(
        "starts" to intArrayOf(0, 5_000, 10_000),
        "ends" to intArrayOf(-1, -1, -1),
        "texts" to listOf("first", "second", "third"),
        "translations" to listOf("", "", "")
    )

    private fun message(mediaId: String, vararg changes: Pair<String, Any?>): Map<String, Any?> =
        mapOf(
            "mediaId" to mediaId,
            "title" to "Title $mediaId",
            "artist" to "Artist",
            "album" to "Album",
            "coverUrl" to "",
            "isPlaying" to true,
            "isBuffering" to false,
            "positionMs" to 0,
            "durationMs" to 200_000,
            "loopMode" to 1,
            "liked" to false,
            "lyricsRevision" to mediaId.hashCode(),
            "lyrics" to lyrics,
            "globalLyricsEnabled" to true
        ) + changes

    private fun send(message: Map<String, Any?>) {
        PlaybackHub.update(app, message)
        settle()
    }

    private fun settle(advance: Duration = Duration.ZERO) {
        shadowOf(hubLooper).idleFor(advance)
        shadowOf(Looper.getMainLooper()).idle()
        shadowOf(hubLooper).idle()
    }

    private fun startService() {
        val intent: Intent? = shadowOf(app).nextStartedService
        assertNotNull("playing must start the service", intent)
        service = Robolectric.buildService(MusicPlaybackService::class.java, intent)
            .create().startCommand(0, 1)
        settle()
    }

    private fun notification(): Notification? =
        shadowOf(app.getSystemService(NotificationManager::class.java))
            .getNotification(PlaybackHub.NOTIFICATION_ID)

    private fun notificationText() =
        notification()?.extras?.getCharSequence(Notification.EXTRA_TEXT)?.toString()

    @Before
    fun setUp() {
        VivoMusicCard.isSupported = false
        RecordingMediaSession.clear()
    }

    @After
    fun tearDown() {
        service?.destroy()
        settle()
    }

    @Test
    fun followsLyricsWithoutFurtherMessages() {
        send(message("lyrics"))
        startService()
        assertEquals("♪ first", notificationText())

        settle(Duration.ofMillis(5_100))
        assertEquals("♪ second", notificationText())

        settle(Duration.ofMillis(5_000))
        assertEquals("♪ third", notificationText())
    }

    @Test
    fun stopsTickingWhenPausedOrScreenIsOff() {
        send(message("idle"))
        startService()
        assertTrue(shadowOf(hubLooper).nextScheduledTaskTime > Duration.ZERO)

        app.sendBroadcast(Intent(Intent.ACTION_SCREEN_OFF))
        shadowOf(Looper.getMainLooper()).idle()
        settle()
        assertEquals(Duration.ZERO, shadowOf(hubLooper).nextScheduledTaskTime)

        app.sendBroadcast(Intent(Intent.ACTION_SCREEN_ON))
        shadowOf(Looper.getMainLooper()).idle()
        settle()
        assertTrue(shadowOf(hubLooper).nextScheduledTaskTime > Duration.ZERO)

        send(message("idle", "isPlaying" to false, "positionMs" to 1_000))
        assertEquals(Duration.ZERO, shadowOf(hubLooper).nextScheduledTaskTime)
        assertEquals("Artist", notificationText())
    }

    @Test
    fun holdsTheCpuOnlyWhileLoading() {
        send(message("loading", "isBuffering" to true))
        startService()
        val lock: PowerManager.WakeLock =
            ReflectionHelpers.getStaticField(PlaybackHub::class.java, "loadingWakeLock")
        assertTrue(lock.isHeld)
        send(message("loading"))
        assertFalse(lock.isHeld)
    }

    @Test
    fun publishesPlaybackState() {
        send(message("state", "positionMs" to 12_000))
        startService()
        val playing = RecordingMediaSession.states.last()
        assertEquals(PlaybackState.STATE_PLAYING, playing.state)
        assertEquals(12_000L, playing.position)
        assertEquals(1f, playing.playbackSpeed)
        assertTrue(playing.actions and PlaybackState.ACTION_PLAY_FROM_MEDIA_ID != 0L)
        assertTrue(playing.actions and PlaybackState.ACTION_SET_RATING != 0L)

        // The progress bar in the system UI must stand still while buffering.
        send(message("state", "isBuffering" to true, "liked" to null))
        val buffering = RecordingMediaSession.states.last()
        assertEquals(PlaybackState.STATE_PLAYING, buffering.state)
        assertEquals(0f, buffering.playbackSpeed)
        assertEquals(0L, buffering.actions and PlaybackState.ACTION_SET_RATING)
    }

    @Test
    fun repeatedStateIsNotPublishedAgain() {
        val message = message("same", "globalLyricsEnabled" to false)
        send(message)
        startService()
        val metadata = RecordingMediaSession.metadata.size
        val posted = notification()
        send(message)
        settle(Duration.ofSeconds(30))
        assertEquals(metadata, RecordingMediaSession.metadata.size)
        assertTrue("notification was rebuilt", posted === notification())
        assertTrue("no lyrics events outside vivo phones", RecordingMediaSession.extras.isEmpty())
    }

    @Test
    fun vivoCardGetsOneMetadataWriteAndRepeatedLyrics() {
        VivoMusicCard.isSupported = true
        send(message("vivo", "lyricsPending" to true, "lyrics" to mapOf<String, Any>()))
        startService()
        assertTrue("waits for the lyrics", RecordingMediaSession.metadata.isEmpty())

        settle(Duration.ofMillis(300))
        send(message("vivo", "positionMs" to 300))
        val metadata = RecordingMediaSession.metadata.single()
        assertEquals("vivo", metadata.getString(MediaMetadata.METADATA_KEY_MEDIA_ID))
        assertEquals("Title vivo", metadata.getString(MediaMetadata.METADATA_KEY_TITLE))
        // 2015 is every feature of the card except custom colours.
        assertEquals(2015L, metadata.getLong("vivomusicmix.media.metadata.support_event"))
        assertEquals(1L, metadata.getLong("vivomusicmix.media.metadata.LOOP_MODE"))
        val lrc = "[00:00.00]first\n[00:05.00]second\n[00:10.00]third\n"
        assertEquals(lrc, metadata.getString("ucar.media.metadata.LYRICS_WHOLE"))

        val event = RecordingMediaSession.extras.last()
        assertEquals(
            "vivomusicmix.extra.lrc_change",
            event.getString("vivomusicmix.meida.extra.key.action")
        )
        assertEquals(lrc, event.getString("vivomusicmix.extra.key.lyric"))
        assertEquals("vivo", event.getString("vivomusicmix.extra.key.meidia_id"))

        val sent = RecordingMediaSession.extras.size
        settle(Duration.ofSeconds(9))
        assertEquals("repeats every 4 s", sent + 2, RecordingMediaSession.extras.size)
        assertEquals("metadata is written once", 1, RecordingMediaSession.metadata.size)

        send(message("vivo", "isPlaying" to false, "positionMs" to 9_300))
        val paused = RecordingMediaSession.extras.size
        settle(Duration.ofSeconds(30))
        assertEquals("silent while paused", paused, RecordingMediaSession.extras.size)
    }

    @Test
    fun vivoMetadataDoesNotWaitForeverForLyrics() {
        VivoMusicCard.isSupported = true
        send(message("slow", "lyricsPending" to true, "lyrics" to mapOf<String, Any>()))
        startService()
        settle(Duration.ofMillis(800))
        assertEquals(1, RecordingMediaSession.metadata.size)

        // Keeps its distance from the first write.
        send(message("slow", "positionMs" to 900))
        assertEquals(1, RecordingMediaSession.metadata.size)
        settle(Duration.ofMillis(1_300))
        assertEquals(2, RecordingMediaSession.metadata.size)
    }

    @Test
    fun withoutControlsTheNotificationIsAPlainLine() {
        VivoMusicCard.isSupported = true
        send(message("quiet", "notificationControls" to false))
        startService()
        val plain = notification()!!
        assertEquals(PlaybackNotification.QUIET_CHANNEL_ID, plain.channelId)
        assertNull("no actions", plain.actions)
        assertNull("no player", plain.extras.get(Notification.EXTRA_MEDIA_SESSION))
        assertEquals("Artist", notificationText())
        assertTrue("the card still finds the session", RecordingMediaSession.states.isNotEmpty())

        // Lyrics are not shown there, so a new line changes nothing.
        settle(Duration.ofMillis(5_100))
        assertTrue("notification was rebuilt", plain === notification())

        send(message("quiet", "positionMs" to 5_200))
        val player = notification()!!
        assertEquals("previous, play, next, lyrics", 4, player.actions.size)
        assertNotNull(player.extras.get(Notification.EXTRA_MEDIA_SESSION))

        send(message("quiet", "positionMs" to 5_300, "notificationControls" to false))
        assertNull(notification()!!.actions)
    }

    @Test
    fun theCardOnlyCountsForListedPackages() {
        assertFalse(VivoMusicCard.isShownFor("com.apple.android.music"))
        VivoMusicCard.isSupported = true
        assertTrue(VivoMusicCard.isShownFor("com.apple.android.music"))
        assertFalse(VivoMusicCard.isShownFor("com.lumenmusic.app"))
    }

    @Test
    fun loopModeFromTheCard() {
        val action = "vivomusicmix.media.action.PLAY_MODE"
        val key = "vivomusicmix.media.metadata.LOOP_MODE"
        assertEquals(3, VivoMusicCard.loopModeFrom(action, Bundle().apply { putLong(key, 3) }))
        assertEquals(2, VivoMusicCard.loopModeFrom(action, Bundle().apply { putInt(key, 2) }))
        assertNull(VivoMusicCard.loopModeFrom(action, Bundle().apply { putInt(key, 8) }))
        assertNull(VivoMusicCard.loopModeFrom(action, null))
        assertNull(VivoMusicCard.loopModeFrom("other", Bundle()))
    }

    @Test
    fun browserOnlyAnswersSystemApps() {
        val service = Robolectric.buildService(MediaBrowseService::class.java).create().get()
        assertNotNull(service.sessionToken)
        assertNull(service.onGetRoot("com.example.unknown", 10_999, null))
        assertNotNull(service.onGetRoot("com.vivo.musicwidgetmix", 10_998, null))
        assertNotNull(service.onGetRoot(app.packageName, android.os.Process.myUid(), null))
    }
}
