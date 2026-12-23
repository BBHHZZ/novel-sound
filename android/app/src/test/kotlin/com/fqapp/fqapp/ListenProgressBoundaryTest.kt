package com.fqapp.fqapp

import org.junit.Assert.assertEquals
import org.junit.Test

class ListenProgressBoundaryTest {
    @Test
    fun fractionalRateWakesWhenThePercentActuallyIncreases() {
        val chapter = ListenProgress(0, 631_101, 1.25f, true, 0)
        assertEquals(0, chapter.percentAt(5_049))
        assertEquals(1, chapter.percentAt(5_050))
        val delay = requireNotNull(chapter.nextUpdateDelayMs(0))
        assertEquals(5_050L, delay)
    }

    @Test
    fun minuteBoundaryUsesTheSameIntegerPositionAsTheLabel() {
        val chapter = ListenProgress(0, 1_566_501, 1.3f, true, 0)
        assertEquals(21L, chapter.remainingMinutesAt(5_001))
        assertEquals(20L, chapter.remainingMinutesAt(5_002))
        assertEquals(5_002L, chapter.nextUpdateDelayMs(0))
    }

    @Test
    fun schedulingMidTickKeepsTheOriginalClockAnchor() {
        val chapter = ListenProgress(0, 631_101, 1.25f, true, 100)
        assertEquals(4_047L, chapter.nextUpdateDelayMs(1_103))
        assertEquals(1_000L, chapter.nextUpdateDelayMs(5_149))
    }
}
