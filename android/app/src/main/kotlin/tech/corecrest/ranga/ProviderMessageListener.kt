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
 * Finds transaction messages and MoMo service notices in the phone's SMS app.
 *
 * Transaction text is only forwarded. MoMo notices wait in an encrypted
 * backlog until Flutter has saved them. Other notifications are ignored.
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
        val notices = noticesIn(notification)
        ServiceNoticeQueue.add(this, notices)
        notices.forEach { onNotice?.invoke(it) }
    }

    private fun noticesIn(notification: StatusBarNotification): List<Map<String, Any>> {
        if ("MoMo" !in MessageSenderPreferences.enabled(this)) return emptyList()
        if (notification.packageName != Telephony.Sms.getDefaultSmsPackage(this)) {
            return emptyList()
        }
        val extras = notification.notification.extras
        val isMoMo = listOf(
            extras.getCharSequence(Notification.EXTRA_TITLE),
            extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE),
        ).any { it?.toString()?.trim()?.equals("MoMo", ignoreCase = true) == true }
        if (!isMoMo) return emptyList()

        val fallbackTime = notification.notification.`when`.takeIf { it > 0 }
            ?: notification.postTime
        fun notice(body: CharSequence?, at: Long): Map<String, Any>? {
            val text = body?.toString()?.trim().orEmpty()
            if (text.isEmpty()) return null
            return mapOf("sender" to "MoMo", "body" to text, "receivedAt" to at)
        }

        // Prefer individual conversation messages, then inbox lines, then the
        // full text. Don't also forward a shortened EXTRA_TEXT preview.
        @Suppress("DEPRECATION")
        val conversation = extras.getParcelableArray(Notification.EXTRA_MESSAGES)
            ?.mapNotNull { raw ->
                val message = raw as? Bundle ?: return@mapNotNull null
                val at = message.getLong("time", fallbackTime).takeIf { it > 0 }
                    ?: fallbackTime
                notice(message.getCharSequence("text"), at)
            }.orEmpty()
        if (conversation.isNotEmpty()) return conversation.distinctBy { it["body"] }
        val lines = extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)
            ?.mapNotNull { notice(it, fallbackTime) }.orEmpty()
        if (lines.isNotEmpty()) return lines.distinctBy { it["body"] }
        val full = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
            ?.takeIf { it.isNotBlank() }
            ?: extras.getCharSequence(Notification.EXTRA_TEXT)
        return listOfNotNull(notice(full, fallbackTime))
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
        // Decide from the sender header before extracting any message bodies.
        val id = MessageSenders.senderIn(sender, MessageSenderPreferences.enabled(this))
            ?: return emptyList()
        val prefixes = MessageSenders.transactionPrefixes[id] ?: return emptyList()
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

    private fun showingNotices(): List<Map<String, Any>> =
        try {
            activeNotifications.orEmpty().flatMap { noticesIn(it) }.distinctBy { it["body"] }
        } catch (_: SecurityException) {
            emptyList()
        }

    companion object {
        private var connected: ProviderMessageListener? = null

        /** Told about each provider's message as it arrives. */
        var onMessage: ((String) -> Unit)? = null
        var onNotice: ((Map<String, Any>) -> Unit)? = null

        fun active(): List<String> = connected?.showing().orEmpty()
        fun activeNotices(context: Context): List<Map<String, Any>> {
            if (!isEnabled(context) || "MoMo" !in MessageSenderPreferences.enabled(context)) {
                return emptyList()
            }
            val showing = connected?.showingNotices().orEmpty()
            ServiceNoticeQueue.add(context, showing)
            return (ServiceNoticeQueue.pending(context) + showing).distinctBy { it["body"] }
        }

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
