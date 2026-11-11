package tech.corecrest.ranga

/** Exact sender IDs, never arbitrary prefixes or message-body guesses. */
internal object MessageSenders {
    val ids = listOf("M-Money", "BKeBANK", "BK BANK", "MoMo")
    val transactionPrefixes = mapOf(
        "M-Money" to listOf("*162*", "*164*", "*165*", "TransactionId:", "TxId:", "You have received"),
        "BKeBANK" to listOf("TRANSFER - EKASH"),
        "BK BANK" to listOf("Dear "),
    )

    /** A sender added later starts as the one it was added beside. */
    val followsSender = mapOf("BK BANK" to "BKeBANK")

    fun initialSelection(hasNotificationAccess: Boolean): Set<String> =
        if (hasNotificationAccess) ids.toSet() else emptySet()

    fun senderIn(headers: List<CharSequence?>, enabled: Set<String>): String? =
        ids.firstOrNull { id ->
            id in enabled && headers.any { it?.toString()?.trim()?.equals(id, ignoreCase = true) == true }
        }
}
