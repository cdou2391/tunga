package tech.corecrest.ranga

import org.junit.Assert.*
import org.junit.Test

class ProviderNotificationMessagesTest {
    private val smsApp = "test.default.sms"
    private val enabled = MessageSenders.ids.toSet()
    // Fabricated texts in each provider's format, never real messages.
    private val card = "TEST,RWF5 000 Purchase approved with **1234 at TEST SHOP on 16:02 06.11.26."
    private val fixtures = mapOf(
        "M-Money" to "TxId:123456*S*Your payment of 100 RWF to TEST SHOP was completed.",
        "BKeBANK" to "TRANSFER - EKASH Beneficiary: TEST Credited account: 1234",
        "BK BANK" to "Dear TEST, your account ****1234 has been debited RWF100.",
        "BKCardalert" to card,
    )

    private fun read(
        sender: String,
        bodies: List<CharSequence?>,
        selected: Set<String> = enabled,
    ): List<String> = ProviderNotificationMessages.read(
        packageName = smsApp,
        defaultSmsPackage = smsApp,
        enabledSenders = { selected },
        senderHeaders = { listOf(sender) },
        messageTexts = { bodies },
    )

    private fun assertRejectedBeforeBodies(
        headers: List<CharSequence?>,
        selected: Set<String> = enabled,
    ) {
        val result = ProviderNotificationMessages.read(
            packageName = smsApp,
            defaultSmsPackage = smsApp,
            enabledSenders = { selected },
            senderHeaders = { headers },
            messageTexts = { throw AssertionError("Rejected sender's body was read") },
        )
        assertTrue(result.isEmpty())
    }

    @Test fun cardPatternsReachTheNotificationTransactionPath() {
        assertEquals(listOf(card), read("BKCardalert", listOf(card)))
        // Amount-prefixed loan texts use a pattern too, rather than a prefix.
        val loan = "7,250 RWF has been used to pay your loan at 2026-11-01"
        assertEquals(listOf(loan), read("M-Money", listOf(loan)))
    }

    @Test fun everySupportedTransactionSenderWorksWithoutSmsInboxAccess() {
        fixtures.forEach { (sender, body) ->
            assertEquals(sender, listOf(body), read(sender, listOf(body)))
        }
    }

    @Test fun unrelatedPackagesCannotReadHeadersSettingsOrBodies() {
        val result = ProviderNotificationMessages.read(
            packageName = "test.other.app",
            defaultSmsPackage = smsApp,
            enabledSenders = { throw AssertionError("Settings read for unrelated package") },
            senderHeaders = { throw AssertionError("Headers read for unrelated package") },
            messageTexts = { throw AssertionError("Body read for unrelated package") },
        )
        assertTrue(result.isEmpty())
    }

    @Test fun aMissingDefaultSmsAppCannotReadNotificationContent() {
        listOf(null, "").forEach { defaultPackage ->
            val result = ProviderNotificationMessages.read(
                packageName = smsApp,
                defaultSmsPackage = defaultPackage,
                enabledSenders = { enabled },
                senderHeaders = { throw AssertionError("No default SMS app") },
                messageTexts = { throw AssertionError("No default SMS app") },
            )
            assertTrue(result.isEmpty())
        }
    }

    @Test fun eachDisabledSenderIsRejectedBeforeBodiesAreExtracted() {
        fixtures.keys.forEach { sender ->
            assertRejectedBeforeBodies(listOf(sender), enabled - sender)
        }
        assertRejectedBeforeBodies(listOf("BKCardalert"), emptySet())
    }

    @Test fun unknownAndLookalikeHeadersNeverReadBodies() {
        listOf("BK Cards", "BKCardalert offers", "BKCard", "M-Money offers", "BKeBANK-fake", "Someone", "")
            .forEach { assertRejectedBeforeBodies(listOf(it)) }
        assertRejectedBeforeBodies(listOf(null, null))
    }

    @Test fun exactSenderMatchingAcceptsCaseWhitespaceAndConversationHeaders() {
        val result = ProviderNotificationMessages.read(
            packageName = smsApp,
            defaultSmsPackage = smsApp,
            enabledSenders = { enabled },
            senderHeaders = { listOf("Conversation", " bkcardalert ") },
            messageTexts = { listOf(card) },
        )
        assertEquals(listOf(card), result)
    }

    @Test fun momoServiceNoticesNeverEnterTransactionBodyExtraction() {
        assertRejectedBeforeBodies(listOf("MoMo"))
        assertRejectedBeforeBodies(listOf(" MOMO "))
    }

    @Test fun transactionLikeBodiesCannotSupplyTheirOwnSenderHeader() {
        assertRejectedBeforeBodies(listOf("TEST: BKCardalert $card"))
        assertRejectedBeforeBodies(listOf("You have received money from M-Money"))
    }

    @Test fun unsupportedBodiesAndOtherProvidersFormatsAreRejected() {
        fixtures.keys.forEach { sender ->
            assertTrue(read(sender, listOf("Your OTP is 1234", "Win a prize", "", null)).isEmpty())
        }
        assertTrue(read("BKCardalert", listOf(fixtures.getValue("M-Money"))).isEmpty())
        assertTrue(read("BKeBANK", listOf(card)).isEmpty())
    }

    @Test fun repeatedPreviewFullTextAndMessageLinesAreForwardedOnce() {
        val second = card.replace("5 000", "6 000")
        assertEquals(
            listOf(card, second),
            read("BKCardalert", listOf(null, " ", card, " $card ", second, card, second)),
        )
    }
}
