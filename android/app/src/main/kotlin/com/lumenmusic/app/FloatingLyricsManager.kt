package com.lumenmusic.app

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.RectF
import android.graphics.Typeface
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.text.TextPaint
import android.text.TextUtils
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import io.flutter.plugin.common.MethodChannel
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

object FloatingLyricsManager {
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    var channel: MethodChannel? = null

    private var appContext: Context? = null
    private var windowManager: WindowManager? = null
    private var lyricsView: FloatingLyricsCanvasView? = null
    private var layoutParams: WindowManager.LayoutParams? = null

    private var enabled = false
    private var locked = false
    private var twoLineMode = true
    private var karaokeHighlight = true
    private var fontSizeSp = 22f
    private var fontWeight = 700
    private var fontFamily = ""
    private var activeColor = 0xFFFA243C.toInt()
    private var inactiveColor = 0xFFF2F2F7.toInt()
    private var strokeColor = 0xE6000000.toInt()
    private var strokeWidthDp = 1.6f
    private var backgroundColor = 0xFF141418.toInt()
    private var backgroundOpacity = 0.42f
    private var cornerRadiusDp = 14f
    private var textAlign = 1 // 0 left, 1 center, 2 right
    private var savedX: Int? = null
    private var savedY: Int? = null

    private var mainLine = "Lumen Music"
    private var subLine = ""
    private var isPlaying = false
    private var lineProgress = 1.0f

    fun hasOverlayPermission(context: Context): Boolean {
        return Settings.canDrawOverlays(context)
    }

    fun setVisible(context: Context, visible: Boolean) {
        appContext = context.applicationContext
        enabled = visible
        mainHandler.post {
            if (visible) {
                ensureShown()
            } else {
                hideInternal()
            }
        }
    }

    fun updateConfig(context: Context, args: Map<*, *>) {
        appContext = context.applicationContext
        enabled = (args["enabled"] as? Boolean) ?: enabled
        locked = (args["locked"] as? Boolean) ?: locked
        twoLineMode = (args["twoLineMode"] as? Boolean) ?: twoLineMode
        karaokeHighlight = (args["karaokeHighlight"] as? Boolean) ?: karaokeHighlight
        fontSizeSp = ((args["fontSize"] as? Number)?.toFloat() ?: fontSizeSp)
            .coerceIn(14f, 44f)
        fontWeight = ((args["fontWeight"] as? Number)?.toInt() ?: fontWeight)
            .coerceIn(400, 800)
        fontFamily = (args["fontFamily"] as? String) ?: fontFamily
        activeColor = (args["activeColorValue"] as? Number)?.toInt() ?: activeColor
        inactiveColor = (args["inactiveColorValue"] as? Number)?.toInt() ?: inactiveColor
        strokeColor = (args["strokeColorValue"] as? Number)?.toInt() ?: strokeColor
        strokeWidthDp = ((args["strokeWidth"] as? Number)?.toFloat() ?: strokeWidthDp)
            .coerceIn(0f, 4.5f)
        backgroundColor = (args["backgroundColorValue"] as? Number)?.toInt() ?: backgroundColor
        backgroundOpacity = ((args["backgroundOpacity"] as? Number)?.toFloat() ?: backgroundOpacity)
            .coerceIn(0f, 0.92f)
        cornerRadiusDp = ((args["cornerRadius"] as? Number)?.toFloat() ?: cornerRadiusDp)
            .coerceIn(0f, 28f)
        textAlign = when (args["textAlign"] as? String) {
            "left" -> 0
            "right" -> 2
            else -> 1
        }
        val wx = (args["windowX"] as? Number)?.toInt()
        val wy = (args["windowY"] as? Number)?.toInt()
        if (wx != null && wy != null) {
            savedX = wx
            savedY = wy
        } else if (!args.containsKey("windowX") && !args.containsKey("windowY")) {
            savedX = null
            savedY = null
        }

        mainHandler.post {
            if (enabled) {
                ensureShown()
                applyParamsUpdate()
                lyricsView?.invalidate()
            } else {
                hideInternal()
            }
        }
    }

