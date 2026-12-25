package com.brewlog.app.scale

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import androidx.core.content.ContextCompat
import com.brewlog.app.domain.Recipe
import com.brewlog.app.domain.sanitized
import com.brewlog.app.domain.tr
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import java.util.concurrent.atomic.AtomicBoolean

enum class ScaleConnectionState(private val shown: () -> String) {
    BLUETOOTH_OFF({ tr("Bluetooth is off") }),
    NO_PERMISSION({ tr("Bluetooth permission needed") }),
    UNSUPPORTED({ tr("Bluetooth not supported") }),
    IDLE({ tr("Not connected") }),
    SCANNING({ tr("Searching…") }),
    CONNECTING({ tr("Connecting…") }),
    CONNECTED({ tr("Connected") });

    val label: String get() = shown()
}

data class DiscoveredScale(val address: String, val name: String, val rssi: Int, val model: ScaleModel = ScaleModel.BOOKOO)

/** One validated reading: grams + monotonic timestamp (see [monotonicMillis]). */
data class ScaleReading(val grams: Double, val timeMillis: Long)

/** What the brew engine needs from a scale. */
interface ScaleCommands {
    val isReady: Boolean
    fun tare()
    fun prepareForBrew(recipe: Recipe)
    /** Tares for weighing the beans (demo: simulates beans being added). */
    fun prepareForDosing(dose: Double)
    fun dosingFinished()
    fun brewStarted()
    fun brewFinished()
}

/**
 * Connects to a BOOKOO Themis Mini over Bluetooth LE (or the built-in demo scale) and publishes live readings.
 * Android port of ScaleManager.swift. All Bluetooth calls are guarded by [hasPermissions].
 */
