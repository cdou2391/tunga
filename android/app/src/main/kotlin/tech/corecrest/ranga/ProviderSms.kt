package tech.corecrest.ranga

import android.Manifest
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.provider.Telephony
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

/** One provider text, from the inbox or as it arrived. */
internal data class ProviderText(val sender: String, val body: String, val receivedAt: Long) {
    val isNotice get() = sender == MessageSenders.NOTICE_SENDER

    fun toMap(): Map<String, Any> =
        mapOf("sender" to sender, "body" to body, "receivedAt" to receivedAt)
}

/**
 * Reads the chosen providers' texts from the SMS inbox. Each catch-up starts
 * where the last acknowledged one stopped, and texts that arrived while Ranga
 * was closed wait in [SmsBacklog] until Dart has recorded them.
 */
internal object ProviderSms {
    private const val PREFS = "ranga_sms_v1"
    private const val READ_UP_TO = "read_up_to"

    /** Before access was first used, only this much of the inbox is read. */
    private const val FIRST_LOOK_BACK = 10 * 60 * 1000L

    private var servedUpTo: Long? = null
    private var servedBacklog: Set<String> = emptySet()

    fun hasAccess(context: Context) =
        context.checkSelfPermission(Manifest.permission.READ_SMS) ==
            PackageManager.PERMISSION_GRANTED

    /** Texts from the chosen senders not yet acknowledged, oldest first. */
    @Synchronized
    fun unread(context: Context): List<ProviderText> {
        val enabled = MessageSenderPreferences.enabled(context)
        val preferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        var since = preferences.getLong(READ_UP_TO, -1)
        if (since < 0) {
            since = System.currentTimeMillis() - FIRST_LOOK_BACK
            preferences.edit().putLong(READ_UP_TO, since).commit()
        }
        val inbox = if (hasAccess(context) && enabled.isNotEmpty()) {
            try {
                inboxSince(context, since, enabled)
            } catch (_: Exception) {
                emptyList()
            }
        } else {
            emptyList()
        }
        val waiting = SmsBacklog.pending(context).filter { it.sender in enabled }
        servedUpTo = (inbox.map { it.receivedAt } + since).max()
        servedBacklog = waiting.map { SmsBacklog.canonical(it.body) }.toSet()
        return (inbox + waiting)
            .distinctBy { it.sender to SmsBacklog.canonical(it.body) }
            .sortedBy { it.receivedAt }
    }

    /** The chosen senders' texts after [since], oldest first, for importing
     * history. Where the catch-up has read up to doesn't change. */
    fun since(context: Context, since: Long): List<ProviderText> {
        val enabled = MessageSenderPreferences.enabled(context)
        if (!hasAccess(context) || enabled.isEmpty()) return emptyList()
        return inboxSince(context, since, enabled)
    }

    /** Dart has recorded everything [unread] last returned. */
    @Synchronized
    fun acknowledge(context: Context) {
        val upTo = servedUpTo ?: return
        val preferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (upTo > preferences.getLong(READ_UP_TO, -1)) {
            preferences.edit().putLong(READ_UP_TO, upTo).commit()
        }
        SmsBacklog.remove(context, servedBacklog)
        servedUpTo = null
        servedBacklog = emptySet()
    }

    /** The inbox's texts after [since] from [enabled] senders, whatever their case. */
    private fun inboxSince(context: Context, since: Long, enabled: Set<String>): List<ProviderText> {
        val ids = MessageSenders.ids.filter { it in enabled }
        // Some older texts spell a sender differently, such as "BKeBank", and the
        // inbox compares text exactly, so both sides are lowered.
        val selection = "${Telephony.Sms.DATE} > ? AND LOWER(${Telephony.Sms.ADDRESS}) IN (" +
            ids.joinToString(",") { "?" } + ")"
        val arguments = arrayOf(since.toString()) + ids.map { it.lowercase() }
        val texts = mutableListOf<ProviderText>()
        context.contentResolver.query(
            Telephony.Sms.Inbox.CONTENT_URI,
            arrayOf(Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE),
            selection,
            arguments,
            "${Telephony.Sms.DATE} ASC",
        )?.use { cursor ->
            while (cursor.moveToNext()) {
                val sender = MessageSenders.senderFor(cursor.getString(0), enabled) ?: continue
                val body = cursor.getString(1)?.trim().orEmpty()
                val text = ProviderText(sender, body, cursor.getLong(2))
                if (MessageSenders.isRead(text)) texts.add(text)
            }
        }
        return texts
    }
}

