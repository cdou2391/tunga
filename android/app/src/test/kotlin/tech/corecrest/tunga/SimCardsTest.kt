package tech.corecrest.tunga

import org.junit.Assert.*
import org.junit.Test

class SimCardsTest {
    @Test fun knowsRwandasNetworksByCode() {
        assertEquals(SimCards.MTN, SimCards.networkOf(null, "635", "10"))
        assertEquals(SimCards.AIRTEL, SimCards.networkOf(null, "635", "13"))
        assertEquals(SimCards.AIRTEL, SimCards.networkOf(null, "635", "014"))
    }

    @Test fun elseByName() {
        assertEquals(SimCards.MTN, SimCards.networkOf("MTN RW", null, null))
        assertEquals(SimCards.AIRTEL, SimCards.networkOf("Airtel", "", ""))
        assertEquals(SimCards.AIRTEL, SimCards.networkOf("TIGO", null, null))
    }

    @Test fun anyOtherNetworkIsUnknown() {
        assertNull(SimCards.networkOf("Safaricom", "639", "02"))
        assertNull(SimCards.networkOf(null, "635", "12"))
        assertNull(SimCards.networkOf(null, null, null))
    }
}
