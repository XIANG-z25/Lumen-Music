package com.lumenmusic.app

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/**
 * The Flutter engine and the channels that must keep working without an
 * activity: music keeps playing in Dart after the activity has been destroyed.
 */
object AppChannels {
    private const val MEDIA_CHANNEL = "com.lumenmusic/android_media"
    private const val DESKTOP_LYRICS_CHANNEL = "com.lumenmusic/desktop_lyrics"

    private val mainHandler = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null
    private var activityRef = WeakReference<MainActivity>(null)

    @Volatile
    private var mediaChannel: MethodChannel? = null

    @Volatile
    private var lyricsChannel: MethodChannel? = null

    private var dartReady = false
    private var openNowPlayingWhenReady = false

    var activity: MainActivity?
        get() = activityRef.get()
        set(value) {
            activityRef = WeakReference(value)
        }

    /** Returns the process-wide engine, creating it on first use. Main thread only. */
    fun obtainEngine(context: Context, dartVmArgs: Array<String>): FlutterEngine {
        engine?.let { return it }
        val app = context.applicationContext
        return FlutterEngine(app, dartVmArgs).also {
            engine = it
            bind(app, it)
        }
    }

    fun dispatch(method: String, argument: Any? = null) {
        val channel = mediaChannel ?: return
        mainHandler.post { channel.invokeMethod(method, argument) }
    }

    /** Opens the player page, waiting for Dart to start on a cold launch. */
    fun openNowPlaying() {
        if (dartReady) dispatch("openNowPlaying") else openNowPlayingWhenReady = true
    }

    fun dispatchLyricsAction(payload: Map<String, Any>) {
        val channel = lyricsChannel ?: return
        mainHandler.post { channel.invokeMethod("onDesktopLyricsAction", payload) }
    }

    /** Asks Dart for one of the browsable song lists. [onResult] runs on the main thread. */
    fun browse(list: String, onResult: (List<Map<*, *>>) -> Unit) {
        val channel = mediaChannel
        if (channel == null) {
            onResult(emptyList())
            return
        }
        mainHandler.post {
            channel.invokeMethod("browse", list, object : MethodChannel.Result {
                override fun success(result: Any?) =
                    onResult((result as? List<*>)?.filterIsInstance<Map<*, *>>() ?: emptyList())

                override fun error(code: String, message: String?, details: Any?) =
                    onResult(emptyList())

                override fun notImplemented() = onResult(emptyList())
            })
        }
    }

    private fun bind(app: Context, engine: FlutterEngine) {
        val messenger = engine.dartExecutor.binaryMessenger
        mediaChannel = MethodChannel(messenger, MEDIA_CHANNEL).apply {
            setMethodCallHandler { call, result ->
                if (!dartReady) {
                    dartReady = true
                    if (openNowPlayingWhenReady) dispatch("openNowPlaying")
                }
                onMediaCall(app, call, result)
            }
        }
        lyricsChannel = MethodChannel(messenger, DESKTOP_LYRICS_CHANNEL).apply {
            setMethodCallHandler { call, result -> onLyricsCall(app, call, result) }
        }
    }

    private fun onMediaCall(app: Context, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "updateNowPlaying" -> {
                activity?.ensureNotificationPermissionOnce()
                (call.arguments as? Map<*, *>)?.let { PlaybackHub.update(app, it) }
                result.success(null)
            }
            "requestAudioFocus" -> {
                PlaybackHub.requestFocus(app)
                result.success(null)
            }
            "abandonAudioFocus" -> {
                PlaybackHub.abandonFocus()
                result.success(null)
            }
            "stopService" -> {
                PlaybackHub.stop()
                result.success(null)
            }
            "getAudioOutputDevices" -> result.success(AudioOutputs.query(app))
            "setAudioOutputRoute" ->
                result.success(AudioOutputs.setRoute(app, call.argument("deviceId") ?: "auto"))
            "openMediaOutputSwitcher" -> result.success(AudioOutputs.openSystemSwitcher(app))
            "setRefreshRateMode" -> {
                RefreshRateController.mode =
                    RefreshRateController.Mode.fromId(call.argument("mode"))
                activity?.refreshRate?.onModeChanged()
                result.success(null)
            }
            "maxRefreshRate" -> result.success(activity?.refreshRate?.highestRate()?.toDouble())
            "hasSystemMediaCard" -> result.success(VivoMusicCard.isShownFor(app.packageName))
            "openQuietNotificationSettings" -> result.success(openQuietNotificationSettings(app))
            "moveTaskToBack" -> {
                activity?.moveTaskToBack(true)
                result.success(null)
            }
            "exitApp" -> {
                result.success(null)
                PlaybackHub.stop()
                activity?.finishAndRemoveTask()
                // The engine outlives the activity, so ending the app means ending
                // the process. The delay lets the service and window close first.
                mainHandler.postDelayed({ Process.killProcess(Process.myPid()) }, 400L)
            }
            else -> result.notImplemented()
        }
    }

    private fun onLyricsCall(app: Context, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "hasOverlayPermission" ->
                result.success(FloatingLyricsManager.hasOverlayPermission(app))
            "requestOverlayPermission" -> {
                val granted = FloatingLyricsManager.hasOverlayPermission(app)
                if (!granted) openOverlayPermissionSettings(app)
                result.success(granted)
            }
            "setVisible" -> {
                FloatingLyricsManager.setVisible(app, call.argument("visible") ?: false)
                result.success(true)
            }
            "updateConfig" -> {
                (call.arguments as? Map<*, *>)?.let { FloatingLyricsManager.updateConfig(app, it) }
                result.success(true)
            }
            "destroy" -> {
                FloatingLyricsManager.destroy()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun openQuietNotificationSettings(app: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        PlaybackNotification.createChannels(app)
        val channel = Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
            .putExtra(Settings.EXTRA_CHANNEL_ID, PlaybackNotification.QUIET_CHANNEL_ID)
        val allOfApp = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
        return listOf(channel, allOfApp).any { intent ->
            try {
                app.startActivity(
                    intent.putExtra(Settings.EXTRA_APP_PACKAGE, app.packageName)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
                true
            } catch (_: Throwable) {
                false
            }
        }
    }

    private fun openOverlayPermissionSettings(app: Context) {
        try {
            app.startActivity(
                Intent(
                    Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                    Uri.parse("package:${app.packageName}")
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
        } catch (_: Throwable) {
        }
    }
}
