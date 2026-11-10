package tech.corecrest.ranga

/** Exact sender IDs, never arbitrary prefixes or message-body guesses. */
internal object MessageSenders {
    val ids = listOf("M-Money", "BKeBANK", "MoMo")
    val transactionPrefixes = mapOf(
        "M-Money" to listOf("*162*", "*164*", "*165*", "TransactionId:", "TxId:", "You have received"),
        "BKeBANK" to listOf("TRANSFER - EKASH"),
    )

    fun initialSelection(hasNotificationAccess: Boolean): Set<String> =
        if (hasNotificationAccess) ids.toSet() else emptySet()

    fun senderIn(headers: List<CharSequence?>, enabled: Set<String>): String? =
        ids.firstOrNull { id ->
            id in enabled && headers.any { it?.toString()?.trim()?.equals(id, ignoreCase = true) == true }
        }
}
