package tech.corecrest.tunga

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Rect
import android.view.View
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import com.google.zxing.BarcodeFormat
import com.google.zxing.client.android.Intents
import com.journeyapps.barcodescanner.BarcodeView
import com.journeyapps.barcodescanner.DefaultDecoderFactory
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * Keeps the existing single-scan channel, and provides the camera-permission
 * request for an embedded [QrCameraView]. A refusal is answered in tunga.
 */
internal class QrScanner(
    private val activity: FlutterFragmentActivity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "tech.corecrest.tunga/scanner")
    private var pending: MethodChannel.Result? = null
    private var asking = false
    private var closed = false
    private var permissionOnly = false

    private val scanner = activity.registerForActivityResult(ScanContract()) { result ->
        val waiting = pending ?: return@registerForActivityResult
        pending = null
        when {
            result.contents != null -> waiting.success(result.contents)
            result.originalIntent?.hasExtra(Intents.Scan.MISSING_CAMERA_PERMISSION) == true ->
                waiting.error("camera_denied", "Allow the camera.", null)
            else -> waiting.success(null)
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            val foreground = !closed &&
                activity.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)
            when {
                call.method != "camera" && call.method != "scan" -> result.notImplemented()
                !foreground -> result.error("not_foreground", "Open tunga first.", null)
                pending != null -> result.error("busy", "The scanner is already open.", null)
                else -> {
                    pending = result
                    permissionOnly = call.method == "camera"
                    if (hasCamera()) {
                        cameraReady()
                    } else {
                        asking = true
                        activity.requestPermissions(
                            arrayOf(Manifest.permission.CAMERA),
                            CAMERA_PERMISSION_REQUEST,
                        )
                    }
                }
            }
        }
    }

    private fun hasCamera(): Boolean =
        activity.checkSelfPermission(Manifest.permission.CAMERA) ==
            PackageManager.PERMISSION_GRANTED

    private fun cameraReady() {
        if (permissionOnly) {
            val waiting = pending
            pending = null
            waiting?.success(true)
            return
        }
        try {
            scanner.launch(
                ScanOptions()
                    .setDesiredBarcodeFormats(ScanOptions.QR_CODE)
                    .setPrompt("Point at the merchant's QR code")
                    .setBeepEnabled(false)
                    .setOrientationLocked(true)
                    .setBarcodeImageEnabled(false),
            )
        } catch (_: Exception) {
            pending?.error("unavailable", "Couldn't open the scanner.", null)
            pending = null
        }
    }

    /** Whether [requestCode] was this scanner's camera question. */
    fun onPermissionResult(requestCode: Int): Boolean {
        if (requestCode != CAMERA_PERMISSION_REQUEST || !asking) return false
        asking = false
        val waiting = pending ?: return true
        when {
            hasCamera() -> cameraReady()
            activity.shouldShowRequestPermissionRationale(Manifest.permission.CAMERA) -> {
                pending = null
                waiting.error("camera_denied", "Allow the camera.", null)
            }
            else -> {
                pending = null
                waiting.error("camera_blocked", "Allow the camera in settings.", null)
            }
        }
        return true
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        scanner.unregister()
        pending?.error("activity_closed", "Closed.", null)
        pending = null
    }

    private companion object {
        const val CAMERA_PERMISSION_REQUEST = 4105
    }
}

/** Makes [QrCameraView]s for tunga's scan screen. */
internal class QrCameraViewFactory(
    private val activity: FlutterFragmentActivity,
    private val messenger: BinaryMessenger,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        QrCameraView(activity, messenger, viewId)

    companion object {
        const val VIEW_TYPE = "tech.corecrest.tunga/qr_camera"
    }
}

/**
 * The camera, reading QR codes with ZXing, on the phone: the picture never
 * leaves it, and only what a code says goes back to tunga. It runs only while
 * tunga is in front, and stops when the screen closes.
 */
internal class QrCameraView(
    private val activity: FlutterFragmentActivity,
    messenger: BinaryMessenger,
    viewId: Int,
) : PlatformView, DefaultLifecycleObserver {
    private val channel = MethodChannel(messenger, "tech.corecrest.tunga/qr_camera_$viewId")
    private val camera = FramedBarcodeView(activity).apply {
        decoderFactory = DefaultDecoderFactory(listOf(BarcodeFormat.QR_CODE))
    }
    private var disposed = false

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "torch" -> {
                    camera.setTorch(call.arguments == true)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        // One code is all a scan needs.
        camera.decodeSingle { scanned ->
            if (!disposed) channel.invokeMethod("scanned", scanned.text)
        }
        activity.lifecycle.addObserver(this)
        if (activity.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) {
            camera.resume()
        }
    }

    override fun getView(): View = camera

    override fun onResume(owner: LifecycleOwner) {
        if (!disposed) camera.resume()
    }

    override fun onPause(owner: LifecycleOwner) {
        camera.pause()
    }

    override fun dispose() {
        disposed = true
        activity.lifecycle.removeObserver(this)
        channel.setMethodCallHandler(null)
        camera.setTorch(false)
        camera.pause()
    }
}

/**
 * Reads only inside the square tunga's scan screen draws to aim with, so a
 * code beside it, such as on the next sticker, isn't read instead. The square
 * matches the screen's: 68% of the shorter side, at most 320 dp, centred.
 */
internal class FramedBarcodeView(context: Context) : BarcodeView(context) {
    override fun calculateFramingRect(container: Rect, surface: Rect): Rect {
        val most = MAX_SIDE_DP * resources.displayMetrics.density
        val side = minOf(minOf(container.width(), container.height()) * SHARE, most).toInt()
        val frame = Rect(
            container.centerX() - side / 2,
            container.centerY() - side / 2,
            container.centerX() + side / 2,
            container.centerY() + side / 2,
        )
        // Only what the camera's picture covers can be read.
        frame.intersect(surface)
        return frame
    }

    private companion object {
        const val SHARE = 0.68f
        const val MAX_SIDE_DP = 320f
    }
}
