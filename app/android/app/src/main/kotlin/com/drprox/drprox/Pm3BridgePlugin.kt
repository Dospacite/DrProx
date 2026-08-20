package com.drprox.drprox

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/** Android boundary for permission, discovery, bonding, and one native session. */
@SuppressLint("MissingPermission")
class Pm3BridgePlugin(
    private val activity: Activity,
    messenger: io.flutter.plugin.common.BinaryMessenger,
) {
    companion object {
        const val METHOD_CHANNEL = "drprox/bridge"
        const val EVENT_CHANNEL = "drprox/bridge/events"
        private const val PERMISSION_REQUEST = 0x9C31
        private const val PAIR_TIMEOUT_MS = 30_000L
    }

    private data class PendingPair(
        val id: Long,
        val address: String,
        val result: MethodChannel.Result,
        val timeout: Runnable,
    )

    private val main = Handler(Looper.getMainLooper())
    private val manager = activity.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager
    private val adapter: BluetoothAdapter? get() = manager.adapter
    private val coordinator = adapter?.let { bluetoothAdapter ->
        NativeSessionCoordinator(
            adapter = bluetoothAdapter,
            onFlow = { sessionId, up, down -> emitFlow(sessionId, up, down) },
            onClosed = { sessionId, reason ->
                emitOnMain(
                    "linkClosed",
                    mapOf("sessionId" to sessionId, "reason" to reason),
                )
            },
        )
    }

    private var events: EventChannel.EventSink? = null
    private var activeScanId: Long? = null
    private var pendingPair: PendingPair? = null
    private val pendingPermissions = mutableListOf<MethodChannel.Result>()
    private var lastFlowSession: Long? = null
    private var lastFlowEmit = 0L
    private var disposed = false

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                BluetoothDevice.ACTION_FOUND -> {
                    val scanId = activeScanId ?: return
                    val device: BluetoothDevice = intent.deviceExtra() ?: return
                    val rssi = intent.getShortExtra(BluetoothDevice.EXTRA_RSSI, Short.MIN_VALUE)
                    emit(
                        "found",
                        mapOf("scanId" to scanId, "device" to device.toMap(rssi.toInt())),
                    )
                }
                BluetoothAdapter.ACTION_DISCOVERY_FINISHED -> {
                    val scanId = activeScanId ?: return
                    activeScanId = null
                    emit("scanFinished", mapOf("scanId" to scanId))
                }
                BluetoothDevice.ACTION_BOND_STATE_CHANGED -> {
                    val device: BluetoothDevice = intent.deviceExtra() ?: return
                    emit("bondChanged", mapOf("device" to device.toMap(null)))
                    completePairFrom(device)
                }
                BluetoothAdapter.ACTION_STATE_CHANGED -> {
                    emit("adapterChanged", adapterState())
                }
            }
        }
    }

    init {
        MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler { call, result ->
            try {
                onMethod(call.method, call.arguments, result)
            } catch (error: Exception) {
                result.error("bridge_error", error.message ?: error.toString(), null)
            }
        }
        EventChannel(messenger, EVENT_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(args: Any?, sink: EventChannel.EventSink?) {
                    events = sink
                }

                override fun onCancel(args: Any?) {
                    events = null
                }
            },
        )
        activity.registerReceiver(
            receiver,
            IntentFilter().apply {
                addAction(BluetoothDevice.ACTION_FOUND)
                addAction(BluetoothDevice.ACTION_BOND_STATE_CHANGED)
                addAction(BluetoothAdapter.ACTION_DISCOVERY_FINISHED)
                addAction(BluetoothAdapter.ACTION_STATE_CHANGED)
            },
        )
    }

    private fun onMethod(method: String, args: Any?, result: MethodChannel.Result) {
        if (disposed) return result.error("disposed", "Bluetooth bridge is disposed", null)
        val map = args as? Map<*, *> ?: emptyMap<String, Any>()
        when (method) {
            "adapterState" -> result.success(adapterState())
            "requestPermissions" -> requestPermissions(result)
            "bondedDevices" -> result.success(bondedDevices())
            "startScan" -> startScan(requiredLong(map, "scanId"), result)
            "stopScan" -> stopScan(requiredLong(map, "scanId"), result)
            "pair" -> pair(
                requiredLong(map, "pairingId"),
                requiredString(map, "address"),
                result,
            )
            "connect" -> connect(
                requiredLong(map, "sessionId"),
                requiredString(map, "address"),
                result,
            )
            "disconnect" -> {
                coordinator?.disconnect(requiredLong(map, "sessionId"))
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** Permission must be checked before adapter.isEnabled on Android 12+. */
    private fun adapterState(): Map<String, Any> {
        val availability = when {
            adapter == null -> "unsupported"
            !hasPermissions() -> "permissionRequired"
            adapter?.isEnabled != true -> "radioOff"
            else -> "ready"
        }
        return mapOf("availability" to availability)
    }

    private fun requiredPermissions(): Array<String> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            arrayOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT)
        } else {
            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
        }

    private fun hasPermissions(): Boolean = requiredPermissions().all {
        ActivityCompat.checkSelfPermission(activity, it) == PackageManager.PERMISSION_GRANTED
    }

    private fun requestPermissions(result: MethodChannel.Result) {
        if (hasPermissions()) return result.success(true)
        pendingPermissions += result
        if (pendingPermissions.size == 1) {
            ActivityCompat.requestPermissions(activity, requiredPermissions(), PERMISSION_REQUEST)
        }
    }

    fun onRequestPermissionsResult(requestCode: Int, grants: IntArray): Boolean {
        if (requestCode != PERMISSION_REQUEST) return false
        val granted = grants.isNotEmpty() && grants.all { it == PackageManager.PERMISSION_GRANTED }
        val results = pendingPermissions.toList()
        pendingPermissions.clear()
        results.forEach { it.success(granted) }
        emit("adapterChanged", adapterState())
        return true
    }

    private fun bondedDevices(): List<Map<String, Any?>> {
        if (!hasPermissions()) return emptyList()
        return adapter?.bondedDevices.orEmpty().map { it.toMap(null) }
    }

    private fun startScan(scanId: Long, result: MethodChannel.Result) {
        val bluetoothAdapter = adapter
            ?: return result.error("no_adapter", "Bluetooth is unavailable", null)
        if (!hasPermissions()) {
            return result.error("permission_required", "Bluetooth permission is required", null)
        }
        if (!bluetoothAdapter.isEnabled) {
            return result.error("radio_off", "Bluetooth is off", null)
        }
        if (bluetoothAdapter.isDiscovering) bluetoothAdapter.cancelDiscovery()
        activeScanId = scanId
        if (bluetoothAdapter.startDiscovery()) {
            result.success(true)
        } else {
            activeScanId = null
            result.error("scan_failed", "Android could not start Bluetooth discovery", null)
        }
    }

    private fun stopScan(scanId: Long, result: MethodChannel.Result) {
        if (activeScanId == scanId) {
            if (hasPermissions()) adapter?.cancelDiscovery()
            activeScanId = null
        }
        result.success(null)
    }

    private fun pair(pairingId: Long, address: String, result: MethodChannel.Result) {
        val bluetoothAdapter = adapter
            ?: return result.error("no_adapter", "Bluetooth is unavailable", null)
        if (!hasPermissions()) {
            return result.error("permission_required", "Bluetooth permission is required", null)
        }
        if (bluetoothAdapter.isDiscovering) bluetoothAdapter.cancelDiscovery()
        val device = bluetoothAdapter.getRemoteDevice(address)
        if (device.bondState == BluetoothDevice.BOND_BONDED) {
            return result.success(device.toMap(null))
        }

        pendingPair?.let { previous ->
            main.removeCallbacks(previous.timeout)
            previous.result.error("pair_cancelled", "Replaced by another pairing request", null)
        }
        val timeout = Runnable {
            val pending = pendingPair
            if (pending?.id == pairingId) {
                pendingPair = null
                pending.result.error("pair_timeout", "Pairing did not finish within 30 seconds", null)
            }
        }
        pendingPair = PendingPair(pairingId, address, result, timeout)
        main.postDelayed(timeout, PAIR_TIMEOUT_MS)

        if (device.bondState != BluetoothDevice.BOND_BONDING && !device.createBond()) {
            main.removeCallbacks(timeout)
            pendingPair = null
            result.error("pair_failed", "Android rejected the pairing request", null)
        }
    }

    private fun completePairFrom(device: BluetoothDevice) {
        val pending = pendingPair ?: return
        if (pending.address != device.address) return
        when (device.bondState) {
            BluetoothDevice.BOND_BONDED -> {
                main.removeCallbacks(pending.timeout)
                pendingPair = null
                pending.result.success(device.toMap(null))
            }
            BluetoothDevice.BOND_NONE -> {
                main.removeCallbacks(pending.timeout)
                pendingPair = null
                pending.result.error("pair_failed", "Android could not pair with the device", null)
            }
        }
    }

    private fun connect(sessionId: Long, address: String, result: MethodChannel.Result) {
        val bluetoothAdapter = adapter
            ?: return result.error("no_adapter", "Bluetooth is unavailable", null)
        if (!hasPermissions()) {
            return result.error("permission_required", "Bluetooth permission is required", null)
        }
        if (!bluetoothAdapter.isEnabled) {
            return result.error("radio_off", "Bluetooth is off", null)
        }
        val device = bluetoothAdapter.getRemoteDevice(address)
        if (device.bondState != BluetoothDevice.BOND_BONDED) {
            return result.error("not_paired", "Pair with the device before connecting", null)
        }
        if (bluetoothAdapter.isDiscovering) bluetoothAdapter.cancelDiscovery()
        val native = coordinator
            ?: return result.error("no_adapter", "Bluetooth is unavailable", null)
        native.connect(
            sessionId,
            address,
            object : NativeConnectCallback {
                override fun success(connection: NativeConnection) {
                    main.post {
                        result.success(
                            mapOf(
                                "sessionId" to connection.sessionId,
                                "port" to connection.port,
                                "describe" to connection.describe,
                            ),
                        )
                    }
                }

                override fun error(code: String, message: String) {
                    main.post { result.error(code, message, null) }
                }
            },
        )
    }

    private fun emitFlow(sessionId: Long, up: Long, down: Long) {
        val now = System.currentTimeMillis()
        if (lastFlowSession == sessionId && now - lastFlowEmit < 200) return
        lastFlowSession = sessionId
        lastFlowEmit = now
        emitOnMain(
            "flow",
            mapOf("sessionId" to sessionId, "up" to up, "down" to down),
        )
    }

    private fun emitOnMain(type: String, data: Any?) {
        main.post { emit(type, data) }
    }

    private fun emit(type: String, data: Any?) {
        if (!disposed) events?.success(mapOf("type" to type, "data" to data))
    }

    fun dispose() {
        if (disposed) return
        disposed = true
        runCatching { activity.unregisterReceiver(receiver) }
        if (hasPermissions()) adapter?.cancelDiscovery()
        activeScanId = null
        pendingPair?.let { pending ->
            main.removeCallbacks(pending.timeout)
            pending.result.error("disposed", "Activity was destroyed", null)
        }
        pendingPair = null
        pendingPermissions.forEach {
            it.error("disposed", "Activity was destroyed during permission request", null)
        }
        pendingPermissions.clear()
        coordinator?.dispose()
        events = null
    }

    private fun requiredLong(map: Map<*, *>, key: String): Long =
        (map[key] as? Number)?.toLong()
            ?: throw IllegalArgumentException("Missing $key")

    private fun requiredString(map: Map<*, *>, key: String): String =
        map[key] as? String ?: throw IllegalArgumentException("Missing $key")
}

private fun Intent.deviceExtra(): BluetoothDevice? =
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
    } else {
        @Suppress("DEPRECATION")
        getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
    }

@SuppressLint("MissingPermission")
private fun BluetoothDevice.toMap(rssi: Int?): Map<String, Any?> = mapOf(
    "address" to address,
    "name" to (name ?: ""),
    "bonded" to (bondState == BluetoothDevice.BOND_BONDED),
    "bonding" to (bondState == BluetoothDevice.BOND_BONDING),
    "rssi" to rssi,
)
