package com.teapodstream.teapodstream

import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Handler
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

private fun uplink(c: NetworkCapabilities?): Uplink? {
    if (c == null || !c.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) ||
        !c.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_RESTRICTED) ||
        !c.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN) ||
        c.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) return null
    return Uplink(c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI),
        c.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED),
        c.hasCapability(NetworkCapabilities.NET_CAPABILITY_CAPTIVE_PORTAL))
}

internal class PhysicalNetworks(
    private val cm: ConnectivityManager,
    private val handler: Handler,
    private val active: Network?,
    initialLink: LinkProperties?,
    private val verify: ((Network) -> Boolean)?,
    private val changed: (Network?) -> Unit,
) : ConnectivityManager.NetworkCallback() {
    companion object {
        private fun available(cm: ConnectivityManager) = cm.allNetworks.mapNotNull { n ->
            uplink(cm.getNetworkCapabilities(n))?.let { n to it }
        }.toMap()

        // Never pin a stale preference over a usable validated alternative.
        fun snapshot(cm: ConnectivityManager, preferred: Network? = null): Network? =
            chooseUplink(available(cm), preferred ?: cm.activeNetwork)

        // DNS refreshes and link property ordering don't invalidate pinned sockets.
        private fun signature(properties: LinkProperties?) = properties?.let {
            Triple(it.interfaceName, it.linkAddresses.map { a -> a.address }.toSet(),
                it.routes.filter { r -> r.isDefaultRoute }.map { r -> r.toString() }.toSet())
        }
    }

    private val caps = linkedMapOf<Network, Uplink>()
    private val links = mutableMapOf<Network, LinkProperties>()
    private val worker = Executors.newSingleThreadExecutor()
    @Volatile private var closed = false
    private var activeLink = signature(initialLink)
    private var lost = false
    private var running = false
    private var pending: Handover<Network>? = null
    private var delayed: Runnable? = null
    private var cellularRequest: ConnectivityManager.NetworkCallback? = null

    fun start() {
        val initialCaps = active?.let(cm::getNetworkCapabilities)
        // Keep LTE available through Wi-Fi login and the managed-exit check.
        if (verify != null && initialCaps?.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) == true) {
            val request = NetworkRequest.Builder().addTransportType(NetworkCapabilities.TRANSPORT_CELLULAR)
                .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN).build()
            val callback = ConnectivityManager.NetworkCallback()
            try {
                cm.requestNetwork(request, callback, handler)
                cellularRequest = callback
            } catch (_: RuntimeException) {
                android.util.Log.w("TeapodVPN", "Android did not grant the mobile network request")
            }
        }
        cm.registerNetworkCallback(NetworkRequest.Builder().addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN).build(), this, handler)
        // Close the snapshot -> registration race, even when no onLost will arrive.
        handler.post { if (!closed) { refresh(); evaluate() } }
    }

    override fun onCapabilitiesChanged(network: Network, networkCapabilities: NetworkCapabilities) {
        if (closed) return
        val value = uplink(networkCapabilities)
        val old = if (value == null) caps.remove(network) else caps.put(network, value)
        if (old != value) {
            if (network == active && value == null) lost = true
            if (network == pending?.target) cancelPending()
            evaluate()
        }
    }

    override fun onLinkPropertiesChanged(network: Network, linkProperties: LinkProperties) {
        if (closed) return
        updateLink(network, linkProperties)
        evaluate()
    }

    private fun updateLink(network: Network, link: LinkProperties) {
        val previous = signature(links.put(network, link))
        val current = signature(link)
        if (network == active && activeLink == null) activeLink = current
        if (network == pending?.target && previous != current) cancelPending()
    }

    override fun onLost(network: Network) {
        if (closed) return
        caps.remove(network)
        links.remove(network)
        if (network == active) lost = true
        if (network == pending?.target) cancelPending()
        evaluate()
    }

    // Only called from posted work, never synchronously inside an Android network callback.
    private fun refresh() {
        val now = available(cm)
        if (active != null && active !in now) lost = true
        pending?.target?.let { if (now[it] != caps[it]) cancelPending() }
        caps.clear()
        caps.putAll(now)
        links.keys.retainAll(now.keys)
        for (network in now.keys) {
            val link = cm.getLinkProperties(network)
            if (link != null) updateLink(network, link)
            else {
                links.remove(network)
                if (pending?.target == network) cancelPending()
            }
        }
    }

    private fun cancelPending() {
        pending = null
        delayed?.let { handler.removeCallbacks(it) }
        delayed = null
    }

    private fun decision(): Handover<Network>? {
        val link = active?.let { signature(links[it]) }
        val changed = lost || (activeLink != null && link != null && activeLink != link)
        return decideHandover(caps, active, changed, verify != null)
    }

    private fun evaluate() {
        if (closed) return
        val move = decision()
        if (move == pending) return
        cancelPending()
        if (move == null || (move.needsProof && (running || links[move.target] == null))) return
        pending = move
        schedule(move, move.delayMs)
    }

    private fun schedule(move: Handover<Network>, delay: Long) {
        delayed = Runnable {
            if (!stillCurrent(move)) return@Runnable
            val next = move.target
            if (next == null || !move.needsProof) {
                changed(next)
                return@Runnable
            }
            running = true
            try {
                worker.execute {
                    val good = try { verify?.invoke(next) == true } catch (_: Exception) { false }
                    handler.post {
                        running = false
                        if (stillCurrent(move)) {
                            if (good) changed(next) else schedule(move, 12_000L)
                        }
                    }
                }
            } catch (_: RejectedExecutionException) { running = false }
        }.also { handler.postDelayed(it, delay) }
    }

    private fun stillCurrent(move: Handover<Network>): Boolean {
        if (closed) return false
        refresh()
        // Object identity also rejects an old proof after a candidate disappeared and returned.
        if (pending === move && decision() == move) return true
        evaluate()
        return false
    }

    fun close() {
        closed = true
        handler.post { cancelPending() }
        try { cm.unregisterNetworkCallback(this) } catch (_: IllegalArgumentException) {}
        cellularRequest?.let {
            try { cm.unregisterNetworkCallback(it) } catch (_: IllegalArgumentException) {}
            cellularRequest = null
        }
        worker.shutdownNow()
    }
}
