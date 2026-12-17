package com.lumenmusic.app

import android.os.SystemClock

/** Synced lyrics as parallel arrays, sorted by [starts]. Compared by [revision]. */
class LyricTimeline(
    val revision: Int,
    private val starts: IntArray,
    private val ends: IntArray,
    private val texts: List<String>,
    private val translations: List<String>
) {
    val size: Int get() = starts.size
    val isEmpty: Boolean get() = starts.isEmpty()

    fun start(index: Int): Int = starts[index]
    fun text(index: Int): String = texts[index]
    fun translation(index: Int): String = translations[index]

    /** Index of the line active at [positionMs], or -1 before the first line. */
    fun indexAt(positionMs: Long): Int {
        var lo = 0
        var hi = starts.size - 1
        var found = -1
        while (lo <= hi) {
            val mid = (lo + hi) ushr 1
            if (starts[mid] <= positionMs) {
                found = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return found
    }

    /** Time until the line after the one at [positionMs] starts, if there is one. */
    fun millisToNextLine(positionMs: Long): Long? {
        val next = indexAt(positionMs) + 1
        return if (next < starts.size) starts[next] - positionMs else null
    }

    fun endOf(index: Int, durationMs: Long): Long {
        val explicit = ends[index]
        return when {
            explicit >= 0 -> explicit.toLong()
            index + 1 < starts.size -> starts[index + 1].toLong()
            durationMs > starts[index] -> durationMs
            else -> starts[index] + 4500L
        }
    }

    fun toLrc(): String = buildString(size * 32) {
        for (i in starts.indices) {
            val ms = starts[i]
            append('[')
            appendPadded(ms / 60_000)
            append(':')
            appendPadded(ms / 1000 % 60)
            append('.')
            appendPadded(ms / 10 % 100)
            append(']').append(texts[i]).append('\n')
        }
    }

    private fun StringBuilder.appendPadded(value: Int) {
        if (value < 10) append('0')
        append(value)
    }

    companion object {
        val EMPTY = LyricTimeline(0, IntArray(0), IntArray(0), emptyList(), emptyList())

        fun fromMap(revision: Int, map: Map<*, *>): LyricTimeline {
            val starts = map["starts"] as? IntArray ?: return EMPTY
            val ends = map["ends"] as? IntArray ?: return EMPTY
            val texts = (map["texts"] as? List<*>)?.map { it as? String ?: "" } ?: return EMPTY
            val translations =
                (map["translations"] as? List<*>)?.map { it as? String ?: "" } ?: return EMPTY
            if (ends.size != starts.size || texts.size != starts.size ||
                translations.size != starts.size
            ) {
                return EMPTY
            }
            return LyricTimeline(revision, starts, ends, texts, translations)
        }
    }
}

/** A position that advances by itself, so nobody has to keep reporting it. */
class PlaybackPoint(private val positionMs: Long, val advancing: Boolean) {
    private val capturedAt = SystemClock.elapsedRealtime()

    fun now(): Long =
        if (advancing) positionMs + (SystemClock.elapsedRealtime() - capturedAt) else positionMs

    companion object {
        val ZERO = PlaybackPoint(0L, false)
    }
}

/** Everything the system needs to know about the current song. Sent from Dart. */
data class NowPlaying(
    val mediaId: String = "",
    val title: String = "",
    val artist: String = "",
    val album: String = "",
    val coverUrl: String = "",
    val coverPath: String? = null,
    val durationMs: Long = 0L,
    val isPlaying: Boolean = false,
    val isBuffering: Boolean = false,
    val isPureMusic: Boolean = false,
    val lyricsPending: Boolean = false,
    /** `null` when the song cannot be liked. */
    val liked: Boolean? = null,
    /** 1 list, 2 single, 3 shuffle. */
    val loopMode: Int = 1,
    val queueRevision: Int = 0,
    val favoriteRevision: Int = 0,
    val localRevision: Int = 0,
    val globalLyricsEnabled: Boolean = false,
    val lyricsInTitle: Boolean = false,
    val desktopLyricsEnabled: Boolean = false,
    val desktopLyricsLocked: Boolean = false,
    /** Whether the notification is a player or only says that music is playing. */
    val notificationControls: Boolean = true,
    val lyrics: LyricTimeline = LyricTimeline.EMPTY
) {
    val hasSong: Boolean get() = mediaId.isNotEmpty()

    companion object {
        /** [previous] supplies the lyrics when the message says they did not change. */
        fun fromMap(map: Map<*, *>, previous: NowPlaying): NowPlaying {
            fun text(key: String) = map[key] as? String ?: ""
            fun flag(key: String) = map[key] as? Boolean ?: false
            fun number(key: String) = (map[key] as? Number)?.toLong() ?: 0L
            val lyrics = (map["lyrics"] as? Map<*, *>)
                ?.let { LyricTimeline.fromMap(number("lyricsRevision").toInt(), it) }
                ?: previous.lyrics
            return NowPlaying(
                mediaId = text("mediaId"),
                title = text("title"),
                artist = text("artist"),
                album = text("album"),
                coverUrl = text("coverUrl"),
                coverPath = map["coverPath"] as? String,
                durationMs = number("durationMs").coerceAtLeast(0L),
                isPlaying = flag("isPlaying"),
                isBuffering = flag("isBuffering"),
                isPureMusic = flag("isPureMusic"),
                lyricsPending = flag("lyricsPending"),
                liked = map["liked"] as? Boolean,
                loopMode = number("loopMode").toInt(),
                queueRevision = number("queueRevision").toInt(),
                favoriteRevision = number("favoriteRevision").toInt(),
                localRevision = number("localRevision").toInt(),
                globalLyricsEnabled = flag("globalLyricsEnabled"),
                lyricsInTitle = flag("lyricsInTitle"),
                desktopLyricsEnabled = flag("desktopLyricsEnabled"),
                desktopLyricsLocked = flag("desktopLyricsLocked"),
                notificationControls = map["notificationControls"] as? Boolean ?: true,
                lyrics = lyrics
            )
        }
    }
}