    fun updateLyricState(args: Map<*, *>) {
        val m = (args["mainLine"] as? String).orEmpty()
        val nextMain = if (m.isNotEmpty()) m else "Lumen Music"
        val nextSub = (args["subLine"] as? String).orEmpty()
        val nextPlaying = (args["isPlaying"] as? Boolean) ?: isPlaying
        val nextProgress = ((args["lineProgress"] as? Number)?.toFloat() ?: 1.0f)
            .coerceIn(0f, 1f)
        if (nextMain == mainLine &&
            nextSub == subLine &&
            nextPlaying == isPlaying &&
            abs(nextProgress - lineProgress) < 0.002f) {
            return
        }
        mainLine = nextMain
        subLine = nextSub
        isPlaying = nextPlaying
        lineProgress = nextProgress
        mainHandler.post {
            lyricsView?.invalidate()
        }
    }

    fun setLocked(isLocked: Boolean) {
        locked = isLocked
        mainHandler.post {
            if (lyricsView != null) {
                lyricsView?.setToolbarVisible(false)
                applyParamsUpdate()
                lyricsView?.invalidate()
            }
        }
    }

    fun destroy() {
        enabled = false
        mainHandler.post { hideInternal() }
    }

    private fun ensureShown() {
        val ctx = appContext ?: return
        if (!hasOverlayPermission(ctx)) return
        if (lyricsView != null) return

        val wm = ctx.getSystemService(Context.WINDOW_SERVICE) as WindowManager
        windowManager = wm
        val dm = ctx.resources.displayMetrics
        val overlayWidth = (dm.widthPixels * 0.90f).roundToInt().coerceAtLeast(320)

        val overlayType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        var flags = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN
        if (locked) {
            flags = flags or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
        }

        val params = WindowManager.LayoutParams(
            overlayWidth,
            WindowManager.LayoutParams.WRAP_CONTENT,
            overlayType,
            flags,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
            x = savedX ?: 0
            y = savedY ?: (dm.density * 88f).roundToInt()
        }
        val view = FloatingLyricsCanvasView(ctx, dm.density)
        layoutParams = params
        lyricsView = view
        try {
            wm.addView(view, params)
        } catch (_: Throwable) {
            lyricsView = null
            layoutParams = null
        }
    }

    private fun applyParamsUpdate() {
        val wm = windowManager ?: return
        val view = lyricsView ?: return
        val params = layoutParams ?: return

        var flags = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN
        if (locked) {
            flags = flags or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
        }
        params.flags = flags
        if (savedX != null && savedY != null) {
            params.x = savedX!!
            params.y = savedY!!
        }
        try {
            view.requestLayout()
            wm.updateViewLayout(view, params)
        } catch (_: Throwable) {
        }
    }

    private fun hideInternal() {
        val view = lyricsView ?: return
        try {
            windowManager?.removeViewImmediate(view)
        } catch (_: Throwable) {
        }
        lyricsView = null
        layoutParams = null
    }

    private fun dispatchAction(action: String, extras: Map<String, Any> = emptyMap()) {
        val payload = HashMap<String, Any>(extras)
        payload["action"] = action
        mainHandler.post {
            channel?.invokeMethod("onDesktopLyricsAction", payload)
        }
    }

    private fun updateWindowPosition(x: Int, y: Int, save: Boolean) {
        val wm = windowManager ?: return
        val view = lyricsView ?: return
        val params = layoutParams ?: return
        params.x = x
        params.y = y
        try {
            wm.updateViewLayout(view, params)
        } catch (_: Throwable) {
        }
        if (save) {
            savedX = x
            savedY = y
            dispatchAction(
                "positionChanged",
                mapOf("x" to x.toDouble(), "y" to y.toDouble())
            )
        }
    }

