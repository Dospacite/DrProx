package com.drprox.drprox

import java.io.Closeable
import java.io.InputStream
import java.io.OutputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import kotlin.concurrent.thread

interface Pm3Transport : Closeable {
    val input: InputStream
    val output: OutputStream
    val describe: String
}

/**
 * A one-client loopback bridge for one disposable session.
 *
 * The previous bridge tried to outlive its TCP client, but one pump could stay
 * blocked on RFCOMM forever after the other saw TCP EOF. Treating transport,
 * bridge, and client as one lifetime makes either EOF close the whole session.
 */
class LoopbackBridge(
    private val transport: Pm3Transport,
    private val onFlow: (up: Long, down: Long) -> Unit,
    private val onClosed: (reason: String?) -> Unit,
) {
    private val server = ServerSocket(0, 1, InetAddress.getByName("127.0.0.1"))
    private val running = AtomicBoolean(true)
    private val bytesUp = AtomicLong(0)
    private val bytesDown = AtomicLong(0)

    @Volatile
    private var client: Socket? = null

    val port: Int get() = server.localPort

    fun start() {
        thread(name = "pm3-bridge-accept", isDaemon = true) {
            val accepted = try {
                server.accept()
            } catch (error: Exception) {
                if (running.get()) fail("loopback accept failed: ${error.message}")
                return@thread
            }
            if (!running.get()) {
                runCatching { accepted.close() }
                return@thread
            }
            client = accepted.apply { tcpNoDelay = true }
            thread(name = "pm3-bridge-up", isDaemon = true) {
                pump(
                    accepted.getInputStream(),
                    transport.output,
                    bytesUp,
                    "client link closed",
                )
            }
            thread(name = "pm3-bridge-down", isDaemon = true) {
                pump(
                    transport.input,
                    accepted.getOutputStream(),
                    bytesDown,
                    "device link closed",
                )
            }
        }
    }

    private fun pump(
        from: InputStream,
        to: OutputStream,
        counter: AtomicLong,
        eofReason: String,
    ) {
        val buffer = ByteArray(4096)
        try {
            while (running.get()) {
                val count = from.read(buffer)
                if (count < 0) {
                    fail(eofReason)
                    return
                }
                if (count == 0) continue
                to.write(buffer, 0, count)
                to.flush()
                counter.addAndGet(count.toLong())
                onFlow(bytesUp.get(), bytesDown.get())
            }
        } catch (error: Exception) {
            if (running.get()) fail("$eofReason: ${error.message}")
        }
    }

    private fun fail(reason: String) = finish(reason)

    fun close() = finish(null)

    private fun finish(reason: String?) {
        if (!running.compareAndSet(true, false)) return
        runCatching { server.close() }
        runCatching { client?.close() }
        runCatching { transport.close() }
        onClosed(reason)
    }
}
