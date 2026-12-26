package com.teapodstream.teapodstream

internal data class Uplink(val wifi: Boolean, val validated: Boolean, val portal: Boolean)

internal fun <N> chooseUplink(networks: Map<N, Uplink>, current: N?): N? {
    val available = networks.filterValues { !it.portal }
    val ranked = available.mapValues { (_, n) -> (if (n.validated) 2 else 0) + (if (n.wifi) 1 else 0) }
    val best = ranked.values.maxOrNull() ?: return null
    return if (current != null && ranked[current] == best) current else ranked.entries.first { it.value == best }.key
}

/** Keep the selected path across a restart only while it remains validated. */
internal fun <N : Any> startUplink(networks: Map<N, Uplink>, preferred: N?, current: N?): N? {
    if (preferred != null && networks[preferred]?.let { it.validated && !it.portal } == true) return preferred
    return chooseUplink(networks, current)
}

/** null decision means keep observing; a decision with no target means suspend the tunnel. */
internal data class Handover<N>(val target: N?, val delayMs: Long, val needsProof: Boolean = false)

internal fun <N : Any> decideHandover(
    networks: Map<N, Uplink>,
    active: N?,
    linkChanged: Boolean,
    managed: Boolean,
): Handover<N>? {
    val next = chooseUplink(networks, active)
    // A passive observer remains registered indefinitely while offline. No retries or timers.
    if (active == null && next == null) return null
    if (active == null || networks[active]?.portal != false) {
        // Let Android deliver the rest of its callback batch, including a replacement network.
        return Handover(next, 450L)
    }
    // A pending or failed exit check on Wi-Fi must not suppress a rebind on LTE.
    // The replacement session will check Wi-Fi again with its own credentials.
    if (managed && linkChanged && networks[active]?.validated == true) return Handover(active, 1_500L)
    if (next != null && next != active && networks[next]?.validated == true) {
        // Retain a working path through Wi-Fi login and any managed exit proof.
        return Handover(next, 1_500L, needsProof = managed)
    }
    return if (linkChanged) Handover(active, 1_500L) else null
}
