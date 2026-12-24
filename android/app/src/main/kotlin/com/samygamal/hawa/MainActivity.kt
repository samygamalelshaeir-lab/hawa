package com.samygamal.hawa

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var current: HandView? = null
    private var pending: MethodChannel.Result? = null

    companion object {
        private const val CAMERA_REQUEST = 4101
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "hawa/handview",
            HandViewFactory(this, messenger) { current = it }
        )
        MethodChannel(messenger, "hawa/control").setMethodCallHandler { call, result ->
            when (call.method) {
                "segmentation" -> {
                    current?.setSegmentation(call.arguments as? Boolean ?: false)
                    result.success(null)
                }
                "pose" -> {
                    current?.setPose(call.arguments as? Boolean ?: false)
                    result.success(null)
                }
                "ensureCamera" -> ensureCamera(result)
                "cameraStatus" -> result.success(cameraStatus())
                "openSettings" -> {
                    startActivity(
                        Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.fromParts("package", packageName, null)
                        )
                    )
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    /// granted | denied (can ask again) | blocked (only the settings page can fix it)
    private fun cameraStatus(): String {
        val granted = ContextCompat.checkSelfPermission(
            this, Manifest.permission.CAMERA
        ) == PackageManager.PERMISSION_GRANTED
        if (granted) return "granted"
        return if (ActivityCompat.shouldShowRequestPermissionRationale(
                this, Manifest.permission.CAMERA
            )
        ) "denied" else "blocked"
    }

    private fun ensureCamera(result: MethodChannel.Result) {
        if (ContextCompat.checkSelfPermission(
                this, Manifest.permission.CAMERA
            ) == PackageManager.PERMISSION_GRANTED
        ) {
            current?.restartCamera()
            result.success("granted")
            return
        }
        if (pending != null) {
            result.success("pending")
            return
        }
        pending = result
        ActivityCompat.requestPermissions(
            this, arrayOf(Manifest.permission.CAMERA), CAMERA_REQUEST
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != CAMERA_REQUEST) return
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        val res = pending
        pending = null
        if (granted) {
            current?.restartCamera()
            res?.success("granted")
        } else {
            res?.success(cameraStatus())
        }
    }
}
