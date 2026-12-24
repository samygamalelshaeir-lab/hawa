package com.samygamal.hawa

import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.View
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import com.google.mediapipe.framework.image.BitmapExtractor
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.core.Delegate
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.handlandmarker.HandLandmarker
import com.google.mediapipe.tasks.vision.handlandmarker.HandLandmarkerResult
import com.google.mediapipe.tasks.vision.imagesegmenter.ImageSegmenter
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarkerResult
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import io.flutter.plugin.common.StandardMessageCodec
import java.util.concurrent.Executors

class HandViewFactory(
    private val activity: MainActivity,
    private val messenger: BinaryMessenger,
    private val onCreated: (HandView) -> Unit
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, id: Int, args: Any?): PlatformView {
        val v = HandView(context, activity, messenger)
        onCreated(v)
        return v
    }
}

class HandView(
    private val context: Context,
    private val lifecycleOwner: LifecycleOwner,
    messenger: BinaryMessenger
) : PlatformView {
    companion object { const val TAG = "HawaHand" }

    private val previewView = PreviewView(context).apply {
        implementationMode = PreviewView.ImplementationMode.COMPATIBLE
        scaleType = PreviewView.ScaleType.FILL_CENTER
    }
    private val executor = Executors.newSingleThreadExecutor()
    private val channel = EventChannel(messenger, "hawa/stream")
    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var landmarker: HandLandmarker? = null
    private var segmenter: ImageSegmenter? = null
    private var poseLandmarker: PoseLandmarker? = null
    private var poseOn = false
    private var segmentationOn = false
    private var lastGrayAt = 0L
    private var lastMaskAt = 0L

    init {
        channel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(args: Any?, events: EventChannel.EventSink?) { sink = events }
            override fun onCancel(args: Any?) { sink = null }
        })
        startCamera()
    }

    private fun buildLandmarker() {
        if (landmarker != null) return
        val base = BaseOptions.builder()
            .setModelAssetPath("hand_landmarker.task")
            .setDelegate(Delegate.GPU)
            .build()
        val options = HandLandmarker.HandLandmarkerOptions.builder()
            .setBaseOptions(base)
            .setRunningMode(RunningMode.LIVE_STREAM)
            .setNumHands(1)
            .setMinHandDetectionConfidence(0.5f)
            .setMinHandPresenceConfidence(0.5f)
            .setResultListener { result: HandLandmarkerResult, _ ->
                val hands = ArrayList<FloatArray>()
                for (hand in result.landmarks()) {
                    val flat = FloatArray(hand.size * 2)
                    for (i in hand.indices) {
                        flat[i * 2] = hand[i].x()
                        flat[i * 2 + 1] = hand[i].y()
                    }
                    hands.add(flat)
                }
                val payload = HashMap<String, Any?>()
                payload["hands"] = hands.map { it.toList() }
                payload["t"] = SystemClock.uptimeMillis()
                emit(payload)
            }
            .setErrorListener { e: RuntimeException -> Log.e(TAG, "landmarker", e) }
            .build()
        landmarker = HandLandmarker.createFromOptions(context, options)
    }

    private fun buildPose() {
        if (poseLandmarker != null) return
        val base = BaseOptions.builder()
            .setModelAssetPath("pose_landmarker_full.task")
            .setDelegate(Delegate.GPU)
            .build()
        val options = PoseLandmarker.PoseLandmarkerOptions.builder()
            .setBaseOptions(base)
            .setRunningMode(RunningMode.LIVE_STREAM)
            .setNumPoses(1)
            .setMinPoseDetectionConfidence(0.5f)
            .setMinPosePresenceConfidence(0.5f)
            .setResultListener { result: PoseLandmarkerResult, _ ->
                val poses = ArrayList<FloatArray>()
                for (pose in result.landmarks()) {
                    val flat = FloatArray(pose.size * 2)
                    for (i in pose.indices) {
                        flat[i * 2] = pose[i].x()
                        flat[i * 2 + 1] = pose[i].y()
                    }
                    poses.add(flat)
                }
                val payload = HashMap<String, Any?>()
                payload["pose"] = poses.map { it.toList() }
                payload["t"] = SystemClock.uptimeMillis()
                emit(payload)
            }
            .setErrorListener { e: RuntimeException -> Log.e(TAG, "pose", e) }
            .build()
        poseLandmarker = PoseLandmarker.createFromOptions(context, options)
    }

    private fun buildSegmenter() {
        if (segmenter != null) return
        val base = BaseOptions.builder()
            .setModelAssetPath("selfie_segmenter.tflite")
            .setDelegate(Delegate.GPU)
            .build()
        val options = ImageSegmenter.ImageSegmenterOptions.builder()
            .setBaseOptions(base)
            .setRunningMode(RunningMode.IMAGE)
            .setOutputCategoryMask(false)
            .setOutputConfidenceMasks(true)
            .build()
        segmenter = ImageSegmenter.createFromOptions(context, options)
    }

    fun restartCamera() {
        startCamera()
    }

    private fun emitError(message: String) {
        val payload = HashMap<String, Any?>()
        payload["error"] = message
        emit(payload)
    }

    private fun startCamera() {
        val future = ProcessCameraProvider.getInstance(context)
        future.addListener({
            try {
                val provider = future.get()
                val preview = Preview.Builder().build()
                preview.setSurfaceProvider(previewView.surfaceProvider)
                val analysis = ImageAnalysis.Builder()
                    .setTargetResolution(android.util.Size(640, 480))
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .build()
                analysis.setAnalyzer(executor) { proxy -> analyze(proxy) }
                provider.unbindAll()
                provider.bindToLifecycle(
                    lifecycleOwner, CameraSelector.DEFAULT_FRONT_CAMERA, preview, analysis
                )
            } catch (e: Exception) {
                Log.e(TAG, "camera", e)
                emitError("camera_failed: ${e.message ?: e.javaClass.simpleName}")
            }
        }, ContextCompat.getMainExecutor(context))
    }

    private fun analyze(proxy: ImageProxy) {
        try {
            val raw = yuvToBitmap(proxy) ?: return
            val rot = proxy.imageInfo.rotationDegrees
            val matrix = Matrix()
            if (rot != 0) matrix.postRotate(rot.toFloat())
            matrix.postScale(-1f, 1f)
            val upright = Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, matrix, true)
            val ts = SystemClock.uptimeMillis()
            if (poseOn) {
                buildPose()
                poseLandmarker?.detectAsync(BitmapImageBuilder(upright).build(), ts)
            } else {
                buildLandmarker()
                landmarker?.detectAsync(BitmapImageBuilder(upright).build(), ts)
            }
            if (ts - lastGrayAt > 80) {
                lastGrayAt = ts
                sendGray(upright, ts)
            }
            if (segmentationOn && ts - lastMaskAt > 140) {
                lastMaskAt = ts
                sendMask(upright)
            }
        } catch (e: Exception) {
            Log.e(TAG, "analyze", e)
        } finally {
            proxy.close()
        }
    }

    private fun yuvToBitmap(proxy: ImageProxy): Bitmap? {
        if (proxy.format != ImageFormat.YUV_420_888) {
            return try { proxy.toBitmap() } catch (e: Exception) { null }
        }
        val w = proxy.width
        val h = proxy.height
        val yPlane = proxy.planes[0]
        val uPlane = proxy.planes[1]
        val vPlane = proxy.planes[2]
        val yBuf = yPlane.buffer
        val uBuf = uPlane.buffer
        val vBuf = vPlane.buffer
        val yRow = yPlane.rowStride
        val uvRow = uPlane.rowStride
        val uvPix = uPlane.pixelStride
        val pixels = IntArray(w * h)
        for (y in 0 until h) {
            val yBase = y * yRow
            val uvBase = (y / 2) * uvRow
            for (x in 0 until w) {
                val yy = yBuf.get(yBase + x).toInt() and 0xFF
                val uu = uBuf.get(uvBase + (x / 2) * uvPix).toInt() and 0xFF
                val vv = vBuf.get(uvBase + (x / 2) * uvPix).toInt() and 0xFF
                val yv = (yy - 16).coerceAtLeast(0)
                val u = uu - 128
                val v = vv - 128
                val r = (1.164 * yv + 1.596 * v).toInt().coerceIn(0, 255)
                val g = (1.164 * yv - 0.392 * u - 0.813 * v).toInt().coerceIn(0, 255)
                val b = (1.164 * yv + 2.017 * u).toInt().coerceIn(0, 255)
                pixels[y * w + x] = (0xFF shl 24) or (r shl 16) or (g shl 8) or b
            }
        }
        return Bitmap.createBitmap(pixels, w, h, Bitmap.Config.ARGB_8888)
    }

    private fun sendGray(src: Bitmap, ts: Long) {
        val small = Bitmap.createScaledBitmap(src, 160, 120, false)
        val px = IntArray(160 * 120)
        small.getPixels(px, 0, 160, 0, 0, 160, 120)
        val out = ByteArray(160 * 120)
        for (i in px.indices) {
            val g = (px[i] shr 8) and 0xFF
            out[i] = g.toByte()
        }
        val payload = HashMap<String, Any?>()
        payload["gray"] = out
        payload["gw"] = 160
        payload["gh"] = 120
        payload["t"] = ts
        emit(payload)
    }

    private fun sendMask(src: Bitmap) {
        try {
            buildSegmenter()
            val result = segmenter?.segment(BitmapImageBuilder(src).build()) ?: return
            val masks = result.confidenceMasks().orElse(emptyList())
            if (masks.isEmpty()) return
            val bmp = BitmapExtractor.extract(masks[0]) ?: return
            val small = Bitmap.createScaledBitmap(bmp, 96, 128, true)
            val px = IntArray(96 * 128)
            small.getPixels(px, 0, 96, 0, 0, 96, 128)
            val out = ByteArray(96 * 128)
            for (i in px.indices) {
                out[i] = ((px[i] shr 16) and 0xFF).toByte()
            }
            val payload = HashMap<String, Any?>()
            payload["mask"] = out
            payload["mw"] = 96
            payload["mh"] = 128
            emit(payload)
        } catch (e: Exception) {
            Log.e(TAG, "mask", e)
        }
    }

    private fun emit(payload: HashMap<String, Any?>) {
        main.post { sink?.success(payload) }
    }

    fun setSegmentation(on: Boolean) {
        segmentationOn = on
    }

    fun setPose(on: Boolean) {
        poseOn = on
    }

    override fun getView(): View = previewView

    override fun dispose() {
        channel.setStreamHandler(null)
        sink = null
        landmarker?.close()
        segmenter?.close()
        poseLandmarker?.close()
        executor.shutdown()
    }
}
