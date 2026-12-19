package com.zhaoo.filmgo

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.ImageFormat
import android.graphics.Rect
import android.graphics.SurfaceTexture
import android.graphics.YuvImage
import android.hardware.camera2.*
import android.hardware.camera2.CameraCharacteristics as Info
import android.media.Image
import android.media.ImageReader
import android.os.Handler
import android.os.HandlerThread
import android.util.Log
import android.view.Surface
import io.flutter.view.TextureRegistry
import java.io.ByteArrayOutputStream

/** The preview and analysis streams use the same optics, framing and capture request. */
class MeterCamera(
    context: Context,
    private val texture: TextureRegistry.SurfaceTextureEntry,
    private val emit: (MeterCamera, String, Any) -> Unit
) {
    private val manager = context.getSystemService(CameraManager::class.java)
    private val thread = HandlerThread("FilmGo meter").apply { start() }
    private val worker = Handler(thread.looper)
    private val main = Handler(context.mainLooper)
    private var device: CameraDevice? = null
    private var session: CameraCaptureSession? = null
    private var reader: ImageReader? = null
    private var preview: Surface? = null
    private lateinit var request: CaptureRequest.Builder
    private lateinit var lens: CameraLens
    private var lensReported = false
    private var revision = 0
    private var scanning = false
    private var triggered = false
    private var freezeRequested = false
    private val wantStill get() = freezeRequested && !scanning
    private val focusTimeout = Runnable { finishFocus() }
    private val follow = Runnable {
        cameraCall {
            clearFocus(clearPoint = false)
            repeatPreview()
        }
    }
    private var turns = 0
    private var aperture: Float? = null
    private var stopped = false
    @Volatile private var closed = false

    // Images and capture results can arrive in either order. Match by sensor time only.
    private val samples = linkedMapOf<Long, Map<String, Any>>()
    private val readings = linkedMapOf<Long, Map<String, Any>>()
    private var lastUpdate = 0L
    private val timeout = Runnable { fail("metadata") }

    private fun fail(reason: String = "camera") {
        if (!closed) emit(this, "status", reason)
    }

    private fun cameraCall(block: () -> Unit) {
        if (closed) return
        try {
            block()
        } catch (error: Exception) {
            Log.e("FilmGo", "Camera operation failed", error)
            fail()
        }
    }

    @SuppressLint("MissingPermission")
    fun open() {
        worker.post {
            cameraCall {
                val rear = manager.cameraIdList.filter {
                    manager.getCameraCharacteristics(it)[Info.LENS_FACING] == Info.LENS_FACING_BACK
                }
                if (rear.isEmpty()) return@cameraCall fail()
                // Skip auxiliary cameras that don't report exposure metadata.
                val id = rear.firstOrNull {
                    val keys = manager.getCameraCharacteristics(it).availableCaptureResultKeys
                    CaptureResult.SENSOR_EXPOSURE_TIME in keys && CaptureResult.SENSOR_SENSITIVITY in keys
                } ?: rear.first()
                val info = manager.getCameraCharacteristics(id)
                turns = (info[Info.SENSOR_ORIENTATION] ?: 0) / 90
                aperture = info[Info.LENS_INFO_AVAILABLE_APERTURES]?.firstOrNull()
                val outputs = info[Info.SCALER_STREAM_CONFIGURATION_MAP] ?: return@cameraCall fail()
                val yuv = outputs.getOutputSizes(ImageFormat.YUV_420_888).toSet()
                val sizes = outputs.getOutputSizes(SurfaceTexture::class.java).filter {
                    it in yuv && it.width <= 1280 && it.height <= 960
                }
                val size = sizes.firstOrNull { it.width == 1280 && it.height == 720 }
                    ?: sizes.maxByOrNull { it.width * it.height } ?: return@cameraCall fail()
                val surfaceTexture = texture.surfaceTexture()
                surfaceTexture.setDefaultBufferSize(size.width, size.height)
                preview = Surface(surfaceTexture)
                reader = ImageReader.newInstance(size.width, size.height, ImageFormat.YUV_420_888, 3)
                reader!!.setOnImageAvailableListener({ source ->
                    cameraCall {
                        source.acquireLatestImage()?.use { image ->
                            if (!stopped && (wantStill || image.timestamp - lastUpdate >= 120_000_000L)) {
                                sample(image)
                            }
                        }
                    }
                }, worker)
                worker.postDelayed(timeout, 6000)
                manager.openCamera(id, object : CameraDevice.StateCallback() {
                    override fun onOpened(camera: CameraDevice) {
                        if (closed) return camera.close()
                        device = camera
                        cameraCall { configure(camera, info) }
                    }
                    override fun onDisconnected(camera: CameraDevice) { camera.close(); fail() }
                    override fun onError(camera: CameraDevice, error: Int) { camera.close(); fail() }
                }, worker)
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun configure(camera: CameraDevice, info: Info) {
        val surfaces = listOf(preview!!, reader!!.surface)
        request = camera.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
            surfaces.forEach { addTarget(it) }
            set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON)
        }
        lens = CameraLens(info, request)
        lens.restore()
        camera.createCaptureSession(surfaces, object : CameraCaptureSession.StateCallback() {
            override fun onConfigured(value: CameraCaptureSession) {
                if (closed) return value.close()
                session = value
                cameraCall { repeatPreview() }
            }
            override fun onConfigureFailed(value: CameraCaptureSession) = fail()
        }, worker)
    }

    private val callback = object : CameraCaptureSession.CaptureCallback() {
        override fun onCaptureCompleted(session: CameraCaptureSession, request: CaptureRequest,
                                        result: TotalCaptureResult) {
            if (closed || stopped) return
            if (!lensReported) {
                emit(this@MeterCamera, "lens", lens.describe(result[CaptureResult.LENS_FOCAL_LENGTH]))
                lensReported = true
            }
            val current = request.tag == revision
            if (current && scanning) {
                when (result[CaptureResult.CONTROL_AF_STATE]) {
                    CaptureResult.CONTROL_AF_STATE_FOCUSED_LOCKED,
                    CaptureResult.CONTROL_AF_STATE_NOT_FOCUSED_LOCKED -> finishFocus()
                }
            }
            // A pre-focus result can arrive before its YUV buffer. Never pair it with a still.
            if (freezeRequested && (!current || scanning)) return
            val time = result[CaptureResult.SENSOR_TIMESTAMP] ?: return
            val exposure = result[CaptureResult.SENSOR_EXPOSURE_TIME] ?: return
            val sensitivity = result[CaptureResult.SENSOR_SENSITIVITY] ?: return
            val f = result[CaptureResult.LENS_APERTURE] ?: aperture ?: return
            if (sensitivity <= 0 || exposure <= 0 || f <= 0) return
            val boost = result[CaptureResult.CONTROL_POST_RAW_SENSITIVITY_BOOST] ?: 100
            readings[time] = mapOf("timeNs" to exposure, "sensitivity" to sensitivity * boost / 100.0,
                "aperture" to f.toDouble())
            if (readings.size > 8) readings.remove(readings.keys.first())
            cameraCall { deliver(time) }
        }
    }

    private fun Image.Plane.readable() = CameraPlane(buffer, rowStride, pixelStride)

    private fun sample(image: Image) {
        val w = 96
        val grid = image.planes[0].readable().sampleGrid(image.width, image.height, w)
        val data = mutableMapOf<String, Any>("texture" to texture.id(), "turns" to turns,
            "width" to image.width, "height" to image.height, "gridWidth" to w, "luma" to grid)
        if (wantStill) data["jpeg"] = encode(image)
        samples[image.timestamp] = data
        if (samples.size > 5) samples.remove(samples.keys.first())
        deliver(image.timestamp)
    }

    private fun deliver(time: Long) {
        val frame = samples[time] ?: return
        val reading = readings.remove(time) ?: return
        samples.remove(time)
        if (time <= lastUpdate || stopped || wantStill != frame.containsKey("jpeg")) return
        lastUpdate = time
        worker.removeCallbacks(timeout)
        if (wantStill) {
            session?.stopRepeating()
            stopped = true
            freezeRequested = false
            samples.clear()
        } else {
            worker.postDelayed(timeout, 4500)
        }
        emit(this, "frame", frame + reading)
    }

    private fun trigger(action: Int) {
        request.set(CaptureRequest.CONTROL_AF_TRIGGER, action)
        session?.capture(request.build(), callback, worker)
        request.set(CaptureRequest.CONTROL_AF_TRIGGER, CaptureRequest.CONTROL_AF_TRIGGER_IDLE)
    }

    private fun repeatPreview(startFocus: Boolean = false) {
        request.setTag(++revision)
        if (startFocus) {
            trigger(CaptureRequest.CONTROL_AF_TRIGGER_START)
            triggered = true
            scanning = true
            worker.postDelayed(focusTimeout, 1200)
        }
        session?.setRepeatingRequest(request.build(), callback, worker)
    }

    private fun finishFocus() {
        scanning = false
        worker.removeCallbacks(focusTimeout)
        if (!freezeRequested) worker.postDelayed(follow, 3000)
    }

    private fun clearFocus(clearPoint: Boolean = true) {
        worker.removeCallbacks(focusTimeout)
        worker.removeCallbacks(follow)
        if (triggered) trigger(CaptureRequest.CONTROL_AF_TRIGGER_CANCEL)
        triggered = false
        scanning = false
        lens.restore(clearPoint)
    }

    // A tap in professional mode requests one still after AF settles. Manual hold can
    // also arrive mid-scan. Fixed-focus cameras proceed directly to the next frame.
    fun meter(x: Double?, y: Double?, freeze: Boolean) {
        worker.post {
            cameraCall {
                if (stopped || session == null) return@cameraCall
                freezeRequested = freeze
                if (freeze) {
                    worker.removeCallbacks(follow)
                    readings.clear()
                }
                if (x != null && y != null) {
                    clearFocus()
                    val stream = reader!!
                    repeatPreview(lens.focus(x, y, stream.width, stream.height))
                } else if (!freeze) {
                    clearFocus()
                    repeatPreview()
                }
            }
        }
    }

    @Volatile private var zoom = 1f
    private val updateZoom = Runnable {
        cameraCall {
            if (stopped || freezeRequested || session == null) return@cameraCall
            clearFocus()
            lens.zoom(zoom)
            repeatPreview()
        }
    }

    fun setZoom(value: Float) {
        zoom = value
        worker.removeCallbacks(updateZoom)
        worker.post(updateZoom)
    }

    fun resume() {
        worker.post {
            cameraCall {
                freezeRequested = false
                stopped = false
                clearFocus()
                repeatPreview()
                worker.removeCallbacks(timeout)
                worker.postDelayed(timeout, 4500)
            }
        }
    }

    fun close() {
        closed = true
        worker.post {
            worker.removeCallbacks(timeout)
            worker.removeCallbacks(focusTimeout)
            worker.removeCallbacks(follow)
            worker.removeCallbacks(updateZoom)
            session?.close()
            device?.close()
            reader?.close()
            preview?.release()
            main.post { texture.release() }
            thread.quitSafely()
        }
    }

    // Only a requested still is converted. Respect row padding and interleaved chroma.
    private fun encode(image: Image): ByteArray {
        val w = image.width
        val h = image.height
        val out = nv21(w, h, image.planes.map { it.readable() })
        return ByteArrayOutputStream().use {
            YuvImage(out, ImageFormat.NV21, w, h, null).compressToJpeg(Rect(0, 0, w, h), 93, it)
            it.toByteArray()
        }
    }
}
