package tech.corecrest.tunga

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.os.Build

/** Posts tunga's own notifications. Each opens the app when tapped, and the
 * lock screen shows only [publicTitle] when the phone hides sensitive content.
 */
internal object PhoneNotifications {
    class Channel(val id: String, val name: String)

    val plannedPayments = Channel("planned_payments", "Planned payments")
    val notices = Channel("momo_notices", "MoMo notices")
    val accounts = Channel("accounts_found", "Accounts found")
    val texts = Channel("new_texts", "New texts")

    fun post(
        context: Context,
        channel: Channel,
        id: Int,
        title: String,
        text: String,
        publicTitle: String,
        category: String? = null,
        long: Boolean = false,
    ) {
        if (!PlannedReminders.canNotify(context)) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(channel.id, channel.name,
                    NotificationManager.IMPORTANCE_DEFAULT),
            )
        }
        val open = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?.let {
                PendingIntent.getActivity(context, id, it,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            }
        val public = builder(context, channel)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(publicTitle)
            .build()
        val notification = builder(context, channel)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(open)
            .setAutoCancel(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(public)
            .apply {
                if (category != null) setCategory(category)
                if (long) setStyle(Notification.BigTextStyle().bigText(text))
            }
            .build()
        try {
            manager.notify(id, notification)
        } catch (_: SecurityException) {
            // Permission taken away since the check.
        }
    }

    fun cancel(context: Context, id: Int) {
        context.getSystemService(NotificationManager::class.java)?.cancel(id)
    }

    @Suppress("DEPRECATION")
    private fun builder(context: Context, channel: Channel): Notification.Builder =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channel.id)
        } else {
            Notification.Builder(context)
        }
}

/** MoMo notices, accounts found in texts, and a heads-up for texts that came
 * while tunga was closed. Off until the person turns them on, and never while
 * tunga is on screen, where they show in Notifications.
 */
internal object PhoneNotices {
    private const val PREFS = "tunga_phone_notices_v1"
    private const val ENABLED = "enabled"
    private const val SHOWN = "shown"
    private const val NEW_TEXTS_ID = 4201

    /** Set by the activity as it comes and goes. */
    @Volatile
    var appVisible = false

    private fun preferences(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun isEnabled(context: Context) = preferences(context).getBoolean(ENABLED, false)

    fun setEnabled(context: Context, enabled: Boolean) {
        check(preferences(context).edit().putBoolean(ENABLED, enabled).commit())
        if (!enabled) clearNewTexts(context)
    }

    private fun shouldShow(context: Context) = !appVisible && isEnabled(context)

    /** A MoMo notice, once, however many ways it arrives. */
    @Synchronized
    fun notice(context: Context, body: String) {
        if (!shouldShow(context)) return
        val text = SmsBacklog.canonical(body)
        if (text.isEmpty()) return
        val id = text.hashCode()
        // Only a fingerprint is kept, never the text.
        val shown = preferences(context).getStringSet(SHOWN, emptySet()).orEmpty()
        if (id.toString() in shown) return
        val kept = if (shown.size >= 100) emptySet() else shown
        preferences(context).edit().putStringSet(SHOWN, kept + id.toString()).apply()
        PhoneNotifications.post(context, PhoneNotifications.notices, id,
            "MoMo", text, "MoMo notice", long = true)
    }

    /** Texts waiting for tunga to read them, while it isn't running. */
    fun newTexts(context: Context) {
        if (!shouldShow(context)) return
        val count = SmsBacklog.pending(context).count { !it.isNotice }
        if (count == 0) return
        PhoneNotifications.post(context, PhoneNotifications.texts, NEW_TEXTS_ID,
            if (count == 1) "New text to record" else "$count new texts to record",
            "Open tunga", "New texts")
    }

    fun clearNewTexts(context: Context) {
        PhoneNotifications.cancel(context, NEW_TEXTS_ID)
    }

    /** An account tunga found in a text but doesn't track. */
    fun accountFound(context: Context, key: String, name: String) {
        if (!shouldShow(context)) return
        PhoneNotifications.post(context, PhoneNotifications.accounts,
            "account:$key".hashCode(), "New account found", name, "New account found")
    }
}
