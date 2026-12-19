package com.zhaoo.filmgo

import android.graphics.Rect
import android.hardware.camera2.CameraCharacteristics as Info
import android.hardware.camera2.CaptureRequest as Request
import android.hardware.camera2.params.MeteringRectangle
import android.os.Build

/** All coordinates here are in the unrotated preview stream, after Flutter's cover crop is undone. */
internal class CameraLens(private val info: Info, private val request: Request.Builder) {
    private val zoomRange = if (Build.VERSION.SDK_INT >= 30) info[Info.CONTROL_ZOOM_RATIO_RANGE] else null
    private val minZoom = zoomRange?.lower ?: 1f
    private val maxZoom = zoomRange?.upper ?: info[Info.SCALER_AVAILABLE_MAX_DIGITAL_ZOOM] ?: 1f
    private val active = run {
        val uncorrected = Build.VERSION.SDK_INT >= 28 &&
            request.get(Request.DISTORTION_CORRECTION_MODE) == Request.DISTORTION_CORRECTION_MODE_OFF &&
            info[Info.DISTORTION_CORRECTION_AVAILABLE_MODES]?.any {
                it != Request.DISTORTION_CORRECTION_MODE_OFF
            } == true
        val raw = if (uncorrected) info[Info.SENSOR_INFO_PRE_CORRECTION_ACTIVE_ARRAY_SIZE] else null
        val bounds = raw ?: info[Info.SENSOR_INFO_ACTIVE_ARRAY_SIZE]!!
        SensorArea(0, 0, bounds.width(), bounds.height())
    }
    private var area = active
    private val modes = info[Info.CONTROL_AF_AVAILABLE_MODES] ?: intArrayOf()
    private val continuous = Request.CONTROL_AF_MODE_CONTINUOUS_PICTURE
    private val touchMode = when {
        Request.CONTROL_AF_MODE_AUTO in modes -> Request.CONTROL_AF_MODE_AUTO
        continuous in modes -> continuous
        else -> null
    }
    private val defaultMode = if (continuous in modes) continuous else request.get(Request.CONTROL_AF_MODE)
    private val regions = (info[Info.CONTROL_MAX_REGIONS_AF] ?: 0) > 0
    private val defaultRegions = request.get(Request.CONTROL_AF_REGIONS)

    fun describe(focalLength: Float?): Map<String, Any?> {
        val size = info[Info.SENSOR_INFO_PHYSICAL_SIZE]
        val focal = focalLength ?: info[Info.LENS_INFO_AVAILABLE_FOCAL_LENGTHS]?.firstOrNull()
        val mm = if (focal != null && size != null) equivalentMm(focal, size.width, size.height) else null
        return mapOf("baseMm" to mm, "minZoom" to minZoom.toDouble(), "maxZoom" to maxZoom.toDouble())
    }

    fun zoom(value: Float) {
        val ratio = value.coerceIn(minZoom, maxZoom)
        if (Build.VERSION.SDK_INT >= 30 && zoomRange != null) {
            // AF regions are already relative to the zoomed field of view on this API.
            request.set(Request.CONTROL_ZOOM_RATIO, ratio)
        } else {
            area = active.zoomed(ratio)
            request.set(Request.SCALER_CROP_REGION, Rect(area.left, area.top,
                area.left + area.width, area.top + area.height))
        }
    }

    fun focus(x: Double, y: Double, width: Int, height: Int): Boolean {
        val mode = touchMode ?: return false
        if (regions) {
            val box = area.focus(x, y, width, height)
            request.set(Request.CONTROL_AF_REGIONS, arrayOf(MeteringRectangle(
                box.left, box.top, box.width, box.height, MeteringRectangle.METERING_WEIGHT_MAX
            )))
        }
        request.set(Request.CONTROL_AF_MODE, mode)
        return true
    }

    fun restore(clearPoint: Boolean = true) {
        if (defaultMode != null) request.set(Request.CONTROL_AF_MODE, defaultMode)
        if (clearPoint && regions) request.set(Request.CONTROL_AF_REGIONS, defaultRegions)
    }
}
