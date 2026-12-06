package tech.corecrest.tunga

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/// Vibrations Flutter's haptic feedback can't give: those felt while another
/// window, such as the provider's USSD prompt, is over tunga.
class Haptics(private val context: Context, messenger: BinaryMessenger) {
    init {
        MethodChannel(messenger, "tech.corecrest.tunga/haptics").setMethodCallHandler { call, result ->
            if (call.method == "messageIdentified") {
                result.success(doublePulse())
            } else {
                result.notImplemented()
            }
        }
    }

    /// Two short pulses. False on a phone that can't vibrate.
    private fun doublePulse(): Boolean {
        val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            context.getSystemService(VibratorManager::class.java)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
        if (vibrator == null || !vibrator.hasVibrator()) return false
        when {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q ->
                vibrator.vibrate(VibrationEffect.createPredefined(VibrationEffect.EFFECT_DOUBLE_CLICK))
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O ->
                vibrator.vibrate(VibrationEffect.createWaveform(PATTERN, -1))
            else -> {
                @Suppress("DEPRECATION")
                vibrator.vibrate(PATTERN, -1)
            }
        }
        return true
    }

    private companion object {
        /// Off, on, off, on, in milliseconds.
        val PATTERN = longArrayOf(0, 40, 90, 40)
    }
}
