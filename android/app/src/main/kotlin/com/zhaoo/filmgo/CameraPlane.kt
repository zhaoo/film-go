package com.zhaoo.filmgo

import java.nio.ByteBuffer

/** A YUV_420_888 plane may start at an offset and have padding after each row. */
internal class CameraPlane(buffer: ByteBuffer, val rowStride: Int, val pixelStride: Int) {
    val bytes: ByteBuffer = buffer.slice()

    private fun value(x: Int, y: Int) = bytes.get(y * rowStride + x * pixelStride).toInt() and 255

    // Average the four quadrants of each metering cell to reduce aliasing on fine textures.
    fun sampleGrid(width: Int, height: Int, columns: Int): ByteArray {
        val rows = columns * height / width
        val grid = ByteArray(columns * rows)
        for (row in 0 until rows) {
            val top = (4 * row + 1) * height / (4 * rows)
            val bottom = (4 * row + 3) * height / (4 * rows)
            for (col in 0 until columns) {
                val left = (4 * col + 1) * width / (4 * columns)
                val right = (4 * col + 3) * width / (4 * columns)
                val sum = value(left, top) + value(right, top) + value(left, bottom) + value(right, bottom)
                grid[row * columns + col] = ((sum + 2) / 4).toByte()
            }
        }
        return grid
    }
}

// YuvImage accepts NV21: tightly packed luma, followed by alternating V and U.
internal fun nv21(width: Int, height: Int, planes: List<CameraPlane>): ByteArray {
    val output = ByteArray(width * height * 3 / 2)
    val y = planes[0]
    for (row in 0 until height) {
        y.bytes.position(row * y.rowStride)
        y.bytes.get(output, row * width, width)
    }
    for (index in 1..2) {
        val plane = planes[index]
        var dest = width * height + 2 - index
        for (row in 0 until height / 2) {
            val offset = row * plane.rowStride
            for (col in 0 until width / 2) {
                output[dest] = plane.bytes.get(offset + col * plane.pixelStride)
                dest += 2
            }
        }
    }
    return output
}
