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
import android.view.MotionEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterSurfaceView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterShellArgs
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        const val EXTRA_FROM_MEDIA_SESSION = "from_media_session"

        private const val SYSTEM_CHANNEL = "com.lumenmusic/android_system"
        private const val REQ_AUDIO_PERMISSION = 4001
        private const val REQ_PICK_FOLDER = 4002
        private const val REQ_NOTIF_PERMISSION = 4003
    }

    val refreshRate = RefreshRateController(this)

    private val ioExecutor = Executors.newSingleThreadExecutor()
    private var systemChannel: MethodChannel? = null
    private var pendingScanResult: MethodChannel.Result? = null
    private var pendingFolderResult: MethodChannel.Result? = null
    private var notifPermissionRequested = false
    private var audioDeviceCallback: AudioDeviceCallback? = null

    /** A shared engine keeps playback running when this activity is destroyed. */
    override fun provideFlutterEngine(context: Context): FlutterEngine =
        AppChannels.obtainEngine(context, FlutterShellArgs.fromIntent(intent).toArray())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AppChannels.activity = this
        systemChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SYSTEM_CHANNEL
        ).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "scanMediaAudio" -> handleScanMediaAudio(result)
                    "pickFolder" -> handlePickFolder(result)
                    "systemFontFiles" -> result.success(
                        SystemFontFiles.find(
                            this@MainActivity,
                            call.argument("samples") ?: emptyList(),
                        ),
                    )
                    "openUrl" -> handleOpenUrl(call.argument<String>("url"), result)
                    else -> result.notImplemented()
                }
            }
        }
        registerAudioDeviceWatcher()
        handleMediaLaunchIntent(intent)
    }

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

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleMediaLaunchIntent(intent)
    }

    private fun handleMediaLaunchIntent(intent: Intent?) {
        if (intent?.getBooleanExtra(EXTRA_FROM_MEDIA_SESSION, false) != true) return
        intent.removeExtra(EXTRA_FROM_MEDIA_SESSION)
        AppChannels.openNowPlaying()
    }

    override fun onDestroy() {
        unregisterAudioDeviceWatcher()
        if (AppChannels.activity === this) {
            AppChannels.activity = null
            systemChannel?.setMethodCallHandler(null)
        }
        ioExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun registerAudioDeviceWatcher() {
        if (audioDeviceCallback != null) return
        val callback = object : AudioDeviceCallback() {
            override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>?) =
                AppChannels.dispatch("audioDevicesChanged")

            override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>?) =
                AppChannels.dispatch("audioDevicesChanged")
        }
        getSystemService(AudioManager::class.java)
            .registerAudioDeviceCallback(callback, Handler(Looper.getMainLooper()))
        audioDeviceCallback = callback
    }

    private fun unregisterAudioDeviceWatcher() {
        val callback = audioDeviceCallback ?: return
        getSystemService(AudioManager::class.java).unregisterAudioDeviceCallback(callback)
        audioDeviceCallback = null
    }

    fun ensureNotificationPermissionOnce() {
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
