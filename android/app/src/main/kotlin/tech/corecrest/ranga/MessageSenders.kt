package tech.corecrest.ranga

/** Exact sender IDs, never arbitrary prefixes or message-body guesses. */
internal object MessageSenders {
    val ids = listOf("M-Money", "BKeBANK", "BK BANK", "MoMo")
    val transactionPrefixes = mapOf(
        "M-Money" to listOf("*162*", "*164*", "*165*", "TransactionId:", "TxId:", "You have received"),
        "BKeBANK" to listOf(
            "TRANSFER - EKASH",
            "TRANSFER - Bank of Kigali",
            "TRANSFER - MTN mobile money",
            "Bill payment - ",
            "Bank of Kigali Alert Notification",
            "Alert Notification - Account",
        ),
        "BK BANK" to listOf("Dear "),
    )

    /** A sender added later starts as the one it was added beside. */
    val followsSender = mapOf("BK BANK" to "BKeBANK")

    fun initialSelection(hasNotificationAccess: Boolean): Set<String> =
        if (hasNotificationAccess) ids.toSet() else emptySet()

    /** MoMo's service notices, which never enter the transaction path. */
    const val NOTICE_SENDER = "MoMo"

    /** The sender ID a text's [address] is, if Ranga reads it and it's turned on. */
    fun senderFor(address: CharSequence?, enabled: Set<String>): String? =
        senderIn(listOf(address), enabled)

    /** Whether [body] from [sender] is a transaction Ranga reads. */
    fun isTransaction(sender: String, body: String): Boolean {
        val prefixes = transactionPrefixes[sender] ?: return false
        val plain = body.trim().replace(Regex("\\s+"), " ")
        return prefixes.any { plain.startsWith(it) }
    }

    /** A text Ranga reads: a transaction, or a MoMo service notice. */
    fun isRead(text: ProviderText): Boolean =
        text.body.isNotBlank() &&
            (text.isNotice || isTransaction(text.sender, text.body))

    fun senderIn(headers: List<CharSequence?>, enabled: Set<String>): String? =
        ids.firstOrNull { id ->
            id in enabled && headers.any { it?.toString()?.trim()?.equals(id, ignoreCase = true) == true }
        }
}
