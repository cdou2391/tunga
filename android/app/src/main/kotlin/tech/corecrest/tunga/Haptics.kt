package tech.corecrest.tunga

import android.content.Context
import android.os.Build
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/// Vibrations stronger than Flutter's haptic feedback, which Android plays as
/// light touch effects, and felt even while another window, such as the
/// provider's USSD prompt, is over tunga. They follow the phone's touch
/// vibration setting: off there, tunga doesn't vibrate either.
class Haptics(private val context: Context, messenger: BinaryMessenger) {
    init {
        MethodChannel(messenger, "tech.corecrest.tunga/haptics").setMethodCallHandler { call, result ->
            when (val pattern = PATTERNS[call.method]) {
                null -> result.notImplemented()
                else -> result.success(play(pattern.first, pattern.second))
            }
        }
    }

    /// Whether touch vibration is on in the phone's settings.
    private fun isOn(): Boolean =
        Settings.System.getInt(
            context.contentResolver,
            Settings.System.HAPTIC_FEEDBACK_ENABLED,
            1,
        ) != 0

    /// [timings] alternate off and on, in milliseconds, each on at
    /// [amplitudes]' strength where the phone can vary it. False when it
    /// didn't vibrate: touch vibration is off, or the phone can't vibrate.
    private fun play(timings: LongArray, amplitudes: IntArray): Boolean {
        if (!isOn()) return false
        val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            context.getSystemService(VibratorManager::class.java)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
        if (vibrator == null || !vibrator.hasVibrator()) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val effect = if (vibrator.hasAmplitudeControl()) {
                VibrationEffect.createWaveform(timings, amplitudes, -1)
            } else {
                VibrationEffect.createWaveform(timings, -1)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                // As touch feedback, so the phone's own strength setting,
                // including off, applies.
                vibrator.vibrate(
                    effect,
                    VibrationAttributes.createForUsage(VibrationAttributes.USAGE_TOUCH),
                )
            } else {
                vibrator.vibrate(effect)
            }
        } else {
            @Suppress("DEPRECATION")
            vibrator.vibrate(timings, -1)
        }
        return true
    }

    private companion object {
        /// Each moment's timings, off then on in milliseconds, and strengths.
        val PATTERNS = mapOf(
            // One firm pulse as a payment starts.
            "paymentStarted" to (longArrayOf(0, 70) to intArrayOf(0, 255)),
            // One firm pulse as the scanner reads a code.
            "codeFound" to (longArrayOf(0, 60) to intArrayOf(0, 255)),
            // Two strong pulses when the provider's text says it went through.
            "messageIdentified" to (longArrayOf(0, 90, 110, 120) to intArrayOf(0, 255, 0, 255)),
            // One long buzz when the provider's text says it failed.
            "paymentFailed" to (longArrayOf(0, 380) to intArrayOf(0, 255)),
            // Two quick, softer buzzes when the keypad can't take a key.
            "keyRefused" to (longArrayOf(0, 35, 55, 35) to intArrayOf(0, 170, 0, 170)),
        )
    }
}
