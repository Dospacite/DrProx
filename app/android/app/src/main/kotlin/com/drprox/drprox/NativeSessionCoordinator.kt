package com.drprox.drprox

import android.bluetooth.BluetoothAdapter
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

data class NativeConnection(
    val sessionId: Long,
    val port: Int,
    val describe: String,
)

interface NativeConnectCallback {
    fun success(connection: NativeConnection)
    fun error(code: String, message: String)
}

/** Serialises socket dialing and owns the only native session. */
class NativeSessionCoordinator(
    private val adapter: BluetoothAdapter,
    private val onFlow: (sessionId: Long, up: Long, down: Long) -> Unit,
    private val onClosed: (sessionId: Long, reason: String?) -> Unit,
) {
    private data class Pending(
        val id: Long,
        val attempt: BluetoothConnectAttempt,
        val callback: NativeConnectCallback,
        val completed: AtomicBoolean = AtomicBoolean(false),
    ) {
        fun success(connection: NativeConnection) {
            if (completed.compareAndSet(false, true)) callback.success(connection)
        }

        fun error(code: String, message: String) {
            if (completed.compareAndSet(false, true)) callback.error(code, message)
        }
    }

    private data class Current(val id: Long, val bridge: LoopbackBridge)

    private val lock = Any()
    private val executor = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "pm3-native-session").apply { isDaemon = true }
    }
    private var pending: Pending? = null
    private var current: Current? = null
    private var disposed = false

    fun connect(sessionId: Long, address: String, callback: NativeConnectCallback) {
        val next = Pending(sessionId, BluetoothConnectAttempt(adapter, address), callback)
        val previousPending: Pending?
        val previousCurrent: Current?
        synchronized(lock) {
            if (disposed) {
                callback.error("disposed", "Bluetooth coordinator is disposed")
                return
            }
            previousPending = pending
            previousCurrent = current
            pending = next
            current = null
        }
        previousPending?.attempt?.cancel()
        previousPending?.error("connect_cancelled", "Replaced by a newer connection")
        previousCurrent?.bridge?.close()

        executor.execute {
            try {
                val transport = next.attempt.connect()
                val bridge = LoopbackBridge(
                    transport = transport,
                    onFlow = { up, down -> onFlow(sessionId, up, down) },
                    onClosed = { reason -> bridgeClosed(sessionId, reason) },
                )
                val accepted = synchronized(lock) {
                    if (!disposed && pending === next) {
                        pending = null
                        current = Current(sessionId, bridge)
                        true
                    } else {
                        false
                    }
                }
                if (!accepted) {
                    bridge.close()
                    next.error("connect_cancelled", "Connection is no longer current")
                    return@execute
                }
                bridge.start()
                next.success(NativeConnection(sessionId, bridge.port, transport.describe))
            } catch (error: Exception) {
                synchronized(lock) {
                    if (pending === next) pending = null
                }
                next.error("connect_failed", error.message ?: error.toString())
            }
        }
    }

    fun disconnect(sessionId: Long) {
        val pendingToClose: Pending?
        val currentToClose: Current?
        synchronized(lock) {
            pendingToClose = pending?.takeIf { it.id == sessionId }
            currentToClose = current?.takeIf { it.id == sessionId }
            if (pendingToClose != null) pending = null
            if (currentToClose != null) current = null
        }
        pendingToClose?.attempt?.cancel()
        pendingToClose?.error("connect_cancelled", "Connection cancelled")
        currentToClose?.bridge?.close()
    }

    private fun bridgeClosed(sessionId: Long, reason: String?) {
        val shouldEmit = synchronized(lock) {
            if (current?.id == sessionId) {
                current = null
                true
            } else {
                false
            }
        }
        if (shouldEmit) onClosed(sessionId, reason)
    }

    fun dispose() {
        val pendingToClose: Pending?
        val currentToClose: Current?
        synchronized(lock) {
            if (disposed) return
            disposed = true
            pendingToClose = pending
            currentToClose = current
            pending = null
            current = null
        }
        pendingToClose?.attempt?.cancel()
        pendingToClose?.error("disposed", "Bluetooth coordinator was disposed")
        currentToClose?.bridge?.close()
        executor.shutdownNow()
    }
}
