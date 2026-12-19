package com.zhaoo.filmgo

import android.Manifest.permission.CAMERA
import android.content.Intent
import android.content.pm.PackageManager.PERMISSION_GRANTED
import android.net.Uri
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private lateinit var channel: MethodChannel
    private var camera: MeterCamera? = null
    private var connected = false
    private var resumed = false
    private var pendingPermission = false

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val settings = getSharedPreferences("filmgo", MODE_PRIVATE)
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "filmgo/meter")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "connect" -> {
                    connected = true
                    result.success(mapOf(
                        "iso" to settings.getInt("iso", 200),
                        "calibration" to settings.getInt("calibration", 0)
                    ))
                    startCamera(!settings.getBoolean("asked", false))
                    return@setMethodCallHandler
                }
                "setIso" -> settings.edit().putInt("iso", call.arguments as Int).apply()
                "setCalibration" -> settings.edit().putInt("calibration", call.arguments as Int).apply()
                "retry" -> startCamera(true)
                "settings" -> startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.parse("package:$packageName")))
                "zoom" -> camera?.setZoom((call.arguments as Number).toFloat())
                "focus", "freeze" -> camera?.meter(
                    call.argument<Double>("x"), call.argument<Double>("y"), call.method == "freeze"
                )
                "resume" -> camera?.resume()
                else -> return@setMethodCallHandler result.notImplemented()
            }
            result.success(null)
        }
    }

    private fun startCamera(ask: Boolean) {
        if (!resumed || !connected || camera != null || pendingPermission) return
        if (checkSelfPermission(CAMERA) != PERMISSION_GRANTED) {
            if (ask) {
                pendingPermission = true
                getSharedPreferences("filmgo", MODE_PRIVATE).edit().putBoolean("asked", true).apply()
                requestPermissions(arrayOf(CAMERA), 71)
            } else {
                channel.invokeMethod("status",
                    if (shouldShowRequestPermissionRationale(CAMERA)) "denied" else "settings")
            }
            return
        }
        val texture = flutterEngine!!.renderer.createSurfaceTexture()
        val stream = MeterCamera(this, texture) { owner, method, data ->
            runOnUiThread {
                if (camera !== owner) return@runOnUiThread
                if (method == "status") stopCamera()
                channel.invokeMethod(method, data)
            }
        }
        camera = stream
        stream.open()
    }

    private fun stopCamera() {
        val old = camera
        camera = null
        old?.close()
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, grants: IntArray) {
        super.onRequestPermissionsResult(code, permissions, grants)
        if (code == 71) {
            pendingPermission = false
            startCamera(false)
        }
    }

    override fun onResume() {
        super.onResume()
        resumed = true
        startCamera(!getSharedPreferences("filmgo", MODE_PRIVATE).getBoolean("asked", false))
    }

    override fun onPause() {
        resumed = false
        stopCamera()
        if (connected) channel.invokeMethod("status", "paused")
        super.onPause()
    }
}
