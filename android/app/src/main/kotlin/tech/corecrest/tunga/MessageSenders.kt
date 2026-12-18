package tech.corecrest.tunga

/** Exact sender IDs, never arbitrary prefixes or message-body guesses. */
internal object MessageSenders {
    val ids = listOf("M-Money", "BKeBANK", "BK BANK", "BKCardalert", "MoMo", "AirtelMoney", "IMBank RW")
    private val transactionPrefixes = mapOf(
        "M-Money" to listOf(
            "*162*",
            "*164*",
            "*165*",
            "TransactionId:",
            "TxId:",
            "You have received",
            "You have via agent",
            "Your repayment of",
            "Repayment of ",
        ),
        "BKeBANK" to listOf(
            "TRANSFER",
            "Bill payment - ",
            "BK Pay Beneficiary:",
            "Bank of Kigali Alert Notification",
            "Alert Notification - Account",
        ),
        "BK BANK" to listOf("Dear "),
    )

    /** Transactions that start with an amount rather than words. */
    private val transactionPatterns = mapOf(
        "M-Money" to listOf(Regex("^[\\d,]+ RWF has been used to pay your loan")),
        // Card texts start with the cardholder's name.
        "BKCardalert" to listOf(Regex("^[^,]*,\\s*[A-Z]{3}\\s*[\\d ,.]+ Purchase approved with \\*+\\d{4}")),
        // Airtel's texts start with a code and its transaction ID. Its first
        // text about money sent, "161TXN (…) Transaction of …", isn't read:
        // the second, with the same ID, has the fee and who it went to.
        "AirtelMoney" to listOf(
            Regex("^\\d*\\s*TID \\S+ You have received "),
            Regex("^\\*165\\*\\s*TID \\S+\\*S\\* Money successfully sent "),
            Regex("^\\*149\\*\\s*TID:?\\s*\\S+\\*S\\* Airtime of "),
        ),
        // I&M's texts start with the account holder's name.
        "IMBank RW" to listOf(
            Regex("^.+? ac [\\d*]+ (?:CR|DR) by [\\d,.]+ ?RWF on \\d{2}-\\d{2}-\\d{2}\\b"),
        ),
    )

    /** A sender added later starts as the one it was added beside. */
    val followsSender = mapOf("BK BANK" to "BKeBANK", "BKCardalert" to "BKeBANK")

    // Airtel Money and I&M came later: they're only read once the person turns
    // them on.
    fun initialSelection(hasNotificationAccess: Boolean): Set<String> =
        if (hasNotificationAccess) (ids - "AirtelMoney" - "IMBank RW").toSet() else emptySet()

    /** MoMo's service notices, which never enter the transaction path. */
    const val NOTICE_SENDER = "MoMo"

    /** The sender ID a text's [address] is, if tunga reads it and it's turned on. */
    fun senderFor(address: CharSequence?, enabled: Set<String>): String? =
        senderIn(listOf(address), enabled)

    /** Shared by inbox/history reads and live SMS reception, including cards.
     * Read the body only after the exact sender has been enabled. */
    fun readSms(
        address: CharSequence?,
        enabled: Set<String>,
        receivedAt: Long,
        body: () -> String,
    ): ProviderText? {
        val sender = senderFor(address, enabled) ?: return null
        val text = ProviderText(sender, body().trim(), receivedAt)
        return text.takeIf(::isRead)
    }

    /** Both prefix-based texts and pattern-based card/loan texts are supported. */
    fun isTransactionSender(sender: String): Boolean =
        sender in transactionPrefixes || sender in transactionPatterns

    /** Whether [body] from [sender] is a transaction tunga reads. */
    fun isTransaction(sender: String, body: String): Boolean {
        if (!isTransactionSender(sender)) return false
        val plain = body.trim().replace(Regex("\\s+"), " ")
        return transactionPrefixes[sender].orEmpty().any { plain.startsWith(it) } ||
            transactionPatterns[sender].orEmpty().any { it.containsMatchIn(plain) }
    }

    /** A text tunga reads: a transaction, or a MoMo service notice. */
    fun isRead(text: ProviderText): Boolean =
        text.body.isNotBlank() &&
            (text.isNotice || isTransaction(text.sender, text.body))

    fun senderIn(headers: List<CharSequence?>, enabled: Set<String>): String? =
        ids.firstOrNull { id ->
            id in enabled && headers.any { it?.toString()?.trim()?.equals(id, ignoreCase = true) == true }
        }
}
