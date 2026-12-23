package com.brewlog.app

import androidx.compose.ui.unit.dp
import com.brewlog.app.ui.components.WindowShape
import org.junit.Assert.assertEquals
import org.junit.Test

class WindowShapeTest {
    @Test
    fun outerScreensAndPhonesKeepThePhoneLayout() {
        assertEquals(WindowShape.PHONE, WindowShape.of(360.dp, 780.dp, halfFolded = false))
        assertEquals(WindowShape.PHONE, WindowShape.of(432.dp, 768.dp, halfFolded = false))
    }

    @Test
    fun unfoldedScreensGetTwoColumnsEitherWayUp() {
        assertEquals(WindowShape.WIDE, WindowShape.of(752.dp, 835.dp, halfFolded = false))
        assertEquals(WindowShape.WIDE, WindowShape.of(835.dp, 752.dp, halfFolded = false))
        assertEquals(WindowShape.WIDE, WindowShape.of(864.dp, 864.dp, halfFolded = false))
    }

    @Test
    fun splitScreenWithoutRoomForTwoColumnsKeepsThePhoneLayout() {
        assertEquals(WindowShape.PHONE, WindowShape.of(370.dp, 835.dp, halfFolded = false))
        assertEquals(WindowShape.PHONE, WindowShape.of(752.dp, 410.dp, halfFolded = false))
    }

    @Test
    fun halfFoldedOnTheTableFollowsTheHinge() {
        assertEquals(WindowShape.TABLETOP, WindowShape.of(835.dp, 752.dp, halfFolded = true))
    }

    /** Next to each other, the numbers and the chart don't fit there: the weight would be cut off. */
    @Test
    fun halfFoldedFlipPhonesKeepThePhoneLayout() {
        assertEquals(WindowShape.PHONE, WindowShape.of(411.dp, 960.dp, halfFolded = true))
        assertEquals(WindowShape.PHONE, WindowShape.of(360.dp, 880.dp, halfFolded = true))
        assertEquals(WindowShape.TABLETOP, WindowShape.of(600.dp, 700.dp, halfFolded = true))
    }
}
