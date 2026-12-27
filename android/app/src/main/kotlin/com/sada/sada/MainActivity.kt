package com.sada.sada

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattServer
import android.bluetooth.BluetoothGattServerCallback
import android.bluetooth.BluetoothGattService
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.BluetoothLeAdvertiser
import android.bluetooth.le.BluetoothLeScanner
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanSettings
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.ParcelUuid
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.ArrayDeque
import java.util.UUID

class MainActivity : FlutterActivity() {
    companion object {
        private const val METHOD_CHANNEL = "sada/ble/methods"
        private const val EVENT_CHANNEL = "sada/ble/events"
        private const val REQUEST_BLE_PERMISSIONS = 7301
        private val SERVICE_UUID: UUID = UUID.fromString("7b7e0001-6f4a-4c2d-9a11-534144410001")
        private val FRAME_UUID: UUID = UUID.fromString("7b7e0002-6f4a-4c2d-9a11-534144410001")
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var eventSink: EventChannel.EventSink? = null
    private var pendingStartResult: MethodChannel.Result? = null
    private var bluetoothManager: BluetoothManager? = null
    private var bluetoothAdapter: BluetoothAdapter? = null
    private var gattServer: BluetoothGattServer? = null
    private var scanner: BluetoothLeScanner? = null
    private var advertiser: BluetoothLeAdvertiser? = null
    private val connectedGatts = mutableMapOf<String, BluetoothGatt>()
    private val writableCharacteristics = mutableMapOf<String, BluetoothGattCharacteristic>()
    private val writeQueues = mutableMapOf<String, ArrayDeque<PendingWrite>>()
    private var scanning = false
    private var advertising = false

    private class BroadcastBatch(
        private var remaining: Int,
        private val result: MethodChannel.Result
    ) {
        private var completed = false

        @Synchronized
        fun finishOne(success: Boolean, reason: String? = null) {
            if (completed) return
            if (!success) {
                completed = true
                result.error("ble_write_failed", reason ?: "A BLE packet write failed", null)
                return
            }
            remaining -= 1
            if (remaining == 0) {
                completed = true
                result.success(null)
            }
        }
    }

    private data class PendingWrite(val bytes: ByteArray, val batch: BroadcastBatch)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> startWithPermissions(result)
                    "broadcast" -> broadcast(call.argument<List<List<Int>>>("packets"), result)
                    "stop" -> {
                        stopBle()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })
    }

    private fun requiredPermissions(): Array<String> {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            arrayOf(
                Manifest.permission.BLUETOOTH_SCAN,
                Manifest.permission.BLUETOOTH_CONNECT,
                Manifest.permission.BLUETOOTH_ADVERTISE
            )
        } else {
            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
        }
    }

    private fun hasBlePermissions(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        return requiredPermissions().all { checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }
    }

    private fun startWithPermissions(result: MethodChannel.Result) {
        if (!hasBlePermissions()) {
            if (pendingStartResult != null) {
                result.error("permission_request_pending", "Bluetooth permission request is already pending", null)
                return
            }
            pendingStartResult = result
            requestPermissions(requiredPermissions(), REQUEST_BLE_PERMISSIONS)
            return
        }
        if (scanning) {
            result.success(mapOf("maxPacketSize" to 20))
            return
        }
        if (pendingStartResult != null) {
            result.error("ble_start_pending", "Nearby Bluetooth is still starting", null)
            return
        }
        pendingStartResult = result
        try {
            startBle()
        } catch (error: Exception) {
            pendingStartResult = null
            stopBle()
            result.error("ble_start_failed", error.message, null)
        }
    }

    @Deprecated("Deprecated in Android")
    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_BLE_PERMISSIONS) return
        val result = pendingStartResult ?: return
        if (!hasBlePermissions()) {
            pendingStartResult = null
            result.error("ble_permission_denied", "Sada needs nearby Bluetooth permissions to discover peers", null)
            return
        }
        try {
            startBle()
        } catch (error: Exception) {
            pendingStartResult = null
            stopBle()
            result.error("ble_start_failed", error.message, null)
        }
    }

    private fun startBle() {
        if (gattServer != null) return
        bluetoothManager = getSystemService(BLUETOOTH_SERVICE) as BluetoothManager
        bluetoothAdapter = bluetoothManager?.adapter
            ?: throw IllegalStateException("Bluetooth is unavailable on this device")
        val adapter = bluetoothAdapter!!
        if (!adapter.isEnabled) throw IllegalStateException("Turn on Bluetooth to use Sada nearby mode")

        gattServer = bluetoothManager!!.openGattServer(this, serverCallback)
            ?: throw IllegalStateException("Could not open the Bluetooth GATT server")
        val service = BluetoothGattService(SERVICE_UUID, BluetoothGattService.SERVICE_TYPE_PRIMARY)
        val frame = BluetoothGattCharacteristic(
            FRAME_UUID,
            BluetoothGattCharacteristic.PROPERTY_WRITE or BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE,
            BluetoothGattCharacteristic.PERMISSION_WRITE
        )
        service.addCharacteristic(frame)
        if (!gattServer!!.addService(service)) {
            throw IllegalStateException("Could not register the Sada BLE service")
        }

    }

    private fun startRadioDiscovery() {
        val adapter = bluetoothAdapter
            ?: throw IllegalStateException("Bluetooth adapter is unavailable")
        advertiser = adapter.bluetoothLeAdvertiser
            ?: throw IllegalStateException("BLE advertising is unavailable on this device")
        val settings = AdvertiseSettings.Builder()
            .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY)
            .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_MEDIUM)
            .setConnectable(true)
            .build()
        val data = AdvertiseData.Builder()
            .setIncludeDeviceName(false)
            .addServiceUuid(ParcelUuid(SERVICE_UUID))
            .build()
        advertiser!!.startAdvertising(settings, data, advertiseCallback)
        advertising = true
        scanner = adapter.bluetoothLeScanner
            ?: throw IllegalStateException("BLE scanning is unavailable on this device")
        val filter = ScanFilter.Builder().setServiceUuid(ParcelUuid(SERVICE_UUID)).build()
        val scanSettings = ScanSettings.Builder()
            .setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY)
            .build()
        scanner!!.startScan(listOf(filter), scanSettings, scanCallback)
        scanning = true
    }

    private val advertiseCallback = object : AdvertiseCallback() {
        override fun onStartFailure(errorCode: Int) {
            emit(mapOf("kind" to "error", "message" to "BLE advertising failed: $errorCode"))
        }
    }

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: android.bluetooth.le.ScanResult) {
            val device = result.device
            val address = device.address ?: return
            if (connectedGatts.containsKey(address)) return
            try {
                val gatt = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    device.connectGatt(this@MainActivity, false, clientCallback, BluetoothDevice.TRANSPORT_LE)
                } else {
                    device.connectGatt(this@MainActivity, false, clientCallback)
                }
                if (gatt != null) connectedGatts[address] = gatt
            } catch (_: SecurityException) {
                emit(mapOf("kind" to "error", "message" to "Bluetooth connect permission is missing"))
            }
        }

        override fun onScanFailed(errorCode: Int) {
            emit(mapOf("kind" to "error", "message" to "BLE scan failed: $errorCode"))
        }
    }

    private val serverCallback = object : BluetoothGattServerCallback() {
        override fun onServiceAdded(status: Int, service: BluetoothGattService) {
            if (gattServer == null || service.uuid != SERVICE_UUID) return
            if (status != BluetoothGatt.GATT_SUCCESS) {
                val result = pendingStartResult
                pendingStartResult = null
                stopBle()
                result?.error("ble_service_failed", "Could not register the Sada BLE service: $status", null)
                return
            }
            try {
                startRadioDiscovery()
                pendingStartResult?.success(mapOf("maxPacketSize" to 20))
                pendingStartResult = null
            } catch (error: Exception) {
                val result = pendingStartResult
                pendingStartResult = null
                stopBle()
                result?.error("ble_start_failed", error.message, null)
            }
        }

        override fun onConnectionStateChange(device: BluetoothDevice, status: Int, newState: Int) {
            if (newState == BluetoothProfile.STATE_DISCONNECTED && status != BluetoothGatt.GATT_SUCCESS) {
                emit(mapOf("kind" to "peer", "peerId" to device.address, "reachable" to false))
            }
        }

        override fun onCharacteristicWriteRequest(
            device: BluetoothDevice,
            requestId: Int,
            characteristic: BluetoothGattCharacteristic,
            preparedWrite: Boolean,
            responseNeeded: Boolean,
            offset: Int,
            value: ByteArray
        ) {
            if (characteristic.uuid != FRAME_UUID || preparedWrite || offset != 0) {
                if (responseNeeded) {
                    gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_REQUEST_NOT_SUPPORTED, offset, null)
                }
                return
            }
            if (responseNeeded) {
                gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, offset, null)
            }
            emit(mapOf(
                "kind" to "fragment",
                "peerId" to device.address,
                "bytes" to value.map { it.toInt() and 0xff }
            ))
        }
    }

    private val clientCallback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
            val address = gatt.device.address
            if (newState == BluetoothProfile.STATE_CONNECTED && status == BluetoothGatt.GATT_SUCCESS) {
                gatt.discoverServices()
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                connectedGatts.remove(address)
                writableCharacteristics.remove(address)
                failQueuedWrites(
                    address,
                    if (status == BluetoothGatt.GATT_SUCCESS) {
                        "Nearby peer disconnected before all BLE fragments were written"
                    } else {
                        "Nearby peer connection failed (GATT status $status)"
                    }
                )
                gatt.close()
                emit(mapOf("kind" to "peer", "peerId" to address, "reachable" to false))
            }
        }

        override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
            val address = gatt.device.address
            val characteristic = if (status == BluetoothGatt.GATT_SUCCESS) {
                gatt.getService(SERVICE_UUID)?.getCharacteristic(FRAME_UUID)
            } else {
                null
            }
            if (characteristic == null) {
                connectedGatts.remove(address)
                writableCharacteristics.remove(address)
                failQueuedWrites(address, "Nearby peer does not expose the Sada BLE service (status $status)")
                emit(mapOf("kind" to "peer", "peerId" to address, "reachable" to false))
                try { gatt.disconnect() } catch (_: SecurityException) { gatt.close() }
                return
            }
            writableCharacteristics[address] = characteristic
            emit(mapOf("kind" to "peer", "peerId" to address, "reachable" to true))
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                gatt.requestMtu(185)
            }
        }

        override fun onMtuChanged(gatt: BluetoothGatt, mtu: Int, status: Int) {
            if (status == BluetoothGatt.GATT_SUCCESS) {
                emit(mapOf(
                    "kind" to "mtu",
                    "peerId" to gatt.device.address,
                    "maxPacketSize" to (mtu - 3).coerceIn(20, 512)
                ))
            }
        }

        override fun onCharacteristicWrite(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            status: Int
        ) {
            val address = gatt.device.address
            val queue = writeQueues[address] ?: return
            if (queue.isNotEmpty()) {
                val pending = queue.removeFirst()
                pending.batch.finishOne(status == BluetoothGatt.GATT_SUCCESS, "GATT write status $status")
            }
            startNextWrite(address, gatt)
        }
    }

    private fun broadcast(packets: List<List<Int>>?, result: MethodChannel.Result) {
        if (packets.isNullOrEmpty()) {
            result.error("invalid_packets", "No BLE fragments were supplied", null)
            return
        }
        val peers = connectedGatts.filterKeys { writableCharacteristics.containsKey(it) }
        if (peers.isEmpty()) {
            result.error("no_reachable_peers", "No nearby Sada peers are connected yet", null)
            return
        }
        val batch = BroadcastBatch(peers.size * packets.size, result)
        for ((address, gatt) in peers) {
            val queue = writeQueues.getOrPut(address) { ArrayDeque() }
            packets.forEach { values ->
                queue.addLast(PendingWrite(ByteArray(values.size) { index -> values[index].toByte() }, batch))
            }
            startNextWrite(address, gatt)
        }
    }

    private fun failQueuedWrites(address: String, reason: String) {
        val pending = writeQueues.remove(address) ?: return
        while (pending.isNotEmpty()) {
            pending.removeFirst().batch.finishOne(false, reason)
        }
    }

    private fun startNextWrite(address: String, gatt: BluetoothGatt) {
        val queue = writeQueues[address] ?: return
        if (queue.isEmpty()) return
        val characteristic = writableCharacteristics[address] ?: return
        val next = queue.first()
        characteristic.writeType = BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
        characteristic.value = next.bytes
        val started = try {
            gatt.writeCharacteristic(characteristic)
        } catch (_: SecurityException) {
            false
        }
        if (!started) {
            queue.removeFirst()
            next.batch.finishOne(false, "Android rejected a GATT characteristic write")
            mainHandler.post { startNextWrite(address, gatt) }
        }
    }

    private fun emit(event: Map<String, Any>) {
        mainHandler.post { eventSink?.success(event) }
    }

    private fun stopBle() {
        pendingStartResult?.error("ble_stopped", "Nearby Bluetooth was stopped before startup completed", null)
        pendingStartResult = null
        if (scanning) {
            try { scanner?.stopScan(scanCallback) } catch (_: Exception) { }
        }
        scanning = false
        try { advertiser?.stopAdvertising(advertiseCallback) } catch (_: Exception) { }
        advertiser = null
        advertising = false
        connectedGatts.values.forEach { gatt ->
            try { gatt.disconnect() } catch (_: Exception) { }
            try { gatt.close() } catch (_: Exception) { }
        }
        connectedGatts.clear()
        writableCharacteristics.clear()
        writeQueues.keys.toList().forEach { address ->
            failQueuedWrites(address, "Nearby Bluetooth stopped before all BLE fragments were written")
        }
        try { gattServer?.close() } catch (_: Exception) { }
        gattServer = null
        scanner = null
    }

    override fun onDestroy() {
        stopBle()
        super.onDestroy()
    }
}
