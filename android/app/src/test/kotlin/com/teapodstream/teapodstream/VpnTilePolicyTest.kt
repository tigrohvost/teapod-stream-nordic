package com.teapodstream.teapodstream

import org.junit.Assert.assertEquals
import org.junit.Test

class VpnTilePolicyTest {
    @Test fun unconfirmedStopDoesNotAllowAQueuedConnect() {
        val stopping = VpnTilePolicy.forState("stopBlocked")
        assertEquals("Завершение…", stopping.subtitle)
        assertEquals(TileAction.WAIT, stopping.action)
        assertEquals(TileAction.CONNECT, VpnTilePolicy.forState("disconnected").action)
    }

    @Test fun aLiveReconnectCanBeCancelledButTransitionsNeverStartAnotherTunnel() {
        for (state in listOf("connected", "reconnecting")) {
            assertEquals(state, TileAction.DISCONNECT, VpnTilePolicy.forState(state).action)
        }
        for (state in listOf("awaitingPermission", "connecting", "disconnecting", "unknown")) {
            assertEquals(state, TileAction.WAIT, VpnTilePolicy.forState(state).action)
        }
        for (state in listOf("blocked", "error")) {
            assertEquals(state, TileAction.CONNECT, VpnTilePolicy.forState(state).action)
        }
    }
}
