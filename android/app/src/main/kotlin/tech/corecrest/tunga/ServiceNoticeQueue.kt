package tech.corecrest.tunga

import android.content.Context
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

/** Holds notices while Flutter is closed, encrypted with an Android Keystore key.
 * Entries leave this backlog only after Dart has saved them in the app database.
 */
internal object ServiceNoticeQueue {
    private const val PREFS = "tunga_service_notices_v1"
    private const val KEY = "tunga_service_notices_v1"
    private const val LIMIT = 100

    private fun canonical(body: String) = body.trim().replace(Regex("\\s+"), " ")

    @Synchronized
    fun add(context: Context, incoming: List<Map<String, Any>>) {
        if (incoming.isEmpty()) return
        try {
            val saved = read(context).toMutableList()
            val known = saved.map { canonical(it["body"] as String) }.toMutableSet()
            var changed = false
            incoming.forEach { notice ->
                if (known.add(canonical(notice["body"] as String))) {
                    saved.add(notice)
                    changed = true
                }
            }
            if (changed) write(context, saved.takeLast(LIMIT))
        } catch (_: Exception) {
            // Preserve the previous encrypted backlog if storage isn't available.
        }
    }

    @Synchronized
    fun pending(context: Context): List<Map<String, Any>> =
        try { read(context) } catch (_: Exception) { emptyList() }

    @Synchronized
    fun acknowledge(context: Context, body: String) {
        try {
            val saved = read(context)
            val remaining = saved.filter { canonical(it["body"] as String) != canonical(body) }
            if (remaining.size != saved.size) write(context, remaining)
        } catch (_: Exception) {
            // Retrying delivery is safe: the encrypted database deduplicates it.
        }
    }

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

    private fun read(context: Context): List<Map<String, Any>> {
        val encrypted = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString("pending", null) ?: return emptyList()
        val envelope = JSONObject(encrypted)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128,
            Base64.decode(envelope.getString("iv"), Base64.NO_WRAP)))
        val plain = cipher.doFinal(Base64.decode(envelope.getString("data"), Base64.NO_WRAP))
        val items = JSONArray(String(plain, Charsets.UTF_8))
        return (0 until items.length()).map { index ->
            val item = items.getJSONObject(index)
            mapOf("sender" to "MoMo", "body" to item.getString("body"),
                "receivedAt" to item.getLong("receivedAt"))
        }
    }

    private fun write(context: Context, notices: List<Map<String, Any>>) {
        val preferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (notices.isEmpty()) {
            check(preferences.edit().remove("pending").commit())
            return
        }
        val items = JSONArray()
        notices.forEach { items.put(JSONObject(it)) }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val encrypted = cipher.doFinal(items.toString().toByteArray(Charsets.UTF_8))
        val envelope = JSONObject()
            .put("iv", Base64.encodeToString(cipher.iv, Base64.NO_WRAP))
            .put("data", Base64.encodeToString(encrypted, Base64.NO_WRAP))
        check(preferences.edit().putString("pending", envelope.toString()).commit())
    }
}