@SuppressLint("MissingPermission")
class ScaleManager(
    private val context: Context,
    private val prefs: SharedPreferences,
    scope: CoroutineScope,
) : ScaleCommands {
    private val adapter: BluetoothAdapter? =
        (context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter
    private val main = Handler(Looper.getMainLooper())

    private val _state = MutableStateFlow(ScaleConnectionState.IDLE)
    val state: StateFlow<ScaleConnectionState> = _state.asStateFlow()
    private val _discovered = MutableStateFlow<List<DiscoveredScale>>(emptyList())
    val discovered: StateFlow<List<DiscoveredScale>> = _discovered.asStateFlow()
    private val _weight = MutableStateFlow(0.0)
    val weight: StateFlow<Double> = _weight.asStateFlow()
    private val _battery = MutableStateFlow<Int?>(null)
    val battery: StateFlow<Int?> = _battery.asStateFlow()
    private val _connectedName = MutableStateFlow<String?>(null)
    val connectedName: StateFlow<String?> = _connectedName.asStateFlow()
    private val _rejected = MutableStateFlow(0)
    /** Packets dropped by validation (diagnostics). */
    val rejectedPackets: StateFlow<Int> = _rejected.asStateFlow()
    private val _isDemo = MutableStateFlow(prefs.getBoolean(KEY_DEMO, false))
    val isDemo: StateFlow<Boolean> = _isDemo.asStateFlow()
    private val _readings = MutableSharedFlow<ScaleReading>(extraBufferCapacity = 128)
    /** Every validated reading. Used by the brew engine and quick weigh. */
    val readings: SharedFlow<ScaleReading> = _readings.asSharedFlow()

    /** True when live weight is available. */
    val ready: StateFlow<Boolean> = combine(_isDemo, _state) { demo, state ->
        demo || state == ScaleConnectionState.CONNECTED
    }.stateIn(scope, SharingStarted.Eagerly, false)

    override val isReady: Boolean get() = _isDemo.value || _state.value == ScaleConnectionState.CONNECTED

    val displayName: String get() = if (_isDemo.value) tr("Demo scale") else (_connectedName.value ?: tr("Scale"))

    private var gatt: BluetoothGatt? = null
    private var commandCharacteristic: BluetoothGattCharacteristic? = null
    private var userInitiatedDisconnect = false
    private var receiverRegistered = false
    private val validator = BookooPacketValidator()
    private val demo = DemoScale(scope) { grams -> handle(grams, 100) }

    // MARK: Public API

    fun hasPermissions(): Boolean {
        fun granted(permission: String) =
            ContextCompat.checkSelfPermission(context, permission) == PackageManager.PERMISSION_GRANTED
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            granted(Manifest.permission.BLUETOOTH_SCAN) && granted(Manifest.permission.BLUETOOTH_CONNECT)
        } else {
            granted(Manifest.permission.ACCESS_FINE_LOCATION)
        }
    }

    val isBluetoothOn: Boolean get() = adapter?.isEnabled == true

    /** Call at launch and after permissions were granted: starts Bluetooth and reconnects to the last scale. */
    fun start() {
        applyDemoMode()
        if (_isDemo.value) return
        registerBluetoothReceiver()
        refreshState()
        if (_state.value == ScaleConnectionState.IDLE) reconnectSaved()
    }

    fun setDemo(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_DEMO, enabled).apply()
        _isDemo.value = enabled
        applyDemoMode()
        if (!enabled) start()
    }

    fun startScan() {
        if (_isDemo.value) return
        refreshState()
        // Waiting for the saved scale (off, out of range, sold) never ends by itself: another one can be searched meanwhile.
        if (_state.value != ScaleConnectionState.IDLE && _state.value != ScaleConnectionState.CONNECTING) return
        val scanner = adapter?.bluetoothLeScanner ?: return
        _discovered.value = emptyList()
        _state.value = ScaleConnectionState.SCANNING
        val settings = ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build()
        runCatching { scanner.startScan(null, settings, scanCallback) }
            .onFailure { _state.value = stateWithoutScan }
        main.removeCallbacks(scanTimeout)
        main.postDelayed(scanTimeout, SCAN_TIMEOUT_MS)
    }

    private val scanTimeout = Runnable { stopScan() }

    /** Not connected: still waiting for the saved scale, or for nothing. */
    private val stateWithoutScan: ScaleConnectionState
        get() = if (gatt != null) ScaleConnectionState.CONNECTING else ScaleConnectionState.IDLE

    fun stopScan() {
        main.removeCallbacks(scanTimeout)
        if (hasPermissions()) runCatching { adapter?.bluetoothLeScanner?.stopScan(scanCallback) }
        if (_state.value == ScaleConnectionState.SCANNING) _state.value = stateWithoutScan
    }

    fun connect(address: String, autoConnect: Boolean = false) {
        if (!hasPermissions() || !BluetoothAdapter.checkBluetoothAddress(address)) return
        val device = adapter?.getRemoteDevice(address) ?: return
        if (!adapter.isEnabled) {
            // Connects as soon as Bluetooth is back on (see registerBluetoothReceiver).
            _state.value = ScaleConnectionState.BLUETOOTH_OFF
            return
        }
        stopScan()
        userInitiatedDisconnect = false
        validator.reset()
        dotParser.reset()
        gatt?.close()
        _state.value = ScaleConnectionState.CONNECTING
        prefs.edit().putString(KEY_ADDRESS, address).apply()
        models[address]?.let(::setModel)
        // Deprecated in API 37, but it's the API available on Android 8–16 (minSdk 26).
        @Suppress("DEPRECATION")
        gatt = device.connectGatt(context, autoConnect, gattCallback, BluetoothDevice.TRANSPORT_LE)
    }

    fun disconnect(forget: Boolean) {
        userInitiatedDisconnect = true
        if (hasPermissions()) {
            gatt?.disconnect()
            gatt?.close()
        }
        gatt = null
        commandCharacteristic = null
        _connectedName.value = null
        if (forget) prefs.edit().remove(KEY_ADDRESS).apply()
        _state.value = ScaleConnectionState.IDLE
    }

    val hasSavedScale: Boolean get() = prefs.getString(KEY_ADDRESS, null) != null

    override fun tare() {
        if (_isDemo.value) demo.tare() else send(ScaleCommand.TARE)
    }

    /** Tares and resets the scale timer. In demo mode it also schedules a simulated pour that follows the recipe. */
    override fun prepareForBrew(recipe: Recipe) {
        if (_isDemo.value) {
            demo.simulate(recipe)
        } else {
            send(ScaleCommand.TARE)
            main.postDelayed({ send(ScaleCommand.RESET_TIMER) }, 150)
        }
    }

    override fun prepareForDosing(dose: Double) {
        if (_isDemo.value) demo.simulateDose(dose) else send(ScaleCommand.TARE)
    }

    override fun dosingFinished() {
        if (_isDemo.value) demo.stopSimulation()
    }

    override fun brewStarted() = send(ScaleCommand.START_TIMER)

    override fun brewFinished() {
        send(ScaleCommand.STOP_TIMER)
        if (_isDemo.value) demo.stopSimulation()
    }

    /** Writes one of the allowlisted commands. No other bytes can be sent to the scale. */
    fun send(command: ScaleCommand) = writeCommand(command.packet(model))

    /** The kind of scale that is (or was last) connected. */
    var model: ScaleModel = ScaleModel.entries.firstOrNull { it.name == prefs.getString(KEY_MODEL, null) } ?: ScaleModel.BOOKOO
        private set
    private val models = mutableMapOf<String, ScaleModel>()
    private val dotParser = TimemoreDotProtocol.Parser()
    private val servicesPending = AtomicBoolean(false)

    private fun setModel(newModel: ScaleModel) {
        model = newModel
        prefs.edit().putString(KEY_MODEL, newModel.name).apply()
    }

    /** The Dot only reports weight once unit and mode are set. */
    private fun initializeDot() {
        var delay = 0L
        for ((command, wait) in TimemoreDotProtocol.INIT_SEQUENCE) {
            delay += wait
            main.postDelayed({ if (model == ScaleModel.TIMEMORE_DOT) writeCommand(command.packet()) }, delay)
        }
    }

    private fun writeCommand(packet: ByteArray) {
        if (_isDemo.value || !hasPermissions()) return
        val g = gatt ?: return
        val characteristic = commandCharacteristic ?: return
        val type = if (characteristic.properties and BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE != 0) {
            BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
        } else {
            BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
        }
        write(g, characteristic, packet, type)
    }

    // MARK: Private

    private fun applyDemoMode() {
        if (_isDemo.value) {
            if (gatt != null) disconnect(forget = false)
            demo.start()
            _battery.value = 100
        } else {
            demo.stop()
        }
    }

    private fun refreshState() {
        val current = _state.value
        _state.value = when {
            adapter == null -> ScaleConnectionState.UNSUPPORTED
            !hasPermissions() -> ScaleConnectionState.NO_PERMISSION
            adapter.isEnabled.not() -> ScaleConnectionState.BLUETOOTH_OFF
            current == ScaleConnectionState.UNSUPPORTED ||
                current == ScaleConnectionState.NO_PERMISSION ||
                current == ScaleConnectionState.BLUETOOTH_OFF -> ScaleConnectionState.IDLE
            else -> current
        }
    }

    private fun reconnectSaved() {
        val address = prefs.getString(KEY_ADDRESS, null) ?: return
        // autoConnect = true: Android connects as soon as the scale is switched on.
        connect(address, autoConnect = true)
    }

    private fun registerBluetoothReceiver() {
        if (receiverRegistered) return
        receiverRegistered = true
        ContextCompat.registerReceiver(
            context,
            object : BroadcastReceiver() {
                override fun onReceive(context: Context, intent: Intent) {
                    if (_isDemo.value) return
                    refreshState()
                    // Switching Bluetooth off ended every connection, also one still waited for.
                    val on = intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR) == BluetoothAdapter.STATE_ON
                    if (on) reconnectSaved()
                }
            },
            IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED),
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
    }

    private fun handle(grams: Double, battery: Int?) {
        if (!grams.isFinite()) return
        _weight.value = grams
        if (battery != null) _battery.value = battery.coerceIn(0, 100)
        _readings.tryEmit(ScaleReading(grams, monotonicMillis()))
    }

    private fun scaleModel(name: String?, result: ScanResult): ScaleModel? =
        ScaleModel.detect(name, result.scanRecord?.serviceUuids?.map(ParcelUuid::getUuid).orEmpty())

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            val name = result.scanRecord?.deviceName ?: runCatching { result.device.name }.getOrNull()
            val found = scaleModel(name, result) ?: return
            // Advertised names are untrusted input: sanitize and bound them.
            val safeName = (name ?: found.defaultName).sanitized(40).ifEmpty { found.defaultName }
            val entry = DiscoveredScale(result.device.address, safeName, result.rssi, found)
            if (models.size < MAX_DISCOVERED * 2) models[result.device.address] = found
            _discovered.update { list ->
                when {
                    list.any { it.address == entry.address } -> list.map { if (it.address == entry.address) entry else it }
                    list.size < MAX_DISCOVERED -> list + entry
                    else -> list
                }
            }
        }

        override fun onScanFailed(errorCode: Int) {
            if (_state.value == ScaleConnectionState.SCANNING) _state.value = stateWithoutScan
        }
    }

    private val gattCallback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(g: BluetoothGatt, status: Int, newState: Int) {
            when (newState) {
                BluetoothProfile.STATE_CONNECTED -> {
                    _connectedName.value = (runCatching { g.device.name }.getOrNull() ?: model.defaultName).sanitized(40)
                    requestPacketSize(g)
                }
                BluetoothProfile.STATE_DISCONNECTED -> {
                    commandCharacteristic = null
                    if (userInitiatedDisconnect || _isDemo.value) {
                        _state.value = ScaleConnectionState.IDLE
                    } else {
                        // Unexpected disconnect (scale off or out of range): keep trying in the background.
                        _state.value = ScaleConnectionState.CONNECTING
                        val address = g.device.address
                        main.postDelayed({
                            // Not when another scale was chosen meanwhile.
                            if (g === gatt && !userInitiatedDisconnect && !_isDemo.value) connect(address, autoConnect = true)
                        }, 1_000)
                    }
                }
            }
        }

        override fun onMtuChanged(g: BluetoothGatt, mtu: Int, status: Int) = discoverServicesOnce(g)

        override fun onServicesDiscovered(g: BluetoothGatt, status: Int) {
            val service = g.getService(model.serviceUuid)
            if (service == null) {
                // Not the scale it advertised to be (e.g. another device with "dot" in its name): let it go.
                if (status == BluetoothGatt.GATT_SUCCESS) main.post { disconnect(forget = false) }
                return
            }
            commandCharacteristic = service.getCharacteristic(model.commandUuid)
            val weight = service.getCharacteristic(model.notifyUuid) ?: return
            enableNotifications(g, weight)
        }

        override fun onDescriptorWrite(g: BluetoothGatt, descriptor: BluetoothGattDescriptor, status: Int) {
            if (status == BluetoothGatt.GATT_SUCCESS && !_isDemo.value) {
                _state.value = ScaleConnectionState.CONNECTED
                if (model == ScaleModel.TIMEMORE_DOT) main.post { initializeDot() }
            }
        }

        // Android 13+
        override fun onCharacteristicChanged(g: BluetoothGatt, characteristic: BluetoothGattCharacteristic, value: ByteArray) {
            onData(characteristic, value)
        }

        // Android 12 and lower
        @Deprecated("Used on Android 12 and lower")
        @Suppress("DEPRECATION")
        override fun onCharacteristicChanged(g: BluetoothGatt, characteristic: BluetoothGattCharacteristic) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) onData(characteristic, characteristic.value ?: return)
        }
    }

    /**
     * The Dot queues what it sends and empties the queue every 100 ms, as far as it fits into one packet. Android's
     * default packet holds a single message, so each confirmation or battery level delayed all later weights by another
     * 100 ms. iOS asks for a larger packet by itself, Android only when told to.
     */
    private fun requestPacketSize(g: BluetoothGatt) {
        servicesPending.set(true)
        val mtu = model.mtu
        if (mtu == null || !g.requestMtu(mtu)) return discoverServicesOnce(g)
        // No answer from the scale: carry on with the default size.
        main.postDelayed({ if (g === gatt) discoverServicesOnce(g) }, MTU_TIMEOUT_MS)
    }

    private fun discoverServicesOnce(g: BluetoothGatt) {
        if (servicesPending.getAndSet(false)) g.discoverServices()
    }

    private fun onData(characteristic: BluetoothGattCharacteristic, value: ByteArray) {
        if (characteristic.uuid != model.notifyUuid) return
        if (model == ScaleModel.TIMEMORE_DOT) {
            for (event in dotParser.feed(value)) {
                when (event) {
                    is TimemoreDotProtocol.Event.Weight -> {
                        if (_state.value != ScaleConnectionState.CONNECTED && !_isDemo.value) _state.value = ScaleConnectionState.CONNECTED
                        handle(event.grams, null)
                    }
                    is TimemoreDotProtocol.Event.Battery -> _battery.value = event.percent
                }
            }
            return
        }
        val reading = validator.accept(value)
        if (reading == null) {
            _rejected.value = validator.rejected
            return
        }
        if (_state.value != ScaleConnectionState.CONNECTED && !_isDemo.value) _state.value = ScaleConnectionState.CONNECTED
        handle(reading.grams, reading.batteryPercent)
    }

    @Suppress("DEPRECATION")
    private fun enableNotifications(g: BluetoothGatt, characteristic: BluetoothGattCharacteristic) {
        g.setCharacteristicNotification(characteristic, true)
        val cccd = characteristic.getDescriptor(BookooProtocol.CCCD_UUID) ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            g.writeDescriptor(cccd, BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE)
        } else {
            cccd.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
            g.writeDescriptor(cccd)
        }
    }

    @Suppress("DEPRECATION")
    private fun write(g: BluetoothGatt, characteristic: BluetoothGattCharacteristic, bytes: ByteArray, type: Int) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            g.writeCharacteristic(characteristic, bytes, type)
        } else {
            characteristic.writeType = type
            characteristic.value = bytes
            g.writeCharacteristic(characteristic)
        }
    }

    companion object {
        private const val KEY_DEMO = "demoScale"
        private const val KEY_ADDRESS = "scale.lastAddress"
        private const val KEY_MODEL = "scale.lastModel"
        private const val SCAN_TIMEOUT_MS = 15_000L
        /** Upper bound on remembered nearby devices (scan results are attacker-controllable). */
        private const val MAX_DISCOVERED = 20
        private const val MTU_TIMEOUT_MS = 2_000L
    }
}
