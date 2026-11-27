package tech.corecrest.tunga

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

/**
 * Opens Bank of Kigali's BK Mobile at a transfer tunga filled in. Only BK
 * Mobile itself is opened, by package and signing certificate, never another
 * app that says it handles bkmobile:// links. Opening it pays nothing: the
 * person confirms in BK Mobile, or doesn't.
 */
class BkApp(private val activity: Activity, messenger: BinaryMessenger) {
    init {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            val uri = call.argument<String>("uri")
            when {
                call.method != "open" -> result.notImplemented()
                uri == null || !LINK.matches(uri) ->
                    result.error("invalid_link", "Only BK transfer links open here.", null)
                else -> result.success(open(uri))
            }
        }
    }

    private fun open(uri: String): String {
        when (trust()) {
            Trust.MISSING -> return "MISSING"
            Trust.UNTRUSTED -> return "UNTRUSTED"
            Trust.TRUSTED -> Unit
        }
        return try {
            // A fresh task: BK Mobile, already open on another screen, was seen
            // to ignore a link handed to it that way.
            activity.startActivity(
                Intent(Intent.ACTION_VIEW, Uri.parse(uri))
                    .setPackage(PACKAGE)
                    .addCategory(Intent.CATEGORY_BROWSABLE)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK),
            )
            "OPENED"
        } catch (_: ActivityNotFoundException) {
            "MISSING"
        } catch (_: SecurityException) {
            "FAILED"
        } catch (_: RuntimeException) {
            "FAILED"
        }
    }

    private enum class Trust { MISSING, UNTRUSTED, TRUSTED }

    private fun trust(): Trust {
        val manager = activity.packageManager
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                manager.getPackageInfo(PACKAGE, 0)
                val signed = SIGNERS.any { hex ->
                    manager.hasSigningCertificate(PACKAGE, bytes(hex), PackageManager.CERT_INPUT_SHA256)
                }
                if (signed) Trust.TRUSTED else Trust.UNTRUSTED
            } else {
                @Suppress("DEPRECATION")
                val signatures = manager.getPackageInfo(PACKAGE, PackageManager.GET_SIGNATURES).signatures
                // Before Android 9, every signer must be one of BK's.
                val digests = signatures?.map { sha256(it.toByteArray()) }.orEmpty()
                if (digests.isNotEmpty() && digests.all { it in SIGNERS }) Trust.TRUSTED else Trust.UNTRUSTED
            }
        } catch (_: PackageManager.NameNotFoundException) {
            Trust.MISSING
        }
    }

    private fun sha256(data: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(data).joinToString("") { "%02X".format(it) }

    private fun bytes(hex: String): ByteArray =
        ByteArray(hex.length / 2) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() }

    companion object {
        const val CHANNEL = "tech.corecrest.tunga/bk_app"
        const val PACKAGE = "rw.bk.bankofkigali"

        /** The links tunga builds; nothing else is handed to BK Mobile. */
        private val LINK = Regex("^bkmobile://pay/transfer/[0-9]{15}(\\?amount=[1-9][0-9]{0,8}&currency=RWF)?$")

        /**
         * SHA-256 of BK Mobile's signing certificate, in capitals without
         * colons. Read on 27 November 2026 from BK Mobile 1.46.7 as Google Play
         * installed it: its Play App Signing key, with no earlier signers. If
         * Bank of Kigali ever rotates it, Android 9 and later still accept the
         * old one through the rotation's lineage; add the new one here too.
         */
        private val SIGNERS: Set<String> = setOf(
            "2FCD9377CF563B53E6F1CB6ACF6A154FF18EE0A7BFC02150B999181FE40C0126",
        )
    }
}