    @SuppressLint("ViewConstructor")
    private class FloatingLyricsCanvasView(
        context: Context,
        private val density: Float
    ) : View(context) {
        private data class Btn(val rect: RectF, val action: String, val label: String)

        private val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        private val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 1f * density
            color = Color.argb(60, 255, 255, 255)
        }
        private val btnPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        private val btnTextPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(240, 255, 255, 255)
            textAlign = Paint.Align.CENTER
            textSize = 11.5f * density
            typeface = Typeface.DEFAULT_BOLD
        }
        private val mainPaint = TextPaint(Paint.ANTI_ALIAS_FLAG)
        private val subPaint = TextPaint(Paint.ANTI_ALIAS_FLAG)
        private val strokePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeJoin = Paint.Join.ROUND
        }

        private val buttons = ArrayList<Btn>()
        private var showToolbar = false
        private val hideToolbarRunnable = Runnable {
            setToolbarVisible(false)
        }

        private var downRawX = 0f
        private var downRawY = 0f
        private var startParamX = 0
        private var startParamY = 0
        private var dragging = false

        fun setToolbarVisible(visible: Boolean) {
            mainHandler.removeCallbacks(hideToolbarRunnable)
            if (showToolbar != visible) {
                showToolbar = visible
                requestLayout()
                invalidate()
            }
            if (visible) {
                mainHandler.postDelayed(hideToolbarRunnable, 3600L)
            }
        }

        private fun resolveTypeface(): Typeface {
            val base = when (fontFamily) {
                "serif" -> Typeface.SERIF
                "monospace" -> Typeface.MONOSPACE
                else -> Typeface.SANS_SERIF
            }
            val style = if (fontWeight >= 600) Typeface.BOLD else Typeface.NORMAL
            return Typeface.create(base, style)
        }

        override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
            val w = MeasureSpec.getSize(widthMeasureSpec).coerceAtLeast((280 * density).roundToInt())
            val mainPx = (fontSizeSp * 0.78f).coerceIn(13f, 34f) * density
            val subPx = (mainPx * 0.64f).coerceAtLeast(11f * density)
            val showSub = twoLineMode && subLine.isNotEmpty()
            val toolbarH = if (showToolbar && !locked) 34f * density else 0f
            val h = (16f * density + toolbarH + mainPx * 1.38f + (if (showSub) subPx * 1.42f + 4f * density else 0f))
                .roundToInt()
            setMeasuredDimension(w, h)
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val w = width.toFloat()
            val h = height.toFloat()
            val toolbarVisible = showToolbar && !locked
            val alphaFloat = if (toolbarVisible) max(backgroundOpacity, 0.56f) else backgroundOpacity

            if (alphaFloat > 0.01f) {
                val baseRgb = backgroundColor and 0x00FFFFFF
                bgPaint.color = ((alphaFloat * 255f).roundToInt().coerceIn(0, 255) shl 24) or baseRgb
                val rad = cornerRadiusDp * density
                val rect = RectF(1f, 1f, w - 1f, h - 1f)
                canvas.drawRoundRect(rect, rad, rad, bgPaint)
                if (toolbarVisible) {
                    canvas.drawRoundRect(rect, rad, rad, borderPaint)
                }
            }

            buttons.clear()
            var topY = 10f * density
            if (toolbarVisible) {
                val defs = arrayOf(
                    "prev" to "上一",
                    "playPause" to if (isPlaying) "暂停" else "播放",
                    "next" to "下一",
                    "toggleLock" to "锁定",
                    "close" to "关闭"
                )
                val bw = 44f * density
                val bh = 24f * density
                val gap = 7f * density
                val totalW = defs.size * bw + (defs.size - 1) * gap
                var sx = max(8f * density, (w - totalW) / 2f)
                val sy = 6f * density
                btnPaint.color = Color.argb(46, 255, 255, 255)
                val btnTextOffset = -(btnTextPaint.descent() + btnTextPaint.ascent()) / 2f

                for ((act, lbl) in defs) {
                    val rf = RectF(sx, sy, sx + bw, sy + bh)
                    buttons.add(Btn(rf, act, lbl))
                    canvas.drawRoundRect(rf, 7f * density, 7f * density, btnPaint)
                    canvas.drawText(lbl, rf.centerX(), rf.centerY() + btnTextOffset, btnTextPaint)
                    sx += bw + gap
                }
                topY += 32f * density
            }

            val tf = resolveTypeface()
            val mainPx = (fontSizeSp * 0.78f).coerceIn(13f, 34f) * density
            val subPx = (mainPx * 0.64f).coerceAtLeast(11f * density)
            val padX = 16f * density
            val maxTextW = max(60f, w - padX * 2f)

            mainPaint.typeface = tf
            mainPaint.textSize = mainPx
            val fittedMain = TextUtils.ellipsize(mainLine, mainPaint, maxTextW, TextUtils.TruncateAt.END).toString()
            val mainTw = min(maxTextW, mainPaint.measureText(fittedMain))
            val mainStartX = when (textAlign) {
                0 -> padX
                2 -> w - padX - mainTw
                else -> (w - mainTw) / 2f
            }
            val mainBaseline = topY - mainPaint.ascent()

            if (strokeWidthDp > 0.05f) {
                strokePaint.typeface = tf
                strokePaint.textSize = mainPx
                strokePaint.color = strokeColor
                strokePaint.strokeWidth = strokeWidthDp * density * 1.8f
                canvas.drawText(fittedMain, mainStartX, mainBaseline, strokePaint)
            }

            mainPaint.color = inactiveColor
            canvas.drawText(fittedMain, mainStartX, mainBaseline, mainPaint)

            val prog = if (karaokeHighlight) lineProgress else 1.0f
            if (prog > 0.005f && mainTw > 1f) {
                canvas.save()
                canvas.clipRect(mainStartX - 2f, 0f, mainStartX + mainTw * prog + 2f, h)
                mainPaint.color = activeColor
                canvas.drawText(fittedMain, mainStartX, mainBaseline, mainPaint)
                canvas.restore()
            }

            if (twoLineMode && subLine.isNotEmpty()) {
                subPaint.typeface = Typeface.create(tf, Typeface.NORMAL)
                subPaint.textSize = subPx
                val fittedSub = TextUtils.ellipsize(subLine, subPaint, maxTextW, TextUtils.TruncateAt.END).toString()
                val subTw = min(maxTextW, subPaint.measureText(fittedSub))
                val subStartX = when (textAlign) {
                    0 -> padX
                    2 -> w - padX - subTw
                    else -> (w - subTw) / 2f
                }
                val subBaseline = mainBaseline + mainPaint.descent() + 4f * density - subPaint.ascent()

                if (strokeWidthDp > 0.05f) {
                    strokePaint.typeface = subPaint.typeface
                    strokePaint.textSize = subPx
                    strokePaint.color = strokeColor
                    strokePaint.strokeWidth = strokeWidthDp * density * 1.3f
                    canvas.drawText(fittedSub, subStartX, subBaseline, strokePaint)
                }

                val subAlpha = ((Color.alpha(inactiveColor) * 0.88f).roundToInt()).coerceIn(0, 255)
                subPaint.color = (subAlpha shl 24) or (inactiveColor and 0x00FFFFFF)
                canvas.drawText(fittedSub, subStartX, subBaseline, subPaint)
            }
        }

        @SuppressLint("ClickableViewAccessibility")
        override fun onTouchEvent(event: MotionEvent): Boolean {
            if (locked) return false
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downRawX = event.rawX
                    downRawY = event.rawY
                    val wmLp = layoutParams as? WindowManager.LayoutParams
                    startParamX = wmLp?.x ?: 0
                    startParamY = wmLp?.y ?: 0
                    dragging = false
                    return true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = event.rawX - downRawX
                    val dy = event.rawY - downRawY
                    if (!dragging && (abs(dx) > 6f * density || abs(dy) > 6f * density)) {
                        dragging = true
                    }
                    if (dragging) {
                        updateWindowPosition(
                            (startParamX + dx).roundToInt(),
                            (startParamY + dy).roundToInt().coerceAtLeast(0),
                            save = false
                        )
                    }
                    return true
                }
                MotionEvent.ACTION_UP -> {
                    if (dragging) {
                        val wmLp = layoutParams as? WindowManager.LayoutParams
                        val finalX = wmLp?.x ?: startParamX
                        val finalY = wmLp?.y ?: startParamY
                        updateWindowPosition(finalX, finalY, save = true)
                        return true
                    }
                    val lx = event.x
                    val ly = event.y
                    if (showToolbar) {
                        for (btn in buttons) {
                            if (btn.rect.contains(lx, ly)) {
                                dispatchAction(btn.action)
                                if (btn.action == "toggleLock" || btn.action == "close") {
                                    setToolbarVisible(false)
                                } else {
                                    setToolbarVisible(true)
                                }
                                return true
                            }
                        }
                    }
                    setToolbarVisible(!showToolbar)
                    return true
                }
            }
            return super.onTouchEvent(event)
        }
    }
}
