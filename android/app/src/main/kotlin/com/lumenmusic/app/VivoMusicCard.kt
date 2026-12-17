package com.lumenmusic.app

import android.media.MediaMetadata
import android.os.Build
import android.os.Bundle

/**
 * Data for 原子随身听, the media card of vivo's OriginOS
 * (`com.vivo.musicwidgetmix`).
 *
 * vivo has not published this protocol. Keys and values follow what other open
 * source players found to work; misspelled keys are misspelled in the system app.
 */
object VivoMusicCard {
    /** Outputs that the card only reads on vivo devices are skipped elsewhere. */
    var isSupported: Boolean = listOf(Build.MANUFACTURER, Build.BRAND).any {
        it.contains("vivo", ignoreCase = true) || it.contains("iqoo", ignoreCase = true)
    }
        internal set

    /**
     * Whether the system shows its card for this app. It goes by a fixed list of
     * package names, which the app's own name is not on.
     */
    fun isShownFor(packageName: String): Boolean = isSupported && packageName != OWN_PACKAGE

    private const val OWN_PACKAGE = "com.lumenmusic.app"
    const val LYRICS_REPEAT_MS = 4_000L

    private const val KEY_SUPPORT_EVENT = "vivomusicmix.media.metadata.support_event"
    private const val KEY_LOOP_MODE = "vivomusicmix.media.metadata.LOOP_MODE"
    private const val ACTION_PLAY_MODE = "vivomusicmix.media.action.PLAY_MODE"

    /** Play control, song info, cover, lyrics, seeking. */
    private const val SUPPORT_BASICS = 1L or 2L or 4L or 8L or 16L
    private const val SUPPORT_FAVORITE = 64L
    private const val SUPPORT_LOOP_MODE = 128L

    /** Current queue, favourites and local songs. */
    private const val SUPPORT_LISTS = 256L or 512L or 1024L

    private const val EXTRA_ACTION = "vivomusicmix.meida.extra.key.action"
    private const val ACTION_LYRICS = "vivomusicmix.extra.lrc_change"
    private const val EXTRA_LYRICS = "vivomusicmix.extra.key.lyric"
    private const val EXTRA_MEDIA_ID = "vivomusicmix.extra.key.meidia_id"

    // Read by the in-car projection of the same card.
    private const val KEY_CAR_LYRICS = "ucar.media.metadata.LYRICS_WHOLE"
    private const val KEY_CAR_LYRICS_STATUS = "ucar.media.metadata.LYRICS_STATUS"

    private const val FIRST_PUSH_WAIT_MS = 700L
    private const val COMPLETE_WAIT_MS = 4_000L
    private const val MIN_GAP_MS = 1_200L

    private var lrcRevision = -1
    private var lrc = ""

    /**
     * How long to hold back a metadata change.
     *
     * The card shows a plain colour instead of the cover when the metadata of a
     * song is written several times in quick succession, so cover and lyrics are
     * gathered first and later changes keep their distance.
     */
    fun metadataDelay(
        now: Long,
        trackStartedAt: Long,
        lastPushAt: Long,
        pushedForTrack: Boolean,
        complete: Boolean
    ): Long {
        val due = when {
            !pushedForTrack && complete -> now
            !pushedForTrack -> trackStartedAt + FIRST_PUSH_WAIT_MS
            complete -> lastPushAt + MIN_GAP_MS
            else -> maxOf(lastPushAt + MIN_GAP_MS, trackStartedAt + COMPLETE_WAIT_MS)
        }
        return (due - now).coerceAtLeast(0L)
    }

    fun addMetadata(builder: MediaMetadata.Builder, now: NowPlaying) {
        var support = SUPPORT_BASICS or SUPPORT_LOOP_MODE or SUPPORT_LISTS
        if (now.liked != null) support = support or SUPPORT_FAVORITE
        builder
            .putLong(KEY_SUPPORT_EVENT, support)
            .putLong(KEY_LOOP_MODE, now.loopMode.toLong())
        if (!now.lyrics.isEmpty) {
            builder
                .putString(KEY_CAR_LYRICS, lrcOf(now.lyrics))
                .putLong(KEY_CAR_LYRICS_STATUS, 0L)
        }
    }

    fun lyricsEvent(now: NowPlaying): Bundle = Bundle().apply {
        putString(EXTRA_ACTION, ACTION_LYRICS)
        putString(EXTRA_LYRICS, lrcOf(now.lyrics))
        putString(EXTRA_MEDIA_ID, now.mediaId)
    }

    /** The loop mode picked on the card, or `null` for any other action. */
    fun loopModeFrom(action: String, extras: Bundle?): Int? {
        if (action != ACTION_PLAY_MODE || extras == null) return null
        val mode = when (val value = @Suppress("DEPRECATION") extras.get(KEY_LOOP_MODE)) {
            is Number -> value.toInt()
            is String -> value.toIntOrNull()
            else -> null
        }
        return mode?.takeIf { it in 1..3 }
    }

    private fun lrcOf(lyrics: LyricTimeline): String {
        if (lrcRevision != lyrics.revision) {
            lrc = lyrics.toLrc()
            lrcRevision = lyrics.revision
        }
        return lrc
    }
}
