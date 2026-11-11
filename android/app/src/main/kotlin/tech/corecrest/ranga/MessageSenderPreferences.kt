package tech.corecrest.ranga

import android.content.Context

/** Native preferences also apply while the Flutter UI is closed. */
internal object MessageSenderPreferences {
    private const val PREFS = "ranga_message_senders_v1"

    @Synchronized
    fun read(context: Context): Map<String, Boolean> {
        val saved = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!saved.getBoolean("initialized", false)) {
            // Preserve capture for people who already granted access before this
            // feature. New users choose sender IDs before enabling Android access.
            val selected = MessageSenders.initialSelection(ProviderMessageListener.isEnabled(context))
            val edit = saved.edit().putBoolean("initialized", true)
            MessageSenders.ids.forEach { edit.putBoolean(it, it in selected) }
            check(edit.commit())
        }
        // A sender added in an update follows the setting of the one it joins.
        val missing = MessageSenders.ids.filterNot { saved.contains(it) }
        if (missing.isNotEmpty()) {
            val edit = saved.edit()
            missing.forEach { id ->
                val leader = MessageSenders.followsSender[id]
                edit.putBoolean(id, leader != null && saved.getBoolean(leader, false))
            }
            check(edit.commit())
        }
        return MessageSenders.ids.associateWith { saved.getBoolean(it, false) }
    }

    @Synchronized
    fun setEnabled(context: Context, sender: String, enabled: Boolean) {
        require(sender in MessageSenders.ids)
        read(context)
        check(context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().putBoolean(sender, enabled).commit())
    }

    fun enabled(context: Context): Set<String> = try {
        read(context).filterValues { it }.keys
    } catch (_: Exception) {
        // If settings can't be read, do not process message content.
        emptySet()
    }
}
