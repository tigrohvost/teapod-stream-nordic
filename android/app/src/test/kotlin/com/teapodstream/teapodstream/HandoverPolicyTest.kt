package com.teapodstream.teapodstream

import org.junit.Assert.*
import org.junit.Test

class HandoverPolicyTest {
    private val wifi = Uplink(wifi = true, validated = true, portal = false)
    private val lte = wifi.copy(wifi = false)
    private val portal = wifi.copy(validated = false, portal = true)

    @Test fun missingAtRegistrationOrLossWithoutOnLostFallsBackImmediately() {
        val next = decideHandover(mapOf("mobile" to lte), "wifi", false, true)!!
        assertEquals("mobile", next.target)
        assertFalse(next.needsProof)
        assertTrue(next.delayMs < 1_000)
    }

    @Test fun workingMobileSessionSurvivesLoginAndDisappearingCandidates() {
        val networks = mutableMapOf("mobile" to lte)
        fun move() = decideHandover(networks, "mobile", false, true)
        assertNull(move())
        networks["wifi"] = wifi.copy(validated = false)
        assertNull(move())
        networks["wifi"] = wifi
        assertTrue(move()!!.needsProof)
        networks["wifi"] = portal
        assertNull(move())
        networks.remove("wifi")
        assertNull(move())
    }

    @Test fun returnToWifiIsDebouncedAndDoesNotLoop() {
        val both = mapOf("mobile" to lte, "wifi" to wifi)
        val move = decideHandover(both, "mobile", false, false)!!
        assertEquals("wifi", move.target)
        assertTrue(move.delayMs >= 1_000)
        assertFalse(move.needsProof)
        assertNull(decideHandover(both, "wifi", false, false))
    }

    @Test fun noNetworkSuspendsOnceAndRecoversEvenAfterLongOfflinePeriod() {
        val networks = mutableMapOf<String, Uplink>()
        assertNull(decideHandover(networks, "wifi", false, false)!!.target)
        repeat(100) { assertNull(decideHandover(networks, null, false, false)) }
        networks["wifi"] = portal
        assertNull(decideHandover(networks, null, false, false))
        networks["mobile"] = lte
        assertEquals("mobile", decideHandover(networks, null, false, false)!!.target)
    }

    @Test fun sameIdCanRecoverButNeverPinAnUnusableWifiOverMobile() {
        val networks = mutableMapOf("wifi" to wifi, "mobile" to lte)
        assertEquals("wifi", decideHandover(networks, "wifi", true, true)!!.target)
        networks["wifi"] = portal
        assertEquals("mobile", decideHandover(networks, "wifi", true, true)!!.target)
        networks["wifi"] = wifi.copy(validated = false)
        assertEquals("mobile", chooseUplink(networks, "wifi"))
    }
}
