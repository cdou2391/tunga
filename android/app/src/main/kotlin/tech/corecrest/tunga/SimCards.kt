package tech.corecrest.tunga

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.telecom.PhoneAccountHandle
import android.telecom.TelecomManager
import android.telephony.SubscriptionInfo
import android.telephony.SubscriptionManager
import android.telephony.TelephonyManager

/**
 * The SIMs in the phone, which network each is on, and dialling a USSD code
 * through the one for a wallet, whatever SIM the person chose for calls.
 */
object SimCards {
    /** Whether tunga may see which SIMs are in the phone. */
    fun canRead(context: Context): Boolean =
        context.checkSelfPermission(Manifest.permission.READ_PHONE_STATE) ==
            PackageManager.PERMISSION_GRANTED

    /**
     * The wallet provider a SIM's network runs, by Rwanda's network codes
     * (MTN 635-10; Airtel 635-13 and 635-14, which took over Tigo) or else its
     * name. Null for any other network.
     */
    fun networkOf(carrier: String?, mcc: String?, mnc: String?): String? {
        val name = carrier.orEmpty().lowercase()
        val code = mnc?.trimStart('0')
        return when {
            mcc == "635" && code == "10" -> MTN
            mcc == "635" && (code == "13" || code == "14") -> AIRTEL
            "mtn" in name -> MTN
            "airtel" in name || "tigo" in name -> AIRTEL
            else -> null
        }
    }

    private fun networkOf(info: SubscriptionInfo): String? {
        val (mcc, mnc) =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                info.mccString to info.mncString
            } else {
                @Suppress("DEPRECATION")
                info.mcc.toString() to info.mnc.toString()
            }
        return networkOf(info.carrierName?.toString(), mcc, mnc)
    }

    /** What dialling through a wallet's SIM came to. */
    enum class Dialled(val wire: String) {
        OPENED("opened"),
        FAILED("failed"),

        /** No active SIM is on that wallet's network. */
        NO_SIM("no_sim"),

        /** Its SIM is there but Android wouldn't say how to call through it. */
        NO_CHOICE("no_choice"),
    }

    /**
     * Dials [code] through the SIM on [network]'s network. Where tunga can't
     * tell the SIMs apart (no permission, one SIM, a network it doesn't know,
     * two on the same one), it dials as before, through the SIM chosen for
     * calls. It never picks the other wallet's SIM.
     */
    fun dial(context: Context, code: String, network: String): Dialled {
        val uri = Uri.parse("tel:${Uri.encode(code)}")
        if (!canRead(context)) return plain(context, uri)
        val sims =
            try {
                context.getSystemService(SubscriptionManager::class.java)
                    ?.activeSubscriptionInfoList
                    .orEmpty()
            } catch (_: SecurityException) {
                return plain(context, uri)
            }
        val networks = sims.map { networkOf(it) }
        val matching = sims.filterIndexed { i, _ -> networks[i] == network }
        return when {
            matching.size == 1 && sims.size == 1 -> plain(context, uri)
            matching.size == 1 -> {
                val handle =
                    handleFor(context, matching.single().subscriptionId)
                        ?: return Dialled.NO_CHOICE
                through(context, uri, handle)
            }
            matching.isEmpty() && sims.isNotEmpty() && networks.none { it == null } ->
                Dialled.NO_SIM
            else -> plain(context, uri)
        }
    }

    private fun handleFor(context: Context, subscriptionId: Int): PhoneAccountHandle? {
        val telecom = context.getSystemService(TelecomManager::class.java) ?: return null
        val telephony = context.getSystemService(TelephonyManager::class.java)
        return try {
            telecom.callCapablePhoneAccounts.firstOrNull { handle ->
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && telephony != null) {
                    telephony.getSubscriptionId(handle) == subscriptionId
                } else {
                    // Before Android 11, a SIM's account id is its subscription.
                    handle.id == subscriptionId.toString()
                }
            }
        } catch (_: SecurityException) {
            null
        }
    }

    private fun through(context: Context, uri: Uri, handle: PhoneAccountHandle): Dialled =
        try {
            val telecom = context.getSystemService(TelecomManager::class.java)
                ?: return Dialled.FAILED
            telecom.placeCall(
                uri,
                Bundle().apply {
                    putParcelable(TelecomManager.EXTRA_PHONE_ACCOUNT_HANDLE, handle)
                },
            )
            Dialled.OPENED
        } catch (_: SecurityException) {
            Dialled.FAILED
        }

    private fun plain(context: Context, uri: Uri): Dialled =
        try {
            context.startActivity(
                android.content.Intent(android.content.Intent.ACTION_CALL, uri)
                    .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            Dialled.OPENED
        } catch (_: android.content.ActivityNotFoundException) {
            Dialled.FAILED
        } catch (_: SecurityException) {
            Dialled.FAILED
        }

    const val MTN = "MTN MoMo"
    const val AIRTEL = "Airtel Money"
}
