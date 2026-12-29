package com.example.crop_analyzer

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbDeviceConnection
import android.hardware.usb.UsbManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.hoho.android.usbserial.driver.UsbSerialDriver
import com.hoho.android.usbserial.driver.UsbSerialPort
import com.hoho.android.usbserial.driver.UsbSerialProber
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.concurrent.atomic.AtomicBoolean

class UsbSerialBridge(
    private val context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        private const val METHOD_CHANNEL = "com.icromaas.drone/usb_serial"
        private const val EVENT_CHANNEL = "com.icromaas.drone/usb_serial_events"
        private const val ACTION_USB_PERMISSION = "com.example.crop_analyzer.USB_PERMISSION"
        private const val READ_TIMEOUT_MS = 200
        private const val WRITE_TIMEOUT_MS = 500
    }

    private val usbManager = context.getSystemService(Context.USB_SERVICE) as UsbManager
    private val mainHandler = Handler(Looper.getMainLooper())
    private val methodChannel = MethodChannel(messenger, METHOD_CHANNEL)
    private val eventChannel = EventChannel(messenger, EVENT_CHANNEL)

    private var eventSink: EventChannel.EventSink? = null
    private var serialPort: UsbSerialPort? = null
    private var usbConnection: UsbDeviceConnection? = null
    private var connectedDeviceId: Int? = null
    private var readerThread: Thread? = null
    private val isReading = AtomicBoolean(false)
    private val writeLock = Any()

    private var pendingConnectResult: MethodChannel.Result? = null
    private var pendingDriver: UsbSerialDriver? = null
    private var pendingPortIndex: Int = 0
    private var pendingBaudRate: Int = 57600
    private var receiverRegistered = false

    private val usbReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            when (intent?.action) {
                ACTION_USB_PERMISSION -> {
                    val granted = intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)
                    val driver = pendingDriver
                    val result = pendingConnectResult
                    val portIndex = pendingPortIndex
                    val baudRate = pendingBaudRate
                    pendingDriver = null
                    pendingConnectResult = null

                    if (result == null) return
                    if (!granted || driver == null) {
                        result.error("USB_PERMISSION_DENIED", "USB permission was denied by the user.", null)
                        return
                    }
                    try {
                        openDriverPort(driver, portIndex, baudRate)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("USB_OPEN_FAILED", e.message ?: "Failed to open USB serial port", null)
                    }
                }

                UsbManager.ACTION_USB_DEVICE_DETACHED -> {
                    val device: UsbDevice? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        intent.getParcelableExtra(UsbManager.EXTRA_DEVICE, UsbDevice::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        intent.getParcelableExtra(UsbManager.EXTRA_DEVICE)
                    }
                    if (device != null && device.deviceId == connectedDeviceId) {
                        closePortInternal(notifyReason = "USB device detached")
                    }
                }
            }
        }
    }

    init {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
        registerUsbReceiver()
    }

    private fun registerUsbReceiver() {
        if (receiverRegistered) return
        val filter = IntentFilter().apply {
            addAction(ACTION_USB_PERMISSION)
            addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(usbReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            context.registerReceiver(usbReceiver, filter)
        }
        receiverRegistered = true
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "listDevices" -> {
                try {
                    result.success(listAvailableDevices())
                } catch (e: Exception) {
                    result.error("USB_SCAN_FAILED", e.message, null)
                }
            }

            "connect" -> {
                val deviceId = call.argument<Int>("deviceId")
                val portIndex = call.argument<Int>("portIndex") ?: 0
                val baudRate = call.argument<Int>("baudRate") ?: 57600
                if (deviceId == null) {
                    result.error("INVALID_ARGS", "deviceId is required", null)
                    return
                }
                connectToDevice(deviceId, portIndex, baudRate, result)
            }

            "disconnect" -> {
                closePortInternal(notifyReason = null)
                result.success(true)
            }

            "write" -> {
                val bytes = call.argument<ByteArray>("bytes")
                if (bytes == null) {
                    result.error("INVALID_ARGS", "bytes is required", null)
                    return
                }
                val port = serialPort
                if (port == null || !isReading.get()) {
                    result.error("NOT_CONNECTED", "USB serial port is not open", null)
                    return
                }
                try {
                    synchronized(writeLock) {
                        port.write(bytes, WRITE_TIMEOUT_MS)
                    }
                    result.success(true)
                } catch (e: Exception) {
                    closePortInternal(notifyReason = "USB write failed: ${e.message}")
                    result.error("USB_WRITE_FAILED", e.message, null)
                }
            }

            "isConnected" -> {
                result.success(serialPort != null && isReading.get())
            }

            else -> result.notImplemented()
        }
    }

    private fun listAvailableDevices(): List<Map<String, Any?>> {
        val drivers = UsbSerialProber.getDefaultProber().findAllDrivers(usbManager)
        return drivers.map { driver ->
            val dev = driver.device
            mapOf(
                "deviceId" to dev.deviceId,
                "deviceName" to dev.deviceName,
                "vendorId" to dev.vendorId,
                "productId" to dev.productId,
                "manufacturerName" to dev.manufacturerName,
                "productName" to dev.productName,
                "serialNumber" to runCatching { dev.serialNumber }.getOrNull(),
                "driver" to driver.javaClass.simpleName,
                "portCount" to driver.ports.size,
                "hasPermission" to usbManager.hasPermission(dev),
            )
        }
    }

    private fun connectToDevice(
        deviceId: Int,
        portIndex: Int,
        baudRate: Int,
        result: MethodChannel.Result,
    ) {
        val drivers = UsbSerialProber.getDefaultProber().findAllDrivers(usbManager)
        val driver = drivers.firstOrNull { it.device.deviceId == deviceId }
        if (driver == null) {
            result.error("DEVICE_NOT_FOUND", "No compatible USB serial driver found for deviceId=$deviceId", null)
            return
        }

        if (!usbManager.hasPermission(driver.device)) {
            if (pendingConnectResult != null) {
                result.error("PERMISSION_IN_PROGRESS", "A USB permission request is already active.", null)
                return
            }
            pendingConnectResult = result
            pendingDriver = driver
            pendingPortIndex = portIndex
            pendingBaudRate = baudRate

            val intent = Intent(ACTION_USB_PERMISSION).apply {
                setPackage(context.packageName)
            }
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                PendingIntent.FLAG_MUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val permissionIntent = PendingIntent.getBroadcast(context, 0, intent, flags)
            usbManager.requestPermission(driver.device, permissionIntent)
            return
        }

        try {
            openDriverPort(driver, portIndex, baudRate)
            result.success(true)
        } catch (e: Exception) {
            result.error("USB_OPEN_FAILED", e.message ?: "Failed to open USB serial port", null)
        }
    }

    private fun openDriverPort(driver: UsbSerialDriver, portIndex: Int, baudRate: Int) {
        closePortInternal(notifyReason = null)

        val ports = driver.ports
        if (portIndex < 0 || portIndex >= ports.size) {
            throw IllegalArgumentException("Invalid port index $portIndex (available: ${ports.size})")
        }
        val connection = usbManager.openDevice(driver.device)
            ?: throw IOException("Unable to open USB device connection")

        val port = ports[portIndex]
        try {
            port.open(connection)
            port.setParameters(
                baudRate,
                8,
                UsbSerialPort.STOPBITS_1,
                UsbSerialPort.PARITY_NONE,
            )
            runCatching {
                port.dtr = true
                port.rts = true
            }
        } catch (e: Exception) {
            runCatching { port.close() }
            runCatching { connection.close() }
            throw e
        }

        usbConnection = connection
        serialPort = port
        connectedDeviceId = driver.device.deviceId
        startReaderThread(port)
    }

    private fun startReaderThread(port: UsbSerialPort) {
        isReading.set(true)
        val thread = Thread {
            val buffer = ByteArray(2048)
            while (isReading.get()) {
                try {
                    val len = port.read(buffer, READ_TIMEOUT_MS)
                    if (len > 0) {
                        val copy = buffer.copyOf(len)
                        mainHandler.post {
                            eventSink?.success(
                                mapOf(
                                    "type" to "data",
                                    "bytes" to copy,
                                ),
                            )
                        }
                    }
                } catch (e: IOException) {
                    if (isReading.get()) {
                        closePortInternal(notifyReason = e.message ?: "USB serial read error")
                    }
                    break
                } catch (_: Exception) {
                    if (isReading.get()) {
                        closePortInternal(notifyReason = "Unexpected USB serial interruption")
                    }
                    break
                }
            }
        }
        thread.name = "iCroMaas-UsbSerialReader"
        thread.isDaemon = true
        readerThread = thread
        thread.start()
    }

    private fun closePortInternal(notifyReason: String?) {
        val wasOpen = isReading.getAndSet(false) || serialPort != null
        val port = serialPort
        val connection = usbConnection
        serialPort = null
        usbConnection = null
        connectedDeviceId = null

        runCatching { port?.close() }
        runCatching { connection?.close() }
        readerThread = null

        if (wasOpen && notifyReason != null) {
            mainHandler.post {
                eventSink?.success(
                    mapOf(
                        "type" to "disconnected",
                        "reason" to notifyReason,
                    ),
                )
            }
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    fun dispose() {
        closePortInternal(notifyReason = null)
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        if (receiverRegistered) {
            runCatching { context.unregisterReceiver(usbReceiver) }
            receiverRegistered = false
        }
    }
}
