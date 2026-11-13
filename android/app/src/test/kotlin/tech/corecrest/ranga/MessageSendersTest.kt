package tech.corecrest.ranga

import org.junit.Assert.*
import org.junit.Test

class MessageSendersTest {
    @Test fun newUsersStartWithNoSendersSelected() {
        assertTrue(MessageSenders.initialSelection(false).isEmpty())
    }

    @Test fun existingAccessPreservesThePreviouslySupportedSenders() {
        assertEquals(setOf("M-Money", "BKeBANK", "BK BANK", "BKCardalert", "MoMo"), MessageSenders.initialSelection(true))
    }

    @Test fun eachSenderCanBeDisabledIndependently() {
        MessageSenders.ids.forEach { disabled ->
            val enabled = MessageSenders.ids.toSet() - disabled
            assertNull(MessageSenders.senderIn(listOf(disabled), enabled))
            enabled.forEach { id ->
                assertEquals(id, MessageSenders.senderIn(listOf(id), enabled))
            }
        }
    }

    @Test fun unrelatedAndPrefixLookalikeSendersAreRejected() {
        val enabled = MessageSenders.ids.toSet()
        listOf("M-Money offers", "BKeBANK-fake", "BK BANK offers", "BKBANK", "MoMo offers", "Someone", "", null).forEach { title ->
            assertNull(MessageSenders.senderIn(listOf(title), enabled))
        }
        assertNull(MessageSenders.senderIn(listOf("M-Money"), emptySet()))
    }

    @Test fun senderMatchingAllowsCaseAndWhitespaceButNeverSearchesTheBody() {
        assertEquals("M-Money", MessageSenders.senderIn(listOf(null, " m-money "), setOf("M-Money")))
        assertNull(MessageSenders.senderIn(listOf("You have received money from M-Money"), MessageSenders.ids.toSet()))
    }

    @Test fun serviceNoticesCannotEnterTheTransactionPath() {
        assertFalse(MessageSenders.transactionPrefixes.containsKey("MoMo"))
        assertEquals(setOf("M-Money", "BKeBANK", "BK BANK"), MessageSenders.transactionPrefixes.keys)
    }

    @Test fun theBankAlertSenderStartsAsTheBankTransferSenderIs() {
        assertEquals("BKeBANK", MessageSenders.followsSender["BK BANK"])
        assertTrue(MessageSenders.ids.containsAll(MessageSenders.followsSender.values))
    }

    @Test fun olderBankSpellingsCountAsTheBankSenders() {
        val enabled = MessageSenders.ids.toSet()
        assertEquals("BKeBANK", MessageSenders.senderFor("BKeBank", enabled))
        assertEquals("BK BANK", MessageSenders.senderFor("BK Bank", enabled))
        assertEquals("MoMo", MessageSenders.senderFor("MOMO", enabled))
        assertNull(MessageSenders.senderFor("BK Cards", enabled))
        assertEquals("BKCardalert", MessageSenders.senderFor("BKCardalert", enabled))
    }

    @Test fun onlyTransactionsAndMoMoNoticesAreRead() {
        assertTrue(MessageSenders.isRead(ProviderText("M-Money", "TxId: 1 You have paid RWF 100", 1)))
        assertTrue(MessageSenders.isRead(ProviderText("BK BANK", "Dear TEST, your account", 1)))
        assertTrue(
            MessageSenders.isRead(
                ProviderText("BKCardalert", "TEST,EUR49 Purchase approved with **1234 at Dublin on 12:02 01.11.26.", 1),
            ),
        )
        assertNull(MessageSenders.senderFor("BK Cards", MessageSenders.ids.toSet()))
        assertTrue(MessageSenders.isRead(ProviderText("MoMo", "Service notice", 1)))
        assertFalse(MessageSenders.isRead(ProviderText("M-Money", "Win a prize today", 1)))
        assertFalse(MessageSenders.isRead(ProviderText("BKeBANK", "Your OTP is 1234", 1)))
        assertFalse(MessageSenders.isRead(ProviderText("MoMo", "   ", 1)))
    }
    @Test fun theBanksMobileBankingTextsAreRead() {
        listOf(
            "TRANSFER - Bank of Kigali Credited account: 1",
            "TRANSFER - MTN mobile money Credited account: 1",
            "Bill payment - Cash Power Credited A/C: 1",
            "Bank of Kigali Alert Notification - Account Debited A/c No.: 1",
            " Alert Notification - Account Credited A/c No.: 1",
        ).forEach { body -> assertTrue(body, MessageSenders.isTransaction("BKeBANK", body)) }
        assertFalse(MessageSenders.isTransaction("BKeBANK", "123456 This is your one-time passcode"))
    }
    @Test fun moreMoMoAndBankTransactionsAreRead() {
        listOf(
            "You have via agent: TEST (*1), withdrawn 100 RWF",
            "7,250 RWF has been used to pay your loan at 2026-11-01",
            "Your repayment of 100 RWF for loan id 1",
            "Repayment of 100 RWF initiated by Test",
        ).forEach { assertTrue(it, MessageSenders.isTransaction("M-Money", it)) }
        listOf(
            "TRANSFER - Test Bank Rwanda Credited account: 1",
            "TRANSFER Credited account: 1",
            "BK Pay Beneficiary: TEST Credited account: 1",
        ).forEach { assertTrue(it, MessageSenders.isTransaction("BKeBANK", it)) }
        assertFalse(MessageSenders.isTransaction("M-Money", "Your loan application of 100 RWF"))
    }
}
