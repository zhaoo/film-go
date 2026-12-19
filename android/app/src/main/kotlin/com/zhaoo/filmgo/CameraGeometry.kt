package com.zhaoo.filmgo

import kotlin.math.hypot
import kotlin.math.min
import kotlin.math.roundToInt

// Nominal full-frame equivalent at 1x, before the screen's additional cover crop.
internal fun equivalentMm(focal: Float, sensorWidth: Float, sensorHeight: Float): Double? {
    if (focal <= 0 || sensorWidth <= 0 || sensorHeight <= 0) return null
    return focal * hypot(36.0, 24.0) / hypot(sensorWidth.toDouble(), sensorHeight.toDouble())
}

internal data class SensorArea(val left: Int, val top: Int, val width: Int, val height: Int) {
    fun zoomed(ratio: Float): SensorArea {
        val w = (width / ratio).roundToInt()
        val h = (height / ratio).roundToInt()
        return SensorArea(left + (width - w) / 2, top + (height - h) / 2, w, h)
    }

    // The camera center-crops its active area a second time for the stream aspect ratio.
    fun focus(x: Double, y: Double, streamWidth: Int, streamHeight: Int): SensorArea {
        val scale = min(width.toDouble() / streamWidth, height.toDouble() / streamHeight)
        val w = (streamWidth * scale).roundToInt()
        val h = (streamHeight * scale).roundToInt()
        val side = (min(w, h) / 9).coerceAtLeast(1)
        return SensorArea(
            left + (width - w) / 2 + (x * w - side / 2.0).roundToInt().coerceIn(0, w - side),
            top + (height - h) / 2 + (y * h - side / 2.0).roundToInt().coerceIn(0, h - side),
            side, side
        )
    }
}
