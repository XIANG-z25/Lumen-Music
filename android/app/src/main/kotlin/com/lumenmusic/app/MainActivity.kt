package com.lumenmusic.app

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import android.view.MotionEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterSurfaceView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val MEDIA_CHANNEL = "com.lumenmusic/android_media"
        private const val SYSTEM_CHANNEL = "com.lumenmusic/android_system"
        private const val DESKTOP_LYRICS_CHANNEL = "com.lumenmusic/desktop_lyrics"
        private const val REQ_AUDIO_PERMISSION = 4001
        private const val REQ_PICK_FOLDER = 4002
        private const val REQ_NOTIF_PERMISSION = 4003
    }

    private val refreshRate = RefreshRateController(this)
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private var pendingScanResult: MethodChannel.Result? = null
    private var pendingFolderResult: MethodChannel.Result? = null
    private var notifPermissionRequested = false
    private var pendingOpenNowPlaying = false
    private var preferredOutputRoute: String = "auto"
    private var audioDeviceCallback: Any? = null

    override fun onFlutterSurfaceViewCreated(flutterSurfaceView: FlutterSurfaceView) {
        super.onFlutterSurfaceViewCreated(flutterSurfaceView)
        refreshRate.attachSurface(flutterSurfaceView)
    }

    override fun onResume() {
        super.onResume()
        refreshRate.onResume()
    }

    override fun onPause() {
        refreshRate.onPause()
        super.onPause()
    }

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        refreshRate.onTouch()
        return super.dispatchTouchEvent(event)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val mediaChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            MEDIA_CHANNEL
        )
        AndroidPlaybackBridge.mediaChannel = mediaChannel
        registerAudioDeviceWatcher()
        handleMediaLaunchIntent(intent)
        if (pendingOpenNowPlaying) {
            pendingOpenNowPlaying = false
            AndroidPlaybackBridge.dispatchAction("openNowPlaying")
        }
        mediaChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "updateNowPlaying" -> {
                    ensureNotificationPermissionOnce()
                    val intent = Intent(this, MusicPlaybackService::class.java).apply {
                        action = MusicPlaybackService.ACTION_UPDATE
                        putExtra("title", call.argument<String>("title") ?: "")
                        putExtra("artist", call.argument<String>("artist") ?: "")
                        putExtra("album", call.argument<String>("album") ?: "")
                        putExtra("coverUrl", call.argument<String>("coverUrl") ?: "")
                        putExtra("isPlaying", call.argument<Boolean>("isPlaying") ?: false)
                        putExtra(
                            "positionMs",
                            (call.argument<Number>("positionMs")?.toLong()) ?: 0L
                        )
                        putExtra(
                            "durationMs",
                            (call.argument<Number>("durationMs")?.toLong()) ?: 0L
                        )
                        putExtra("lyricLine", call.argument<String>("lyricLine") ?: "")
                        putExtra(
                            "globalLyricsEnabled",
                            call.argument<Boolean>("globalLyricsEnabled") ?: false
                        )
                        putExtra(
                            "globalLyricMode",
                            call.argument<String>("globalLyricMode") ?: "subtitle"
                        )
                        putExtra(
                            "desktopLyricsEnabled",
                            call.argument<Boolean>("desktopLyricsEnabled") ?: false
                        )
                        putExtra(
                            "desktopLyricsLocked",
                            call.argument<Boolean>("desktopLyricsLocked") ?: false
                        )
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        startForegroundService(intent)
                    } else {
                        startService(intent)
                    }
                    result.success(null)
                }
                "requestAudioFocus" -> {
                    val intent = Intent(this, MusicPlaybackService::class.java).apply {
                        action = MusicPlaybackService.ACTION_REQUEST_FOCUS
                    }
                    startService(intent)
                    result.success(null)
                }
                "abandonAudioFocus" -> {
                    val intent = Intent(this, MusicPlaybackService::class.java).apply {
                        action = MusicPlaybackService.ACTION_ABANDON_FOCUS
                    }
                    startService(intent)
                    result.success(null)
                }
                "getAudioOutputDevices" -> {
                    result.success(queryAudioOutputDevices())
                }
                "setAudioOutputRoute" -> {
                    val deviceId = call.argument<String>("deviceId") ?: "auto"
                    preferredOutputRoute = deviceId
                    result.success(applyAndroidAudioOutputRoute(deviceId))
                }
                "openMediaOutputSwitcher" -> {
                    result.success(openSystemMediaOutputSwitcher())
                }
                "setRefreshRateMode" -> {
                    RefreshRateController.mode =
                        RefreshRateController.Mode.fromId(call.argument<String>("mode"))
                    refreshRate.onModeChanged()
                    result.success(null)
                }
                "maxRefreshRate" -> result.success(refreshRate.highestRate()?.toDouble())
                "stopService" -> {
                    val intent = Intent(this, MusicPlaybackService::class.java).apply {
                        action = MusicPlaybackService.ACTION_STOP
                    }
                    startService(intent)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        val systemChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SYSTEM_CHANNEL
        )
        systemChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "scanMediaAudio" -> handleScanMediaAudio(result)
                "pickFolder" -> handlePickFolder(result)
                "openUrl" -> handleOpenUrl(call.argument<String>("url"), result)
                else -> result.notImplemented()
            }
        }

        val lyricsChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            DESKTOP_LYRICS_CHANNEL
        )
        FloatingLyricsManager.channel = lyricsChannel
        lyricsChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "hasOverlayPermission" -> {
                    result.success(FloatingLyricsManager.hasOverlayPermission(this))
                }
                "requestOverlayPermission" -> {
                    if (FloatingLyricsManager.hasOverlayPermission(this)) {
                        result.success(true)
                    } else {
                        try {
                            val intent = Intent(
                                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                        } catch (_: Throwable) {
                        }
                        result.success(false)
                    }
                }
                "setVisible" -> {
                    val vis = call.argument<Boolean>("visible") ?: false
                    FloatingLyricsManager.setVisible(this, vis)
                    result.success(true)
                }
                "updateConfig" -> {
                    val map = call.arguments as? Map<*, *>
                    if (map != null) {
                        FloatingLyricsManager.updateConfig(this, map)
                    }
                    result.success(true)
                }
                "updateLyricState" -> {
                    val map = call.arguments as? Map<*, *>
                    if (map != null) {
                        FloatingLyricsManager.updateLyricState(map)
                    }
                    result.success(true)
                }
                "destroy" -> {
                    FloatingLyricsManager.destroy()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleMediaLaunchIntent(intent)
    }

    private fun handleMediaLaunchIntent(intent: Intent?) {
        if (intent == null) return
        if (intent.getBooleanExtra(MusicPlaybackService.EXTRA_FROM_MEDIA_SESSION, false)) {
            intent.removeExtra(MusicPlaybackService.EXTRA_FROM_MEDIA_SESSION)
            if (AndroidPlaybackBridge.mediaChannel != null) {
                AndroidPlaybackBridge.dispatchAction("openNowPlaying")
            } else {
                pendingOpenNowPlaying = true
            }
        }
    }

    override fun onDestroy() {
        unregisterAudioDeviceWatcher()
        AndroidPlaybackBridge.mediaChannel = null
        FloatingLyricsManager.channel = null
        ioExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun registerAudioDeviceWatcher() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M || audioDeviceCallback != null) return
        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val cb = object : AudioDeviceCallback() {
            override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>?) {
                AndroidPlaybackBridge.dispatchAction("audioDevicesChanged")
            }

            override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>?) {
                AndroidPlaybackBridge.dispatchAction("audioDevicesChanged")
            }
        }
        am.registerAudioDeviceCallback(cb, Handler(Looper.getMainLooper()))
        audioDeviceCallback = cb
    }

    private fun unregisterAudioDeviceWatcher() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val cb = audioDeviceCallback as? AudioDeviceCallback ?: return
        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        am.unregisterAudioDeviceCallback(cb)
        audioDeviceCallback = null
    }

    private fun queryAudioOutputDevices(): List<Map<String, Any>> {
        val list = ArrayList<Map<String, Any>>()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            list.add(
                mapOf(
                    "id" to "auto",
                    "name" to "自动（跟随系统）",
                    "kind" to "auto",
                    "connected" to true,
                    "active" to true
                )
            )
            return list
        }
        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val outputs = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        val externalDevices = ArrayList<Map<String, Any>>()
        val seenKeys = HashSet<String>()
        var hasBt = false
        var hasWired = false

        for (dev in outputs) {
            val kind = when (dev.type) {
                AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
                AudioDeviceInfo.TYPE_BLE_HEADSET,
                AudioDeviceInfo.TYPE_BLE_SPEAKER,
                AudioDeviceInfo.TYPE_HEARING_AID -> {
                    hasBt = true
                    "bluetooth"
                }
                AudioDeviceInfo.TYPE_WIRED_HEADSET,
                AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
                AudioDeviceInfo.TYPE_USB_HEADSET,
                AudioDeviceInfo.TYPE_USB_DEVICE -> {
                    hasWired = true
                    "headphone"
                }
                else -> null
            } ?: continue
            val rawName = dev.productName?.toString()?.trim().orEmpty()
            val label = when {
                rawName.isNotEmpty() && kind == "bluetooth" -> "$rawName（蓝牙耳机）"
                rawName.isNotEmpty() -> "$rawName（有线耳机）"
                kind == "bluetooth" -> "蓝牙耳机"
                else -> "有线耳机"
            }
            val dedupeKey = "$kind:$label"
            if (!seenKeys.add(dedupeKey)) continue
            externalDevices.add(
                mapOf(
                    "id" to "device:${dev.id}",
                    "name" to label,
                    "kind" to kind,
                    "connected" to true,
                    "active" to (preferredOutputRoute == "device:${dev.id}" ||
                        (preferredOutputRoute == "auto" &&
                            ((kind == "bluetooth" && hasBt) || (kind == "headphone" && !hasBt && hasWired))))
                )
            )
        }

        val actualActiveKind = when {
            hasBt -> "bluetooth"
            hasWired -> "headphone"
            else -> "speaker"
        }

        list.add(
            mapOf(
                "id" to "auto",
                "name" to "自动（跟随系统切换）",
                "kind" to "auto",
                "connected" to true,
                "active" to (preferredOutputRoute == "auto")
            )
        )
        list.add(
            mapOf(
                "id" to "speaker",
                "name" to "手机扬声器（外放）",
                "kind" to "speaker",
                "connected" to true,
                "active" to (preferredOutputRoute == "speaker" ||
                    (preferredOutputRoute == "auto" && actualActiveKind == "speaker"))
            )
        )
        if (externalDevices.isNotEmpty()) {
            list.addAll(externalDevices)
        } else {
            list.add(
                mapOf(
                    "id" to "headphone_disconnected",
                    "name" to "耳机（未检测到有线或蓝牙耳机）",
                    "kind" to "headphone",
                    "connected" to false,
                    "active" to false
                )
            )
        }
        return list
    }

    private fun applyAndroidAudioOutputRoute(deviceId: String): String {
        if (deviceId == "auto") {
            return "auto"
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val outputs = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
            val hasExternal = outputs.any {
                it.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                    it.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                    it.type == AudioDeviceInfo.TYPE_BLE_SPEAKER ||
                    it.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                    it.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                    it.type == AudioDeviceInfo.TYPE_USB_HEADSET ||
                    it.type == AudioDeviceInfo.TYPE_USB_DEVICE
            }
            if (!hasExternal && deviceId == "speaker") {
                return "already_speaker"
            }
            if (!hasExternal && deviceId.startsWith("headphone")) {
                return "no_headphone"
            }
        }
        openSystemMediaOutputSwitcher()
        return "opened_switcher"
    }

    private fun openSystemMediaOutputSwitcher(): Boolean {
        return try {
            val intent = Intent("com.android.systemui.action.LAUNCH_MEDIA_OUTPUT_DIALOG").apply {
                setPackage("com.android.systemui")
                putExtra("package_name", packageName)
                AndroidPlaybackBridge.mediaSessionToken?.let { token ->
                    putExtra("key_media_session_token", token)
                }
            }
            sendBroadcast(intent)
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            am.adjustStreamVolume(AudioManager.STREAM_MUSIC, 0, AudioManager.FLAG_SHOW_UI)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun ensureNotificationPermissionOnce() {
        if (notifPermissionRequested) return
        notifPermissionRequested = true
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                PackageManager.PERMISSION_GRANTED
            ) {
                requestPermissions(
                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                    REQ_NOTIF_PERMISSION
                )
            }
        }
    }

    private fun requiredAudioPermission(): String {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Manifest.permission.READ_MEDIA_AUDIO
        } else {
            Manifest.permission.READ_EXTERNAL_STORAGE
        }
    }

    private fun handleScanMediaAudio(result: MethodChannel.Result) {
        val perm = requiredAudioPermission()
        if (checkSelfPermission(perm) == PackageManager.PERMISSION_GRANTED) {
            queryAudioTracksAsync(result)
            return
        }
        pendingScanResult?.success(mapOf("granted" to false, "tracks" to emptyList<Any>()))
        pendingScanResult = result
        requestPermissions(arrayOf(perm), REQ_AUDIO_PERMISSION)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_AUDIO_PERMISSION) {
            val res = pendingScanResult
            pendingScanResult = null
            if (res != null) {
                val granted = grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED
                if (granted) {
                    queryAudioTracksAsync(res)
                } else {
                    res.success(
                        mapOf(
                            "granted" to false,
                            "tracks" to emptyList<Any>(),
                            "error" to "未获得读取设备音频权限"
                        )
                    )
                }
            }
        }
    }

    private fun queryAudioTracksAsync(result: MethodChannel.Result) {
        ioExecutor.execute {
            val tracks = mutableListOf<Map<String, Any>>()
            try {
                val projection = arrayOf(
                    MediaStore.Audio.Media.DATA,
                    MediaStore.Audio.Media.TITLE,
                    MediaStore.Audio.Media.ARTIST,
                    MediaStore.Audio.Media.ALBUM,
                    MediaStore.Audio.Media.DURATION
                )
                val selection = "${MediaStore.Audio.Media.IS_MUSIC} != 0"
                val sortOrder = "${MediaStore.Audio.Media.TITLE} ASC"
                contentResolver.query(
                    MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                    projection,
                    selection,
                    null,
                    sortOrder
                )?.use { cursor ->
                    val dataIdx = cursor.getColumnIndex(MediaStore.Audio.Media.DATA)
                    val titleIdx = cursor.getColumnIndex(MediaStore.Audio.Media.TITLE)
                    val artistIdx = cursor.getColumnIndex(MediaStore.Audio.Media.ARTIST)
                    val albumIdx = cursor.getColumnIndex(MediaStore.Audio.Media.ALBUM)
                    val durIdx = cursor.getColumnIndex(MediaStore.Audio.Media.DURATION)
                    while (cursor.moveToNext()) {
                        val path = if (dataIdx >= 0) cursor.getString(dataIdx) else null
                        if (path.isNullOrBlank()) continue
                        tracks.add(
                            mapOf(
                                "path" to path,
                                "title" to (if (titleIdx >= 0) cursor.getString(titleIdx) ?: "" else ""),
                                "artist" to (if (artistIdx >= 0) cursor.getString(artistIdx) ?: "" else ""),
                                "album" to (if (albumIdx >= 0) cursor.getString(albumIdx) ?: "" else ""),
                                "durationMs" to (if (durIdx >= 0) cursor.getLong(durIdx) else 0L)
                            )
                        )
                    }
                }
                runOnUiThread {
                    result.success(mapOf("granted" to true, "tracks" to tracks))
                }
            } catch (e: Throwable) {
                runOnUiThread {
                    result.success(
                        mapOf(
                            "granted" to true,
                            "tracks" to emptyList<Any>(),
                            "error" to (e.message ?: "扫描失败")
                        )
                    )
                }
            }
        }
    }

    private fun handleOpenUrl(url: String?, result: MethodChannel.Result) {
        val trimmed = url?.trim() ?: ""
        if (!trimmed.startsWith("https://") && !trimmed.startsWith("http://")) {
            result.success(false)
            return
        }
        try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(trimmed)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            result.success(true)
        } catch (_: Throwable) {
            result.success(false)
        }
    }

    private fun handlePickFolder(result: MethodChannel.Result) {
        pendingFolderResult?.success(null)
        pendingFolderResult = result
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
            startActivityForResult(intent, REQ_PICK_FOLDER)
        } catch (_: Throwable) {
            pendingFolderResult = null
            result.success(null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_PICK_FOLDER) {
            val res = pendingFolderResult
            pendingFolderResult = null
            if (res == null) return
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                res.success(null)
                return
            }
            val uri = data.data!!
            val lastSeg = uri.lastPathSegment ?: ""
            val resolved = if (lastSeg.startsWith("primary:")) {
                val rel = lastSeg.removePrefix("primary:")
                val root = Environment.getExternalStorageDirectory().absolutePath
                if (rel.isEmpty()) root else "$root/$rel"
            } else {
                null
            }
            res.success(resolved)
        }
    }
}
