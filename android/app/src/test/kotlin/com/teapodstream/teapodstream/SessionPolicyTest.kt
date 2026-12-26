package com.teapodstream.teapodstream

import org.junit.Assert.*
import org.junit.Test
import java.net.Socket
import java.net.ServerSocket
import java.net.InetAddress
import java.util.concurrent.CompletableFuture
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

class SessionPolicyTest {
    @Test fun emptyOnlyCannotBecomeGlobalVpn() {
        for (packages in listOf(emptyList(), listOf("missing"), listOf("self"))) {
            try {
                AllowedApplications.resolve(packages, 10) { if (it == "self") 10 else null }
                fail("Empty policy accepted")
            } catch (e: ConnectionFailure) { assertEquals("EMPTY_ALLOWED_APPS", e.code) }
        }
        assertEquals(mapOf("installed" to 20), AllowedApplications.resolve(listOf("self", "missing", "installed"), 10) {
            when (it) { "self" -> 10; "installed" -> 20; else -> null }
        })
    }

    @Test fun timedOutStopFreesQueueButBlocksStartsUntilItEnds() {
        val coordinator = SessionCoordinator()
        val releaseStop = CountDownLatch(1)
        val finished = CountDownLatch(1)
        coordinator.execute {
            assertFalse(coordinator.stopRuntime(20, { finished.countDown() }) { releaseStop.await() })
        }.get(1, TimeUnit.SECONDS) // a stuck stop no longer holds the session queue
        assertTrue(coordinator.stopPending)
        assertTrue(coordinator.runtimeBlocked)
        coordinator.execute {}.get(1, TimeUnit.SECONDS) // disconnect/validate still run
        assertFalse("no second call into a busy core",
            coordinator.stopRuntime(1000, {}) { fail("stop ran concurrently") })
        releaseStop.countDown()
        assertTrue(finished.await(1, TimeUnit.SECONDS))
        assertFalse(coordinator.stopPending)
        assertFalse(coordinator.runtimeBlocked)
    }

    @Test fun promptStopNeedsNoRecovery() {
        val coordinator = SessionCoordinator()
        val recovered = AtomicInteger(0)
        assertTrue(coordinator.stopRuntime(1000, { recovered.incrementAndGet() }) {})
        coordinator.execute {}.get(1, TimeUnit.SECONDS)
        assertEquals(0, recovered.get())
        assertFalse(coordinator.runtimeBlocked)
    }

    @Test fun failedStopKeepsRuntimeBlocked() {
        val coordinator = SessionCoordinator()
        assertFalse(coordinator.stopRuntime(1000, {}) { throw IllegalStateException("core") })
        assertFalse(coordinator.stopPending)
        assertTrue(coordinator.runtimeBlocked)
    }

    @Test fun simultaneousReconnectsAreCoalescedAndOldCallbacksInvalidated() {
        val c = SessionCoordinator()
        val id = c.invalidate()
        val entered = CountDownLatch(1)
        val release = CountDownLatch(1)
        val count = AtomicInteger(0)
        c.reconnect(id) { count.incrementAndGet(); entered.countDown(); release.await() }
        assertTrue(entered.await(1, TimeUnit.SECONDS))
        repeat(20) { c.reconnect(id) { count.incrementAndGet() } }
        c.invalidate()
        assertFalse(c.isCurrent(id))
        release.countDown()
        c.execute {}.get(1, TimeUnit.SECONDS)
        assertEquals(1, count.get())
    }

    @Test fun manualStopWinsWhileReconnectIsPreparingToRestart() {
        val c = SessionCoordinator()
        val owner = c.invalidate()
        val entered = CountDownLatch(1)
        val resume = CountDownLatch(1)
        val attempted = CompletableFuture<Long?>()
        c.reconnect(owner) {
            entered.countDown()
            resume.await()
            attempted.complete(c.advanceIfCurrent(owner))
        }
        val stopped = try {
            assertTrue(entered.await(2, TimeUnit.SECONDS))
            c.invalidate()
        } finally {
            resume.countDown()
        }
        assertNull(attempted.get(2, TimeUnit.SECONDS))
        assertTrue(c.isCurrent(stopped))
    }

    @Test fun newGenerationReconnectSurvivesAnOlderQueuedRequestAndStillCoalesces() {
        val c = SessionCoordinator()
        val first = c.invalidate()
        val unblockQueue = CountDownLatch(1)
        val entered = CountDownLatch(1)
        val release = CountDownLatch(1)
        val calls = mutableListOf<Long>()
        c.execute { unblockQueue.await() }
        val second = try {
            c.reconnect(first) { calls.add(first) }
            val next = requireNotNull(c.advanceIfCurrent(first))
            assertEquals(first + 1, next)
            assertNull(c.advanceIfCurrent(first))
            c.reconnect(next) {
                calls.add(next)
                entered.countDown()
                release.await()
            }
            c.reconnect(next) { calls.add(next) }
            next
        } finally {
            unblockQueue.countDown()
        }
        try {
            assertTrue(entered.await(2, TimeUnit.SECONDS))
            // The first request's finally block must not have cleared the second.
            c.reconnect(first) { calls.add(first) }
            c.reconnect(second) { calls.add(second) }
        } finally {
            release.countDown()
        }
        c.execute {}.get(2, TimeUnit.SECONDS)
        assertEquals(listOf(second), calls)
        c.reconnect(second) { calls.add(second) }
        c.execute {}.get(2, TimeUnit.SECONDS)
        assertEquals(listOf(second, second), calls)
    }

