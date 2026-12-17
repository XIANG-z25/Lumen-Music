package com.lumenmusic.app

import android.app.Activity
import android.app.Application
import android.os.Looper
import android.view.Display
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowDisplayManager
import org.robolectric.util.ReflectionHelpers
import org.robolectric.util.ReflectionHelpers.ClassParameter
import java.time.Duration

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class RefreshRateControllerTest {
    private lateinit var activity: Activity
    private lateinit var controller: RefreshRateController

    private fun mode(id: Int, width: Int, height: Int, rate: Float): Display.Mode =
        ReflectionHelpers.callConstructor(
            Display.Mode::class.java,
            ClassParameter.from(Int::class.java, id),
            ClassParameter.from(Int::class.java, width),
            ClassParameter.from(Int::class.java, height),
            ClassParameter.from(Float::class.java, rate)
        )

    private fun wanted() = activity.window.attributes.preferredDisplayModeId

    @Before
    fun setUp() {
        ShadowDisplayManager.setSupportedModes(
            Display.DEFAULT_DISPLAY,
            // Robolectric's display always runs in mode 0.
            mode(0, 1080, 2400, 90f),
            mode(1, 1080, 2400, 60f),
            mode(2, 1080, 2400, 120f),
            mode(3, 1440, 3200, 144f)
        )
        activity = Robolectric.buildActivity(Activity::class.java).setup().get()
        controller = RefreshRateController(activity)
        RefreshRateController.mode = RefreshRateController.Mode.SMART
    }

    @Test
    fun smartModeRaisesTheRateOnTouchAndReleasesIt() {
        controller.onResume()
        assertEquals(0, wanted())

        controller.onTouch()
        // 144 Hz needs another resolution, which would make the screen flicker.
        assertEquals(2, wanted())

        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(4))
        controller.onTouch()
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(4))
        assertEquals("still within the hold time", 2, wanted())
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(3))
        assertEquals(0, wanted())
    }

    @Test
    fun smartModeRespectsBatterySaver() {
        shadowOf(
            RuntimeEnvironment.getApplication()
                .getSystemService(android.os.PowerManager::class.java)
        ).setIsPowerSaveMode(true)
        controller.onResume()
        controller.onTouch()
        assertEquals(0, wanted())
    }

    @Test
    fun fixedModes() {
        controller.onResume()
        RefreshRateController.mode = RefreshRateController.Mode.MAX
        controller.onModeChanged()
        assertEquals(2, wanted())
        RefreshRateController.mode = RefreshRateController.Mode.STANDARD
        controller.onModeChanged()
        assertEquals(1, wanted())
        controller.onPause()
        assertEquals(0, wanted())
        assertEquals(120f, controller.highestRate())
    }
}
