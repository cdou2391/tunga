package tech.corecrest.ranga

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationManager
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Reads where the phone is, once, while Ranga is open: for merchant places.
 * Only the foreground location permission is used; Ranga never reads it in the
 * background.
 */
internal class PlaceReader(
    private val activity: FlutterFragmentActivity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "tech.corecrest.ranga/places")
    private val handler = Handler(Looper.getMainLooper())
    private var waitingForAccess: MethodChannel.Result? = null
    private var closed = false

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "access" -> result.success(access())
                "ask" -> ask(result)
                "read" -> {
                    val maxAgeMs = call.argument<Number>("maxAgeMs")?.toLong()
                    val timeoutMs = call.argument<Number>("timeoutMs")?.toLong()
                    if (maxAgeMs == null || timeoutMs == null) {
                        result.error("invalid", "Say how old and how long.", null)
                    } else {
                        read(maxAgeMs, timeoutMs, result)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun granted(permission: String) =
        ContextCompat.checkSelfPermission(activity, permission) ==
            PackageManager.PERMISSION_GRANTED

    /** precise, approximate, denied, or blocked when Android won't ask again. */
    private fun access(): String = when {
        granted(Manifest.permission.ACCESS_FINE_LOCATION) -> "precise"
        granted(Manifest.permission.ACCESS_COARSE_LOCATION) -> "approximate"
        else -> "denied"
    }

    private fun ask(result: MethodChannel.Result) {
        if (access() == "precise") {
            result.success("precise")
            return
        }
        waitingForAccess?.success(access())
        waitingForAccess = result
        activity.requestPermissions(
            arrayOf(
                Manifest.permission.ACCESS_FINE_LOCATION,
                Manifest.permission.ACCESS_COARSE_LOCATION,
            ),
            REQUEST,
        )
    }

    /** Called by the activity with its permission results. */
    fun onPermissionResult(requestCode: Int): Boolean {
        if (requestCode != REQUEST) return false
        val result = waitingForAccess ?: return true
        waitingForAccess = null
        val now = access()
        result.success(
            if (now == "denied" &&
                !activity.shouldShowRequestPermissionRationale(
                    Manifest.permission.ACCESS_FINE_LOCATION,
                )
            ) {
                "blocked"
            } else {
                now
            },
        )
        return true
    }

    private fun read(maxAgeMs: Long, timeoutMs: Long, result: MethodChannel.Result) {
        if (access() != "precise" || closed) {
            result.success(null)
            return
        }
        val manager = activity.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val providers = buildList {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) add(LocationManager.FUSED_PROVIDER)
            add(LocationManager.GPS_PROVIDER)
            add(LocationManager.NETWORK_PROVIDER)
        }.filter {
            try {
                manager.isProviderEnabled(it)
            } catch (_: Exception) {
                false
            }
        }
        if (providers.isEmpty()) {
            result.success(null)
            return
        }
        try {
            // A recent enough reading saves waiting for a new one.
            val recent = providers
                .mapNotNull { manager.getLastKnownLocation(it) }
                .filter { ageMs(it) <= maxAgeMs }
                .minByOrNull { it.accuracy }
            if (recent != null) {
                result.success(recent.toMap())
                return
            }
            var answered = false
            val signal = CancellationSignal()
            val timeout = Runnable {
                if (!answered) {
                    answered = true
                    signal.cancel()
                    result.success(null)
                }
            }
            handler.postDelayed(timeout, timeoutMs)
            LocationManagerCompat.getCurrentLocation(
                manager,
                providers.first(),
                signal,
                ContextCompat.getMainExecutor(activity),
            ) { location ->
                if (!answered) {
                    answered = true
                    handler.removeCallbacks(timeout)
                    result.success(location?.toMap())
                }
            }
        } catch (_: SecurityException) {
            result.success(null)
        } catch (_: Exception) {
            result.success(null)
        }
    }

    private fun ageMs(location: Location): Long =
        (SystemClock.elapsedRealtimeNanos() - location.elapsedRealtimeNanos) / 1_000_000

    private fun Location.toMap(): Map<String, Any?> = mapOf(
        "latitude" to latitude,
        "longitude" to longitude,
        "accuracyM" to if (hasAccuracy()) accuracy.toDouble() else null,
    )

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        handler.removeCallbacksAndMessages(null)
        waitingForAccess?.success(access())
        waitingForAccess = null
    }

    private companion object {
        const val REQUEST = 4104
    }
}
