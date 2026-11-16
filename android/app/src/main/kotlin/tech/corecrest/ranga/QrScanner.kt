package tech.corecrest.ranga

import android.Manifest
import android.content.pm.PackageManager
import androidx.lifecycle.Lifecycle
import com.google.zxing.client.android.Intents
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Scans one QR code with ZXing, on the phone. The camera picture never leaves
 * the scanner; only what the code says comes back. The camera permission is
 * asked here first, so a refusal is answered in Ranga, not by the scanner.
 */
internal class QrScanner(
    private val activity: FlutterFragmentActivity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "tech.corecrest.ranga/scanner")
    private var pending: MethodChannel.Result? = null
    private var asking = false
    private var closed = false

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
                call.method != "scan" -> result.notImplemented()
                !foreground -> result.error("not_foreground", "Open Ranga first.", null)
                pending != null -> result.error("busy", "The scanner is already open.", null)
                else -> {
                    pending = result
                    if (hasCamera()) {
                        launch()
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

    private fun launch() {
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
            hasCamera() -> launch()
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
