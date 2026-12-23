package com.samygamal.hawa

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var current: HandView? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "hawa/handview",
            HandViewFactory(this, messenger) { current = it }
        )
        MethodChannel(messenger, "hawa/control").setMethodCallHandler { call, result ->
            when (call.method) {
                "pose" -> {
                    current?.setPose(call.arguments as? Boolean ?: false)
                    result.success(null)
                }
                "segmentation" -> {
                    current?.setSegmentation(call.arguments as? Boolean ?: false)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
