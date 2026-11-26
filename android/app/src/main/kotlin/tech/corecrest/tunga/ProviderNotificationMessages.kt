package tech.corecrest.tunga

/** The notification transaction path, with bodies read only after its guards. */
internal object ProviderNotificationMessages {
    fun read(
        packageName: String,
        defaultSmsPackage: String?,
        enabledSenders: () -> Set<String>,
        senderHeaders: () -> List<CharSequence?>,
        messageTexts: () -> List<CharSequence?>,
    ): List<String> {
        if (defaultSmsPackage.isNullOrBlank() || packageName != defaultSmsPackage) {
            return emptyList()
        }
        val sender = MessageSenders.senderIn(senderHeaders(), enabledSenders())
            ?: return emptyList()
        if (!MessageSenders.isTransactionSender(sender)) return emptyList()
        return messageTexts()
            .mapNotNull { it?.toString()?.trim() }
            .filter { MessageSenders.isTransaction(sender, it) }
            .distinct()
    }
}
