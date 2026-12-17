package com.lumenmusic.app

import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.media.MediaDescription
import android.media.browse.MediaBrowser
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.service.media.MediaBrowserService

/**
 * Lets the system's media card find the media session and list songs.
 *
 * It is exported because the card lives in another app, but only answers apps
 * that ship with the phone.
 */
class MediaBrowseService : MediaBrowserService() {
    companion object {
        private const val ROOT = "lumen_root"
        private const val VIVO_CARD_PACKAGE = "com.vivo.musicwidgetmix"

        /** List names understood by `AndroidNowPlayingBridge.browse` in Dart. */
        const val LIST_QUEUE = "queue"
        const val LIST_FAVORITE = "favorite"
        const val LIST_LOCAL = "local"

        /** Parent ids the vivo card asks for. */
        private val PARENTS = linkedMapOf(
            "vivomusicmix_current_list" to LIST_QUEUE,
            "vivomusicmix_favorite_list" to LIST_FAVORITE,
            "vivomusicmix_local_list" to LIST_LOCAL
        )
        private val TITLES = mapOf(
            LIST_QUEUE to "待播清单",
            LIST_FAVORITE to "我喜欢的音乐",
            LIST_LOCAL to "本地音乐"
        )

        private const val KEY_HAS_MORE = "vivomusicmix_key_has_more"
        private const val KEY_PAGE = "vivomusicmix_key_media_page"
    }

    private val mainHandler = Handler(Looper.getMainLooper())

    private val onListChanged: (String) -> Unit = { list ->
        PARENTS.entries.firstOrNull { it.value == list }?.let { parent ->
            mainHandler.post { notifyChildrenChanged(parent.key) }
        }
    }

    override fun onCreate() {
        super.onCreate()
        sessionToken = PlaybackHub.ensureSession(this)
        PlaybackHub.onListChanged = onListChanged
    }

    override fun onDestroy() {
        if (PlaybackHub.onListChanged === onListChanged) PlaybackHub.onListChanged = null
        super.onDestroy()
    }

    override fun onGetRoot(clientPackageName: String, clientUid: Int, rootHints: Bundle?): BrowserRoot? {
        // There is nothing to resume after a reboot; the queue is not stored.
        if (rootHints?.getBoolean(BrowserRoot.EXTRA_RECENT) == true) return null
        return if (isTrusted(clientPackageName, clientUid)) BrowserRoot(ROOT, null) else null
    }

    override fun onLoadChildren(
        parentId: String,
        result: Result<MutableList<MediaBrowser.MediaItem>>
    ) {
        if (parentId == ROOT) {
            result.sendResult(PARENTS.mapTo(mutableListOf()) { (id, list) -> folder(id, list) })
            return
        }
        val list = PARENTS[parentId]
        if (list == null) {
            result.sendResult(mutableListOf())
            return
        }
        result.detach()
        AppChannels.browse(list) { songs -> result.sendResult(toItems(songs)) }
    }

    private fun folder(id: String, list: String) = MediaBrowser.MediaItem(
        MediaDescription.Builder().setMediaId(id).setTitle(TITLES[list]).build(),
        MediaBrowser.MediaItem.FLAG_BROWSABLE
    )

    private fun toItems(songs: List<Map<*, *>>): MutableList<MediaBrowser.MediaItem> {
        val items = ArrayList<MediaBrowser.MediaItem>(songs.size.coerceAtLeast(1))
        songs.forEachIndexed { index, song ->
            val description = MediaDescription.Builder()
                .setMediaId(song["mediaId"] as? String)
                .setTitle(song["title"] as? String)
                .setSubtitle(song["artist"] as? String)
                .setDescription(song["album"] as? String)
            (song["coverUrl"] as? String)?.takeIf { it.isNotEmpty() }?.let {
                description.setIconUri(Uri.parse(it))
            }
            if (index == songs.lastIndex) description.setExtras(endOfList())
            items += MediaBrowser.MediaItem(
                description.build(),
                MediaBrowser.MediaItem.FLAG_PLAYABLE
            )
        }
        if (items.isEmpty()) {
            // The card keeps its loading spinner for an empty answer.
            items += MediaBrowser.MediaItem(
                MediaDescription.Builder()
                    .setMediaId("lumen_empty")
                    .setTitle("暂无歌曲")
                    .setExtras(endOfList())
                    .build(),
                MediaBrowser.MediaItem.FLAG_PLAYABLE
            )
        }
        return items
    }

    private fun endOfList() = Bundle().apply {
        putBoolean(KEY_HAS_MORE, false)
        putInt(KEY_PAGE, 1)
    }

    /** [packageName] is genuine: the framework checks it against the caller's uid. */
    private fun isTrusted(packageName: String, uid: Int): Boolean {
        if (uid == Process.myUid() || uid == Process.SYSTEM_UID) return true
        if (packageName == VIVO_CARD_PACKAGE) return true
        val flags = try {
            packageManager.getApplicationInfo(packageName, 0).flags
        } catch (_: PackageManager.NameNotFoundException) {
            return false
        }
        return flags and (ApplicationInfo.FLAG_SYSTEM or ApplicationInfo.FLAG_UPDATED_SYSTEM_APP) != 0
    }
}
