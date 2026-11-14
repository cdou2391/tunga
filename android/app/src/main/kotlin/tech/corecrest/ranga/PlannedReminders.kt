package tech.corecrest.ranga

import android.app.AlarmManager
import android.app.Notification
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Planned payment reminders. Dart sends the whole list each time; this keeps
 * it, encrypted with an Android Keystore key, so alarms can be set again after
 * the phone restarts, when the app database can't be opened.
 */
internal object PlannedReminders {
    private const val PREFS = "ranga_planned_reminders_v1"
    private const val KEY = "ranga_planned_reminders_v1"
    const val EXTRA_KEY = "reminder"

    data class Reminder(val key: String, val at: Long, val title: String, val text: String) {
        /** Stable per plan and due date, for both the alarm and the notification. */
        val id: Int get() = key.hashCode()
    }

    fun canNotify(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED

    @Synchronized
    fun sync(context: Context, incoming: List<Reminder>) {
        val previous = try { read(context) } catch (_: Exception) { emptyList() }
        val keep = incoming.map { it.key }.toSet()
        previous.forEach {
            cancelAlarm(context, it)
            // Paid, skipped or no longer due: take it down if it's showing.
            if (it.key !in keep) PhoneNotifications.cancel(context, it.id)
        }
        write(context, incoming)
        schedule(context, incoming)
    }

    /** Sets alarms again, such as after a restart. */
    @Synchronized
    fun reschedule(context: Context) {
        schedule(context, try { read(context) } catch (_: Exception) { emptyList() })
    }

    @Synchronized
    fun show(context: Context, key: String) {
        val reminder = (try { read(context) } catch (_: Exception) { emptyList() })
            .firstOrNull { it.key == key } ?: return
        // The lock screen shows only that something is due.
        PhoneNotifications.post(context, PhoneNotifications.plannedPayments, reminder.id,
            reminder.title, reminder.text, "Payment due", Notification.CATEGORY_REMINDER)
    }

    private fun schedule(context: Context, reminders: List<Reminder>) {
        val alarms = context.getSystemService(AlarmManager::class.java) ?: return
        val now = System.currentTimeMillis()
        reminders.filter { it.at > now }.forEach {
            // Inexact: Android may hold it back a little to save battery.
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, it.at, alarmIntent(context, it))
        }
    }

    private fun cancelAlarm(context: Context, reminder: Reminder) {
        context.getSystemService(AlarmManager::class.java)?.cancel(alarmIntent(context, reminder))
    }

    private fun alarmIntent(context: Context, reminder: Reminder): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            reminder.id,
            Intent(context, PlannedReminderReceiver::class.java)
                .putExtra(EXTRA_KEY, reminder.key),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(KEY, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            .apply {
                init(KeyGenParameterSpec.Builder(KEY,
                    KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .build())
            }.generateKey()
    }

    private fun read(context: Context): List<Reminder> {
        val encrypted = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString("reminders", null) ?: return emptyList()
        val envelope = JSONObject(encrypted)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128,
            Base64.decode(envelope.getString("iv"), Base64.NO_WRAP)))
        val plain = cipher.doFinal(Base64.decode(envelope.getString("data"), Base64.NO_WRAP))
        val items = JSONArray(String(plain, Charsets.UTF_8))
        return (0 until items.length()).map { index ->
            val item = items.getJSONObject(index)
            Reminder(item.getString("key"), item.getLong("at"),
                item.getString("title"), item.getString("text"))
        }
    }

    private fun write(context: Context, reminders: List<Reminder>) {
        val preferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (reminders.isEmpty()) {
            check(preferences.edit().remove("reminders").commit())
            return
        }
        val items = JSONArray()
        reminders.forEach {
            items.put(JSONObject().put("key", it.key).put("at", it.at)
                .put("title", it.title).put("text", it.text))
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val encrypted = cipher.doFinal(items.toString().toByteArray(Charsets.UTF_8))
        val envelope = JSONObject()
            .put("iv", Base64.encodeToString(cipher.iv, Base64.NO_WRAP))
            .put("data", Base64.encodeToString(encrypted, Base64.NO_WRAP))
        check(preferences.edit().putString("reminders", envelope.toString()).commit())
    }

    /** Reads the list Dart sent. Null if it isn't one. */
    fun fromDart(value: Any?): List<Reminder>? {
        val items = value as? List<*> ?: return null
        return items.map { item ->
            val map = item as? Map<*, *> ?: return null
            Reminder(
                map["key"] as? String ?: return null,
                (map["at"] as? Number)?.toLong() ?: return null,
                map["title"] as? String ?: return null,
                map["text"] as? String ?: return null,
            )
        }
    }
}

/** Shows a reminder when its alarm goes off. Only Ranga's own alarms reach it. */
class PlannedReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val key = intent.getStringExtra(PlannedReminders.EXTRA_KEY) ?: return
        PlannedReminders.show(context, key)
    }
}

/** Alarms don't survive a restart or an update, so they're set again. */
class PlannedReminderRestore : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED ||
            intent.action == Intent.ACTION_MY_PACKAGE_REPLACED
        ) {
            PlannedReminders.reschedule(context)
        }
    }
}
