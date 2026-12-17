package com.lumenmusic.app

import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Bundle
import org.robolectric.annotation.Implementation
import org.robolectric.annotation.Implements

/** Records what the app writes to its session; Robolectric has no session service. */
@Implements(MediaSession::class)
class RecordingMediaSession {
    companion object {
        val metadata = ArrayList<MediaMetadata>()
        val states = ArrayList<PlaybackState>()
        val extras = ArrayList<Bundle>()

        fun clear() {
            metadata.clear()
            states.clear()
            extras.clear()
        }
    }

    @Implementation
    fun setMetadata(value: MediaMetadata) {
        metadata += value
    }

    @Implementation
    fun setPlaybackState(value: PlaybackState) {
        states += value
    }

    @Implementation
    fun setExtras(value: Bundle) {
        extras += value
    }
}
