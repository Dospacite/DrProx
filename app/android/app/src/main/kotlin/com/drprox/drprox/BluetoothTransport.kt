package com.drprox.drprox

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothSocket
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

@SuppressLint("MissingPermission")
class BluetoothTransport internal constructor(
    private val socket: BluetoothSocket,
    override val describe: String,
) : Pm3Transport {
    override val input: InputStream get() = socket.inputStream
    override val output: OutputStream get() = socket.outputStream

    override fun close() {
        runCatching { socket.close() }
    }

    companion object {
        val SPP: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    }
}

/** A cancellable RFCOMM dial, owned by one logical connection session. */
@SuppressLint("MissingPermission")
class BluetoothConnectAttempt(
    private val adapter: BluetoothAdapter,
    private val address: String,
) {
    companion object {
        private val timer = Executors.newSingleThreadScheduledExecutor { runnable ->
            Thread(runnable, "pm3-rfcomm-timeout").apply { isDaemon = true }
        }
    }

    private val cancelled = AtomicBoolean(false)
    private val timedOut = AtomicBoolean(false)

    @Volatile
    private var activeSocket: BluetoothSocket? = null

    fun cancel() {
        cancelled.set(true)
        runCatching { activeSocket?.close() }
    }

    fun connect(timeoutSeconds: Long = 18): BluetoothTransport {
        if (adapter.isDiscovering) adapter.cancelDiscovery()
        val device = adapter.getRemoteDevice(address)
        val timeout: ScheduledFuture<*> = timer.schedule({
            timedOut.set(true)
            cancel()
        }, timeoutSeconds, TimeUnit.SECONDS)
        val failures = mutableListOf<String>()

        try {
            val candidates = listOf<Pair<String, () -> BluetoothSocket>>(
                "RFCOMM channel 1" to { directChannelOne(device) },
                "insecure SPP" to { device.createInsecureRfcommSocketToServiceRecord(BluetoothTransport.SPP) },
                "secure SPP" to { device.createRfcommSocketToServiceRecord(BluetoothTransport.SPP) },
            )
            for ((label, createSocket) in candidates) {
                if (cancelled.get()) break
                val socket = try {
                    createSocket()
                } catch (error: Exception) {
                    failures += "$label setup failed: ${error.message ?: error.javaClass.simpleName}"
                    continue
                }
                activeSocket = socket
                try {
                    socket.connect()
                    if (cancelled.get()) {
                        socket.close()
                        break
                    }
                    activeSocket = null
                    val name = device.name ?: address
                    return BluetoothTransport(socket, "Bluetooth · $name · $label")
                } catch (error: Exception) {
                    failures += "$label failed: ${error.message ?: error.javaClass.simpleName}"
                    runCatching { socket.close() }
                    activeSocket = null
                }
            }
        } finally {
            timeout.cancel(false)
        }

        when {
            timedOut.get() -> throw IOException("Bluetooth connection timed out")
            cancelled.get() -> throw IOException("Bluetooth connection cancelled")
            else -> throw IOException(failures.joinToString("; ").ifEmpty { "Bluetooth connection failed" })
        }
    }

    /**
     * Some HC-05/HC-06 firmware advertises SPP but returns no SDP channel.
     * Channel 1 is its fixed serial channel. Reflection is best-effort and is
     * attempted only after both public Android APIs fail.
     */
    private fun directChannelOne(device: BluetoothDevice): BluetoothSocket {
        val method = device.javaClass.getMethod("createRfcommSocket", Int::class.javaPrimitiveType)
        return method.invoke(device, 1) as BluetoothSocket
    }
}
