package tech.corecrest.tunga

import org.junit.Assert.*
import org.junit.Test

class MessageSendersTest {
    private val cardPurchase =
        "TEST,RWF5 000 Purchase approved with **1234 at TEST SHOP on 16:02 06.11.26."

    @Test fun cardSmsAreRecognizedByTheSharedReceiverAndInboxFilter() {
        listOf("BKCardalert", " bkcardalert ", "BKCARDALERT").forEach { address ->
            val text = MessageSenders.readSms(address, MessageSenders.ids.toSet(), 123L) {
                " $cardPurchase "
            }
            assertEquals(ProviderText("BKCardalert", cardPurchase, 123L), text)
            assertFalse(text!!.isNotice)
            assertEquals("BKCardalert", text.toMap()["sender"])
        }
    }

    @Test fun imBankTransactionsAreReadOnlyWhenTurnedOn() {
        val credit = "TEST PERSON ac 4000*****01 CR by 1,000RWF on 07-11-26 at KIGALI HQ, " +
            "Ref:EKASH 30000000001 FROM TEST PERSON Bal=15,000RWF"
        val enabled = setOf("IMBank RW")
        assertEquals(
            ProviderText("IMBank RW", credit, 1L),
            MessageSenders.readSms("IMBank RW", enabled, 1L) { credit },
        )
        assertNull(MessageSenders.readSms("IMBank RW", emptySet(), 1L) {
            throw AssertionError("Disabled SMS body was read")
        })
        assertNull(MessageSenders.readSms("IMBank RW", enabled, 1L) { "Your OTP is 123456" })
        assertFalse("IMBank RW" in MessageSenders.initialSelection(hasNotificationAccess = true))
    }

    @Test fun disabledAndLookalikeCardSmsNeverReadTheirBodies() {
        listOf("BKCardalert", "BK Cards", "BKCardalert offers", null).forEach { address ->
            val selected = if (address == "BKCardalert") {
                MessageSenders.ids.toSet() - "BKCardalert"
            } else {
                MessageSenders.ids.toSet()
            }
            assertNull(MessageSenders.readSms(address, selected, 123L) {
                throw AssertionError("Rejected SMS body was read")
            })
        }
    }

    @Test fun cardSmsMustContainASupportedPurchase() {
        listOf("", "Your OTP is 1234", "Purchase declined", "Win a prize")
            .forEach { body ->
                assertNull(MessageSenders.readSms("BKCardalert", setOf("BKCardalert"), 123L) { body })
            }
    }

    @Test fun allSmsSendersKeepTheirExistingTransactionOrNoticeRoute() {
        mapOf(
            "M-Money" to "TxId:12345 Your payment of 100 RWF",
            "BKeBANK" to "TRANSFER - EKASH Beneficiary: TEST",
            "BK BANK" to "Dear TEST, your account has been credited",
            "BKCardalert" to cardPurchase,
            "MoMo" to "Test service maintenance notice",
        ).forEach { (sender, body) ->
            val text = MessageSenders.readSms(sender, MessageSenders.ids.toSet(), 123L) { body }
            assertNotNull(sender, text)
            assertEquals(sender == "MoMo", text!!.isNotice)
        }
    }

    @Test fun airtelMoneyReadsMoneyReceivedTheSecondTextAboutMoneySentAndAirtime() {
        val enabled = setOf("AirtelMoney")
        listOf(
            "151TID CI261210.0759.A01380R You have received RWF 1000 from TEST 250788123456 in MTN Rwanda.Your NEW BALANCE is RWF 2000.",
            "151TID CI261210.1043.Q09047R You have received RWF 1000 from TEST 250788123456 in MTN Rwanda.Your NEW BALANCE is RWF 1980.",
            "*165* TID MP261210.0907.E02821*S* Money successfully sent to TEST 0788123456 in MTN . Amt 1,000. CHARGES Rwf 20. NEW BAL is Rwf 980.. *EN#",
            "*149*TID:RC261210.1437.Q05117*S* Airtime of Rwf 1000 succeeded to 735123456 .Your New Balance Rwf 4980 *EN#",
        ).forEach { body ->
            assertEquals(ProviderText("AirtelMoney", body, 1L), MessageSenders.readSms("AirtelMoney", enabled, 1L) { body })
        }
        listOf(
            "161TXN (MP261210.0907.E02821) Transaction of RWF 1000 to E Kash App - 730498 successful.Your NEW BAL is RWF 980.",
            "Get 10GB for RWF 1000, dial *140#",
        ).forEach { body ->
            assertNull(MessageSenders.readSms("AirtelMoney", enabled, 1L) { body })
        }
    }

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
        assertFalse(MessageSenders.isTransactionSender("MoMo"))
        assertFalse(MessageSenders.isTransaction("MoMo", "TxId: 1 You have paid RWF 100"))
        assertEquals(
            setOf("M-Money", "BKeBANK", "BK BANK", "BKCardalert", "AirtelMoney", "IMBank RW"),
            MessageSenders.ids.filter(MessageSenders::isTransactionSender).toSet(),
        )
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
