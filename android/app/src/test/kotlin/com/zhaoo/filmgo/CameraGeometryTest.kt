package com.zhaoo.filmgo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CameraGeometryTest {
    private val sensor = SensorArea(0, 0, 4000, 3000)

    @Test fun normalizesToFullFrameAtOneTimes() {
        assertEquals(24.0, equivalentMm(4f, 6f, 4f)!!, .001)
        assertNull(equivalentMm(4f, 0f, 0f))
    }

    @Test fun postZoomCoordinatesRespectTheStreamCrop() {
        assertEquals(SensorArea(1875, 1375, 250, 250), sensor.focus(.5, .5, 1280, 720))
        assertEquals(SensorArea(0, 375, 250, 250), sensor.focus(.0, .0, 1280, 720))
        assertEquals(SensorArea(3750, 2375, 250, 250), sensor.focus(1.0, 1.0, 1280, 720))
    }

    @Test fun legacyZoomMapsThePointInsideTheDigitalCrop() {
        val crop = sensor.zoomed(2f)
        assertEquals(SensorArea(1000, 750, 2000, 1500), crop)
        assertEquals(SensorArea(1438, 1718, 125, 125), crop.focus(.25, .75, 1280, 720))
    }

    @Test fun narrowerStreamCropsTheSides() {
        val area = sensor.focus(0.0, .5, 800, 800)
        assertEquals(500, area.left)
        assertEquals(1500, area.top + area.height / 2)
    }
}
