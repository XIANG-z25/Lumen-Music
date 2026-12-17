package com.lumenmusic.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LyricTimelineTest {
    private val timeline = LyricTimeline.fromMap(
        7,
        mapOf(
            "starts" to intArrayOf(1_230, 5_000, 65_430),
            "ends" to intArrayOf(4_000, -1, -1),
            "texts" to listOf("one", "two", "three"),
            "translations" to listOf("一", "", "")
        )
    )

    @Test
    fun findsTheActiveLine() {
        assertEquals(-1, timeline.indexAt(0))
        assertEquals(0, timeline.indexAt(1_230))
        assertEquals(0, timeline.indexAt(4_999))
        assertEquals(2, timeline.indexAt(1_000_000))
    }

    @Test
    fun knowsWhenTheNextLineStarts() {
        assertEquals(1_230L, timeline.millisToNextLine(0))
        assertEquals(1_000L, timeline.millisToNextLine(4_000))
        assertNull(timeline.millisToNextLine(70_000))
        assertNull(LyricTimeline.EMPTY.millisToNextLine(0))
    }

    @Test
    fun resolvesLineEnds() {
        assertEquals(4_000L, timeline.endOf(0, 90_000))
        assertEquals(65_430L, timeline.endOf(1, 90_000))
        assertEquals(90_000L, timeline.endOf(2, 90_000))
        assertEquals(69_930L, timeline.endOf(2, 0))
    }

    @Test
    fun writesLrc() {
        assertEquals("[00:01.23]one\n[00:05.00]two\n[01:05.43]three\n", timeline.toLrc())
    }

    @Test
    fun rejectsMismatchedArrays() {
        val broken = LyricTimeline.fromMap(
            1,
            mapOf(
                "starts" to intArrayOf(1, 2),
                "ends" to intArrayOf(-1, -1),
                "texts" to listOf("only one"),
                "translations" to listOf("", "")
            )
        )
        assertTrue(broken.isEmpty)
    }
}
