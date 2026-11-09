package tech.corecrest.ranga

import android.app.Notification
import android.content.ComponentName
import android.content.Context
import android.os.Bundle
import android.provider.Settings
import android.provider.Telephony
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

/**
 * Finds M-Money's and BK's messages in the notifications of the phone's SMS app.
 *
 * Nothing is saved here, and anything that doesn't look like a provider's
 * message is ignored without leaving this class.
 */
class ProviderMessageListener : NotificationListenerService() {
    override fun onListenerConnected() {
        connected = this
    }

    override fun onListenerDisconnected() {
        connected = null
    }

    override fun onNotificationPosted(notification: StatusBarNotification) {
        messagesIn(notification).forEach { onMessage?.invoke(it) }
    }

    private fun messagesIn(notification: StatusBarNotification): List<String> {
        if (notification.packageName != Telephony.Sms.getDefaultSmsPackage(this)) {
            return emptyList()
        }
        val extras = notification.notification.extras
        val sender = listOf(
            extras.getCharSequence(Notification.EXTRA_TITLE),
            extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE),
        )
        val prefixes = SENDERS.entries.firstOrNull { (name, _) ->
            sender.any { it?.toString()?.trim()?.startsWith(name, ignoreCase = true) == true }
        }?.value ?: return emptyList()
        val texts = mutableListOf(
            extras.getCharSequence(Notification.EXTRA_TEXT),
            extras.getCharSequence(Notification.EXTRA_BIG_TEXT),
        )
        // Inbox-style notifications keep each SMS in a separate text line.
        extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)?.let { texts.addAll(it) }
        // A conversation's messages are listed separately.
        @Suppress("DEPRECATION")
        extras.getParcelableArray(Notification.EXTRA_MESSAGES)?.forEach { message ->
            texts.add((message as? Bundle)?.getCharSequence("text"))
        }
        return texts
            .mapNotNull { it?.toString()?.trim() }
            .filter { text ->
                val plain = text.replace(Regex("\\s+"), " ")
                prefixes.any { plain.startsWith(it) }
            }
            .distinct()
    }

    private fun showing(): List<String> =
        try {
            activeNotifications.orEmpty().flatMap { messagesIn(it) }.distinct()
        } catch (_: SecurityException) {
            emptyList()
        }

    companion object {
        /** Who to read, and how their messages about money start. */
        private val SENDERS = mapOf(
            "M-Money" to listOf("*162*", "*164*", "*165*", "TransactionId:", "TxId:", "You have received"),
            "BKeBANK" to listOf("TRANSFER - EKASH"),
        )

        private var connected: ProviderMessageListener? = null

        /** Told about each provider's message as it arrives. */
        var onMessage: ((String) -> Unit)? = null

        fun active(): List<String> = connected?.showing().orEmpty()

        fun isEnabled(context: Context): Boolean {
            val enabled = Settings.Secure.getString(
                context.contentResolver,
                "enabled_notification_listeners",
            ) ?: return false
            val self = ComponentName(context, ProviderMessageListener::class.java)
            return enabled.split(":").any {
                ComponentName.unflattenFromString(it) == self
            }
        }
    }
}
