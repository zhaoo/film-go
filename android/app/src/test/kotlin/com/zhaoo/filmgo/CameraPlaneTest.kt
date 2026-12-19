package com.zhaoo.filmgo

import java.nio.ByteBuffer
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test

class CameraPlaneTest {
    @Test
    fun meteringAveragesEachCellWithUnsignedLumaAndIgnoresPadding() {
        val data = ByteBuffer.wrap(byteArrayOf(
            99, 0, 0, 200.toByte(), 200.toByte(), 99, 99,
            100, 100, 240.toByte(), 240.toByte()
        ))
        data.position(1)
        val plane = CameraPlane(data, 6, 1)
        assertArrayEquals(byteArrayOf(50, 220.toByte()), plane.sampleGrid(4, 2, 2))
        assertEquals(1, data.position())
    }

    @Test
    fun portraitMeterGridUsesTheSensorAspectRatio() {
        val plane = CameraPlane(ByteBuffer.wrap(ByteArray(1344 * 720) { 117 }), 1344, 1)
        assertArrayEquals(ByteArray(96 * 54) { 117 }, plane.sampleGrid(1280, 720, 96))
    }

    private val expected = byteArrayOf(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12)
    private val luma = ByteBuffer.wrap(byteArrayOf(1, 2, 3, 4, 99, 5, 6, 7, 8))

    @Test
    fun planarChromaConvertsToVuOrder() {
        val y = CameraPlane(luma, 5, 1)
        val u = CameraPlane(ByteBuffer.wrap(byteArrayOf(10, 12)), 2, 1)
        val v = CameraPlane(ByteBuffer.wrap(byteArrayOf(9, 11)), 2, 1)
        assertArrayEquals(expected, nv21(4, 2, listOf(y, u, v)))
        assertEquals(0, luma.position())
    }

    @Test
    fun interleavedChromaRespectsEachBuffersStartingOffset() {
        val y = CameraPlane(luma, 5, 1)
        val uv = ByteBuffer.wrap(byteArrayOf(10, 9, 12, 11))
        val u = CameraPlane(uv, 4, 2)
        uv.position(1)
        val v = CameraPlane(uv, 4, 2)
        assertArrayEquals(expected, nv21(4, 2, listOf(y, u, v)))
    }
}