    @Test fun deeplinksSurviveLateListenerUntilAcknowledgement() {
        val links = PendingDeeplinks()
        links.enqueue("1", "teapod://import/a")
        links.enqueue("2", "teapod://import/b")
        assertEquals(listOf("1", "2"), links.snapshot().map { it["eventId"] })
        assertEquals(2, links.snapshot().size)
        links.acknowledge("1")
        links.enqueue("1", "teapod://import/a")
        assertEquals(listOf("2"), links.snapshot().map { it["eventId"] })
    }

    @Test fun prefixLookupExceptionRejectsClient() {
        val proxy = PrefixTcpProxy("127.0.0.1", 1, byteArrayOf(1)) { throw SecurityException() }
        proxy.start()
        try {
            Socket("127.0.0.1", proxy.localPort).use { it.soTimeout = 1000; assertEquals(-1, it.getInputStream().read()) }
        } finally { proxy.stop() }
    }

    @Test fun policyPreflightRejectsEmptyOnlyAndPrefixWithoutTun() {
        for ((mode, proxyOnly, prefix, expected) in listOf(
            listOf("onlySelected", false, null, "EMPTY_ALLOWED_APPS"),
            listOf("allExcept", true, "01", "PREFIX_REQUIRES_TUN"),
            listOf("unsupported", false, null, "INVALID_VPN_MODE"))) {
            try {
                AllowedApplications.validatePolicy(mode as String, proxyOnly as Boolean, prefix as String?, emptyList(), 10) { null }
                fail("Invalid policy passed preflight")
            } catch (e: ConnectionFailure) { assertEquals(expected, e.code) }
        }
    }

    @Test fun prefixPreservesHalfClosedUploadUntilResponseCompletes() {
        ServerSocket(0, 1, InetAddress.getLoopbackAddress()).use { upstream ->
            val received = CompletableFuture.supplyAsync {
                upstream.accept().use { socket ->
                    socket.soTimeout = 2000
                    val bytes = socket.getInputStream().readBytes()
                    socket.getOutputStream().write("response".toByteArray())
                    socket.shutdownOutput()
                    bytes
                }
            }
            val proxy = PrefixTcpProxy("127.0.0.1", upstream.localPort, byteArrayOf(1, 2)) { true }
            proxy.start()
            try {
                Socket("127.0.0.1", proxy.localPort).use { client ->
                    client.soTimeout = 2000
                    client.getOutputStream().write("request".toByteArray())
                    client.shutdownOutput()
                    assertEquals("response", String(client.getInputStream().readBytes()))
                }
                assertArrayEquals(byteArrayOf(1, 2) + "request".toByteArray(), received.get(2, TimeUnit.SECONDS))
            } finally { proxy.stop() }
        }
    }

    @Test fun prefixServesFarMoreThanThirtyTwoConcurrentClients() {
        ServerSocket(0, 200, InetAddress.getLoopbackAddress()).use { upstream ->
            val held = java.util.Collections.synchronizedList(mutableListOf<Socket>())
            Thread { try { while (true) held.add(upstream.accept()) } catch (_: Exception) {} }
                .apply { isDaemon = true; start() }
            val proxy = PrefixTcpProxy("127.0.0.1", upstream.localPort, byteArrayOf(1)) { true }
            proxy.start()
            val clients = List(100) { Socket("127.0.0.1", proxy.localPort).apply { getOutputStream().write(1) } }
            try {
                val deadline = System.currentTimeMillis() + 5000
                while (held.size < 100 && System.currentTimeMillis() < deadline) Thread.sleep(20)
                assertEquals("every long-lived client reaches the server", 100, held.size)
            } finally {
                clients.forEach { it.close() }
                proxy.stop()
                synchronized(held) { held.forEach { it.close() } }
            }
        }
    }

    @Test fun prefixStopClosesIdleClientsAcrossOneHundredSessions() {
        repeat(100) {
            val accepted = CountDownLatch(1)
            val proxy = PrefixTcpProxy("127.0.0.1", 1, byteArrayOf(1)) { accepted.countDown(); true }
            proxy.start()
            Socket("127.0.0.1", proxy.localPort).use {
                assertTrue(accepted.await(1, TimeUnit.SECONDS))
                proxy.stop()
                it.soTimeout = 1000
                assertEquals(-1, it.getInputStream().read())
            }
        }
        assertFalse(Thread.getAllStackTraces().keys.any { it.isAlive && it.name.startsWith("prefix-") })
    }
}
