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
    private lateinit var request: CaptureRequest
    private var turns = 0
    private var aperture: Float? = null
    private var wantStill = false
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
            val continuous = CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE
            if (info[Info.CONTROL_AF_AVAILABLE_MODES]?.contains(continuous) == true) {
                set(CaptureRequest.CONTROL_AF_MODE, continuous)
            }
        }.build()
        camera.createCaptureSession(surfaces, object : CameraCaptureSession.StateCallback() {
            override fun onConfigured(value: CameraCaptureSession) {
                if (closed) return value.close()
                session = value
                cameraCall { value.setRepeatingRequest(request, callback, worker) }
            }
            override fun onConfigureFailed(value: CameraCaptureSession) = fail()
        }, worker)
    }

    private val callback = object : CameraCaptureSession.CaptureCallback() {
        override fun onCaptureCompleted(session: CameraCaptureSession, request: CaptureRequest,
                                        result: TotalCaptureResult) {
            if (closed || stopped) return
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
            wantStill = false
            samples.clear()
        } else {
            worker.postDelayed(timeout, 4500)
        }
        emit(this, "frame", frame + reading)
    }

    fun freeze() {
        worker.post { if (!stopped) wantStill = true }
    }

    fun resume() {
        worker.post {
            wantStill = false
            if (stopped) cameraCall {
                stopped = false
                session?.setRepeatingRequest(request, callback, worker)
                worker.postDelayed(timeout, 4500)
            }
        }
    }

    fun close() {
        closed = true
        worker.post {
            worker.removeCallbacks(timeout)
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
