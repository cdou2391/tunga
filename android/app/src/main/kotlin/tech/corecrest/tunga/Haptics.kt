package tech.corecrest.tunga

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/// Vibrations stronger than Flutter's haptic feedback, which Android plays as
/// light touch effects, and felt even while another window, such as the
/// provider's USSD prompt, is over tunga.
class Haptics(private val context: Context, messenger: BinaryMessenger) {
    init {
        MethodChannel(messenger, "tech.corecrest.tunga/haptics").setMethodCallHandler { call, result ->
            when (call.method) {
                "paymentStarted" -> result.success(play(START_TIMINGS, START_AMPLITUDES))
                "messageIdentified" -> result.success(play(MESSAGE_TIMINGS, MESSAGE_AMPLITUDES))
                else -> result.notImplemented()
            }
        }
    }

    /// [timings] alternate off and on, in milliseconds, each on at
    /// [amplitudes]' strength where the phone can vary it. False on a phone
    /// that can't vibrate.
    private fun play(timings: LongArray, amplitudes: IntArray): Boolean {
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
            vibrator.vibrate(effect)
        } else {
            @Suppress("DEPRECATION")
            vibrator.vibrate(timings, -1)
        }
        return true
    }

    private companion object {
        /// One firm pulse as a payment starts.
        val START_TIMINGS = longArrayOf(0, 70)
        val START_AMPLITUDES = intArrayOf(0, 255)

        /// Two strong pulses when the provider's text is recognised.
        val MESSAGE_TIMINGS = longArrayOf(0, 90, 110, 120)
        val MESSAGE_AMPLITUDES = intArrayOf(0, 255, 0, 255)
    }
}
