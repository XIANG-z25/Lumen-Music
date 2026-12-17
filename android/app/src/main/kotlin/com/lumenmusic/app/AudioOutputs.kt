package com.lumenmusic.app

import android.content.Context
import android.content.Intent
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build

/** Lists audio outputs and opens the system's output switcher. */
object AudioOutputs {
    private var preferredRoute: String = "auto"

    fun query(context: Context): List<Map<String, Any>> {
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
        val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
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
                    "active" to (preferredRoute == "device:${dev.id}" ||
                        (preferredRoute == "auto" &&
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
                "active" to (preferredRoute == "auto")
            )
        )
        list.add(
            mapOf(
                "id" to "speaker",
                "name" to "手机扬声器（外放）",
                "kind" to "speaker",
                "connected" to true,
                "active" to (preferredRoute == "speaker" ||
                    (preferredRoute == "auto" && actualActiveKind == "speaker"))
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

    fun setRoute(context: Context, deviceId: String): String {
        preferredRoute = deviceId
        if (deviceId == "auto") {
            return "auto"
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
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
        openSystemSwitcher(context)
        return "opened_switcher"
    }

    fun openSystemSwitcher(context: Context): Boolean {
        return try {
            val intent = Intent("com.android.systemui.action.LAUNCH_MEDIA_OUTPUT_DIALOG").apply {
                setPackage("com.android.systemui")
                putExtra("package_name", context.packageName)
                PlaybackHub.sessionToken?.let { token ->
                    putExtra("key_media_session_token", token)
                }
            }
            context.sendBroadcast(intent)
            val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            am.adjustStreamVolume(AudioManager.STREAM_MUSIC, 0, AudioManager.FLAG_SHOW_UI)
            true
        } catch (_: Throwable) {
            false
        }
    }
}
