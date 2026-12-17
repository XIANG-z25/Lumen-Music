package com.lumenmusic.app

import android.app.Application
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Handler
import android.os.Looper
import android.view.View
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowSettings
import org.robolectric.util.ReflectionHelpers
import java.time.Duration

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class FloatingLyricsTest {
    private val app: Application = RuntimeEnvironment.getApplication()
    private val looper: Looper = field<Handler>("lyricsHandler")!!.looper

    private val song = NowPlaying(
        mediaId = "W:1",
        title = "Title",
        artist = "Artist",
        durationMs = 60_000,
        isPlaying = true,
        lyrics = LyricTimeline.fromMap(
            1,
            mapOf(
                "starts" to intArrayOf(1_000, 5_000),
                "ends" to intArrayOf(3_000, -1),
                "texts" to listOf("first", "second"),
                "translations" to listOf("", "第二")
            )
        )
    )

    private fun <T> field(name: String): T? =
        ReflectionHelpers.getStaticField<T?>(FloatingLyricsManager::class.java, name)

    private fun settle(advance: Duration = Duration.ZERO) = shadowOf(looper).idleFor(advance)

    private fun show(vararg config: Pair<String, Any?>) {
        ShadowSettings.setCanDrawOverlays(true)
        FloatingLyricsManager.updateConfig(app, mapOf("enabled" to true, "locked" to false) + config)
        settle()
    }

    @After
    fun tearDown() {
        FloatingLyricsManager.setNowPlaying(NowPlaying(), PlaybackPoint.ZERO)
        FloatingLyricsManager.destroy()
        settle()
    }

    @Test
    fun advancesLinesAndHighlightByItself() {
        show("karaokeHighlight" to true, "twoLineMode" to true, "showTranslation" to true)
        FloatingLyricsManager.setNowPlaying(song, PlaybackPoint(0, true))
        settle()
        assertEquals("Title", field<String>("mainLine"))
        assertEquals("first", field<String>("subLine"))

        settle(Duration.ofMillis(2_000))
        assertEquals("first", field<String>("mainLine"))
        assertEquals("second", field<String>("subLine"))
        assertEquals(0.5f, field<Float>("lineProgress")!!, 0.05f)

        settle(Duration.ofMillis(3_100))
        assertEquals("second", field<String>("mainLine"))
        assertEquals("第二", field<String>("subLine"))
    }

    @Test
    fun sleepsWhilePausedOrScreenIsOff() {
        show("karaokeHighlight" to true)
        FloatingLyricsManager.setNowPlaying(song, PlaybackPoint(1_500, true))
        settle()
        assertTrue(shadowOf(looper).nextScheduledTaskTime > Duration.ZERO)

        FloatingLyricsManager.setScreenOn(false)
        settle()
        assertEquals(Duration.ZERO, shadowOf(looper).nextScheduledTaskTime)

        FloatingLyricsManager.setScreenOn(true)
        FloatingLyricsManager.setNowPlaying(song.copy(isPlaying = false), PlaybackPoint(1_500, false))
        settle()
        assertEquals(Duration.ZERO, shadowOf(looper).nextScheduledTaskTime)
    }

    @Test
    fun drawsInEveryStyle() {
        for (align in listOf("left", "center", "right")) {
            show("textAlign" to align, "twoLineMode" to true, "strokeWidth" to 2.0)
            FloatingLyricsManager.setNowPlaying(song, PlaybackPoint(2_000, true))
            settle()
            val view = field<View>("lyricsView")
            assertNotNull(view)
            var drawn = false
            Handler(looper).post {
                view!!.measure(
                    View.MeasureSpec.makeMeasureSpec(900, View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.UNSPECIFIED
                )
                view.layout(0, 0, view.measuredWidth, view.measuredHeight)
                view.draw(Canvas(Bitmap.createBitmap(900, 300, Bitmap.Config.ARGB_8888)))
                drawn = true
            }
            settle()
            assertTrue(drawn)
        }
        FloatingLyricsManager.setVisible(app, false)
        settle()
        assertNull(field<View>("lyricsView"))
    }
}
