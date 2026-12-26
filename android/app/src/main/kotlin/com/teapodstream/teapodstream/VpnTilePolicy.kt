package com.teapodstream.teapodstream

internal enum class TileAction { CONNECT, DISCONNECT, WAIT }

/** The tile may still receive a click queued before the last state change. */
internal data class VpnTilePolicy(val action: TileAction, val subtitle: String?) {
    companion object {
        fun forState(state: String): VpnTilePolicy = when (state) {
            "connected" -> VpnTilePolicy(TileAction.DISCONNECT, "Подключено")
            "reconnecting" -> VpnTilePolicy(TileAction.DISCONNECT, "Переподключение…")
            "connecting" -> VpnTilePolicy(TileAction.WAIT, "Подключение…")
            "awaitingPermission" -> VpnTilePolicy(TileAction.WAIT, "Ожидание разрешения…")
            "disconnecting" -> VpnTilePolicy(TileAction.WAIT, "Отключение…")
            "stopBlocked" -> VpnTilePolicy(TileAction.WAIT, "Завершение…")
            "blocked" -> VpnTilePolicy(TileAction.CONNECT, "Kill switch")
            "disconnected", "error" -> VpnTilePolicy(TileAction.CONNECT, null)
            else -> VpnTilePolicy(TileAction.WAIT, null)
        }
    }
}