/** Hears each provider text as it arrives, even while Ranga is closed. */
class ProviderSmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        val parts = Telephony.Sms.Intents.getMessagesFromIntent(intent) ?: return
        val enabled = MessageSenderPreferences.enabled(context)
        if (enabled.isEmpty()) return
        // A long text arrives in parts, from the same sender.
        val texts = parts.filterNotNull()
            .groupBy { it.displayOriginatingAddress ?: it.originatingAddress }
            .mapNotNull { (address, pieces) ->
                val sender = MessageSenders.senderFor(address, enabled) ?: return@mapNotNull null
                val body = pieces.joinToString("") { it.displayMessageBody ?: it.messageBody ?: "" }
                    .trim()
                ProviderText(sender, body, pieces.minOf { it.timestampMillis })
            }
            .filter(MessageSenders::isRead)
        if (texts.isEmpty()) return
        // Kept until Dart has recorded it, in case Ranga isn't running.
        SmsBacklog.add(context, texts)
        texts.forEach { text ->
            if (text.isNotice) {
                ProviderMessageListener.onNotice?.invoke(text.toMap())
                PhoneNotices.notice(context, text.body)
            } else {
                ProviderMessageListener.onMessage?.invoke(text.body)
            }
        }
        // Without Ranga running, nothing can tell yet what the texts need.
        if (ProviderMessageListener.onMessage == null && texts.any { !it.isNotice }) {
            PhoneNotices.newTexts(context)
        }
    }
}

/** Texts heard while Ranga was closed, encrypted with an Android Keystore key. */
internal object SmsBacklog {
    private const val PREFS = "ranga_sms_backlog_v1"
    private const val KEY = "ranga_sms_backlog_v1"
    private const val LIMIT = 200

    fun canonical(body: String) = body.trim().replace(Regex("\\s+"), " ")

    @Synchronized
    fun add(context: Context, incoming: List<ProviderText>) {
        try {
            val saved = read(context).toMutableList()
            val known = saved.map { canonical(it.body) }.toMutableSet()
            val added = incoming.filter { known.add(canonical(it.body)) }
            if (added.isNotEmpty()) write(context, (saved + added).takeLast(LIMIT))
        } catch (_: Exception) {
            // The inbox catch-up on the next open still finds it.
        }
    }

    @Synchronized
    fun pending(context: Context): List<ProviderText> =
        try { read(context) } catch (_: Exception) { emptyList() }

    @Synchronized
    fun remove(context: Context, bodies: Set<String>) {
        if (bodies.isEmpty()) return
        try {
            val saved = read(context)
            val remaining = saved.filter { canonical(it.body) !in bodies }
            if (remaining.size != saved.size) write(context, remaining)
        } catch (_: Exception) {
            // Recording it again is harmless: Ranga keeps one record per reference.
        }
    }

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(KEY, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            .apply {
                init(
                    KeyGenParameterSpec.Builder(
                        KEY,
                        KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
                    )
                        .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                        .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                        .build(),
                )
            }.generateKey()
    }

    private fun read(context: Context): List<ProviderText> {
        val sealed = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString("pending", null) ?: return emptyList()
        val envelope = JSONObject(sealed)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(
            Cipher.DECRYPT_MODE,
            key(),
            GCMParameterSpec(128, Base64.decode(envelope.getString("iv"), Base64.NO_WRAP)),
        )
        val plain = cipher.doFinal(Base64.decode(envelope.getString("data"), Base64.NO_WRAP))
        val items = JSONArray(String(plain, Charsets.UTF_8))
        return (0 until items.length()).map { index ->
            val item = items.getJSONObject(index)
            ProviderText(item.getString("sender"), item.getString("body"), item.getLong("receivedAt"))
        }
    }

    private fun write(context: Context, texts: List<ProviderText>) {
        val preferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (texts.isEmpty()) {
            check(preferences.edit().remove("pending").commit())
            return
        }
        val items = JSONArray()
        texts.forEach { items.put(JSONObject(it.toMap())) }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val sealed = cipher.doFinal(items.toString().toByteArray(Charsets.UTF_8))
        val envelope = JSONObject()
            .put("iv", Base64.encodeToString(cipher.iv, Base64.NO_WRAP))
            .put("data", Base64.encodeToString(sealed, Base64.NO_WRAP))
        check(preferences.edit().putString("pending", envelope.toString()).commit())
    }
}
