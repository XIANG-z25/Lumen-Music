package com.lumenmusic.app

import android.app.Activity
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.view.Display
import android.view.Surface
import android.view.SurfaceHolder
import android.view.SurfaceView
import kotlin.math.abs

/**
 * Asks the display for the refresh rate the UI currently benefits from.
 *
 * Many phones run apps they do not know at 60 Hz unless a window asks for more.
 * Asking permanently wastes power on a screen that is mostly still, so the smart
 * mode only holds the highest rate while the user is touching or scrolling.
 */
class RefreshRateController(private val activity: Activity) : SurfaceHolder.Callback {
    enum class Mode(val id: String) {
        SMART("smart"), MAX("max"), STANDARD("standard");

        companion object {
            fun fromId(id: String?): Mode = entries.firstOrNull { it.id == id } ?: SMART
        }
    }

    companion object {
        /** Outlasts the longest fling after the finger has left the screen. */
        private const val HOLD_MS = 6_000L

        @Volatile
        var mode: Mode = Mode.SMART
    }

    private val handler = Handler(Looper.getMainLooper())
    private var surfaceView: SurfaceView? = null
    private var resumed = false
    private var boosted = false
    private var lastTouchAt = 0L

    private val releaseWhenIdle = object : Runnable {
        override fun run() {
            val left = lastTouchAt + HOLD_MS - SystemClock.uptimeMillis()
            if (left > 0) {
                handler.postDelayed(this, left)
            } else {
                boosted = false
                apply()
            }
        }
    }

    fun attachSurface(view: SurfaceView) {
        surfaceView = view
        view.holder.addCallback(this)
    }

    fun onResume() {
        resumed = true
        apply()
    }

    fun onPause() {
        resumed = false
        cancelBoost()
        apply()
    }

    fun onModeChanged() {
        cancelBoost()
        apply()
    }

    fun onTouch() {
        lastTouchAt = SystemClock.uptimeMillis()
        if (mode != Mode.SMART || boosted || !resumed) return
        val power = activity.getSystemService(PowerManager::class.java)
        if (power?.isPowerSaveMode == true) return
        boosted = true
        apply()
        handler.postDelayed(releaseWhenIdle, HOLD_MS)
    }

    fun highestRate(): Float? = modes().maxOfOrNull { it.refreshRate }

    private fun cancelBoost() {
        handler.removeCallbacks(releaseWhenIdle)
        boosted = false
    }

    /** The wanted display mode, or `null` to leave the choice to the system. */
    private fun target(): Display.Mode? = when {
        !resumed -> null
        mode == Mode.MAX || (mode == Mode.SMART && boosted) ->
            modes().maxByOrNull { it.refreshRate }
        mode == Mode.STANDARD -> modes().minByOrNull { abs(it.refreshRate - 60f) }
        else -> null
    }

    private fun apply() {
        val target = target()
        val window = activity.window ?: return
        val modeId = target?.modeId ?: 0
        val attributes = window.attributes
        if (attributes.preferredDisplayModeId != modeId) {
            attributes.preferredDisplayModeId = modeId
            window.attributes = attributes
        }
        applyToSurface(target?.refreshRate ?: 0f)
    }

    private fun applyToSurface(rate: Float) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        val surface = surfaceView?.holder?.surface ?: return
        if (!surface.isValid) return
        try {
            surface.setFrameRate(rate, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT)
        } catch (_: Throwable) {
        }
    }

    /** Modes that differ from the current one only in refresh rate. */
    private fun modes(): List<Display.Mode> {
        // Activity.getDisplay() would need API 30 and throws while detached.
        @Suppress("DEPRECATION")
        val display = activity.windowManager.defaultDisplay ?: return emptyList()
        val current = display.mode
        return display.supportedModes.filter {
            it.physicalWidth == current.physicalWidth &&
                it.physicalHeight == current.physicalHeight
        }
    }

    override fun surfaceCreated(holder: SurfaceHolder) {
        applyToSurface(target()?.refreshRate ?: 0f)
    }

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {}

    override fun surfaceDestroyed(holder: SurfaceHolder) {}
}
