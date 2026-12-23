package app.watchlink

import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothGattServer
import android.bluetooth.BluetoothGattServerCallback
import android.bluetooth.BluetoothGattService
import android.bluetooth.BluetoothManager
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.content.Context
import android.os.ParcelUuid
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.Semaphore
import java.util.concurrent.TimeUnit
import java.util.zip.CRC32

/**
 * WatchLink v1 (watch side): a small file-transfer protocol over BLE GATT.
 *
 * Control (write):  0x01 LIST [chunk u16, optional] | 0x02 GET [nameLen u8][name][offset u32 LE][length u32 LE, 0 = to end][chunk u16 LE, optional: bytes of file data per frame]
 * Data (notify) frames: [type u8][seq u16 LE][payload]
 *   0x10 DATA (file bytes) | 0x11 END (total u32, crc32 u32 of the bytes sent) | 0x12 LIST ("name,size\n"...) | 0x1F ERROR (text)
 * Transfers are offset-based and idempotent, so a dropped link just resumes where it left off.
 */
class LinkServer(private val ctx: Context, private val log: (String) -> Unit) {
    companion object {
        val SERVICE: UUID = UUID.fromString("0b1f5c3a-7d2e-4a96-8c41-5e3a9d0f1a00")
        val CONTROL: UUID = UUID.fromString("0b1f5c3a-7d2e-4a96-8c41-5e3a9d0f1a01")
        val DATA: UUID = UUID.fromString("0b1f5c3a-7d2e-4a96-8c41-5e3a9d0f1a02")
        val STATUS: UUID = UUID.fromString("0b1f5c3a-7d2e-4a96-8c41-5e3a9d0f1a03")
        val CCCD: UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")
        private val VERSION = "watchlink/4".toByteArray()
        /** The part of a value a read asks for. Null when it starts past the end. */
        fun readFrom(value: ByteArray, offset: Int): ByteArray? = if (offset in 0..value.size) value.copyOfRange(offset, value.size) else null
        private const val PAIRING_MS = 3 * 60_000L
        /** The running link, for the home screen's Pair button. */
        @Volatile var current: LinkServer? = null
    }

    private val manager = ctx.getSystemService(BluetoothManager::class.java)
    private val ancs = AncsClient(ctx, log)
    private var server: BluetoothGattServer? = null
    private val io = Executors.newSingleThreadExecutor()
    private val slow = Executors.newSingleThreadExecutor()
    private val sent = Semaphore(0)
    private val mtus = HashMap<String, Int>()
    @Volatile private var subscribed: BluetoothDevice? = null
    private lateinit var dataChar: BluetoothGattCharacteristic
    // Kept in a field: Android only stops an advertisement when it gets the same callback back.
    private val advertiseCallback = object : AdvertiseCallback() {
        override fun onStartSuccess(settingsInEffect: AdvertiseSettings?) { log("advertising") }
        override fun onStartFailure(errorCode: Int) { log("advertising failed: $errorCode") }
    }

    private val bondReceiver = object : android.content.BroadcastReceiver() {
        override fun onReceive(c: Context, i: android.content.Intent) {
            val d: BluetoothDevice = i.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE) ?: return
            val state = i.getIntExtra(BluetoothDevice.EXTRA_BOND_STATE, -1)
            log("bond state=$state")
            // Other accessories, such as earbuds, also pair with the watch. Only follow devices that connected to this app.
            if (state != BluetoothDevice.BOND_BONDED || d.address !in connected) return
            stopPairing()
            ancs.connect(d)
        }
    }
    private val connected = java.util.Collections.synchronizedSet(HashSet<String>())

    /**
     * Makes the watch show up in the iPhone's Settings > Bluetooth. iOS lists accessories that ask for its notification
     * service (ANCS solicitation), and needs their name to list them. This way of pairing is known from the Galaxios project.
     */
    private val pairingCallback = object : AdvertiseCallback() {
        override fun onStartSuccess(settingsInEffect: AdvertiseSettings?) { log("pairing: visible to the iPhone") }
        override fun onStartFailure(errorCode: Int) {
            log("pairing: advertising failed: $errorCode")
            stopPairing()
            Pairing.error = if (errorCode == ADVERTISE_FAILED_DATA_TOO_LARGE) "The watch's name is too long. Shorten it in the watch's settings."
                else "Bluetooth is busy. Turn it off and on again, then retry."
        }
    }
    private val pairingTimeout = Runnable { log("pairing: timed out"); stopPairing() }

    fun startPairing() {
        stopPairing()
        Pairing.error = null
        val adv = manager.adapter.bluetoothLeAdvertiser ?: run { Pairing.error = "Turn on the watch's Bluetooth first."; return }
        Pairing.name = manager.adapter.name.orEmpty()
        Pairing.active = true
        adv.startAdvertising(
            AdvertiseSettings.Builder().setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY)
                .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_HIGH).setConnectable(true).setTimeout(0).build(),
            AdvertiseData.Builder().setIncludeDeviceName(false).addServiceSolicitationUuid(ParcelUuid(AncsClient.ANCS)).build(),
            AdvertiseData.Builder().setIncludeDeviceName(true).build(),
            pairingCallback)
        hintHandler.postDelayed(pairingTimeout, PAIRING_MS)
    }

    fun stopPairing() {
        hintHandler.removeCallbacks(pairingTimeout)
        Pairing.active = false
        runCatching { manager.adapter.bluetoothLeAdvertiser?.stopAdvertising(pairingCallback) }
    }

    /** Every 10 minutes tells a subscribed iPhone there may be new data, which also wakes the iPhone app in the background. */
    private val hintHandler = android.os.Handler(android.os.Looper.getMainLooper())
    private var hints = 0
    private val hint = object : Runnable {
        override fun run() {
            Events.tick(ctx)
            if (++hints % 3 == 0) ancs.probe()
            subscribed?.let { d -> if (!io.isShutdown) io.execute { frame(d, 0x14, 0, ByteArray(0)) } }
            hintHandler.postDelayed(this, 10 * 60_000L)
        }
    }

    fun start() {
        current = this
        ancs.reconnect()
        hintHandler.postDelayed(hint, 10 * 60_000L)
        ctx.registerReceiver(bondReceiver, android.content.IntentFilter(BluetoothDevice.ACTION_BOND_STATE_CHANGED), Context.RECEIVER_EXPORTED)
        val srv = manager.openGattServer(ctx, callback) ?: run { log("could not open GATT server"); return }
        server = srv
        val service = BluetoothGattService(SERVICE, BluetoothGattService.SERVICE_TYPE_PRIMARY)
        // Encrypted permissions force the central to pair/bond before touching anything.
        service.addCharacteristic(BluetoothGattCharacteristic(CONTROL,
            BluetoothGattCharacteristic.PROPERTY_WRITE, BluetoothGattCharacteristic.PERMISSION_WRITE_ENCRYPTED))
        dataChar = BluetoothGattCharacteristic(DATA, BluetoothGattCharacteristic.PROPERTY_NOTIFY, BluetoothGattCharacteristic.PERMISSION_READ_ENCRYPTED)
        dataChar.addDescriptor(BluetoothGattDescriptor(CCCD, BluetoothGattDescriptor.PERMISSION_READ or BluetoothGattDescriptor.PERMISSION_WRITE_ENCRYPTED))
        service.addCharacteristic(dataChar)
        service.addCharacteristic(BluetoothGattCharacteristic(STATUS,
            BluetoothGattCharacteristic.PROPERTY_READ, BluetoothGattCharacteristic.PERMISSION_READ_ENCRYPTED))
        srv.addService(service)

        val adv = manager.adapter.bluetoothLeAdvertiser ?: run { log("no advertiser"); return }
        adv.startAdvertising(
            AdvertiseSettings.Builder().setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_BALANCED)
                .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_MEDIUM).setConnectable(true).setTimeout(0).build(),
            AdvertiseData.Builder().setIncludeDeviceName(false).addServiceUuid(ParcelUuid(SERVICE)).build(),
            AdvertiseData.Builder().setIncludeDeviceName(false).addServiceSolicitationUuid(ParcelUuid(AncsClient.ANCS)).build(),
            advertiseCallback)
    }

    fun stop() {
        if (current === this) current = null
        stopPairing()
        hintHandler.removeCallbacksAndMessages(null)
        runCatching { manager.adapter.bluetoothLeAdvertiser?.stopAdvertising(advertiseCallback) }
        runCatching { server?.close() }
        ancs.shutdown()
        runCatching { ctx.unregisterReceiver(bondReceiver) }
        io.shutdownNow(); slow.shutdown()
    }

    private val callback = object : BluetoothGattServerCallback() {
        override fun onConnectionStateChange(device: BluetoothDevice, status: Int, newState: Int) {
            log("connection state=$newState status=$status")
            if (newState == BluetoothGatt.STATE_CONNECTED) {
                connected.add(device.address)
                if (device.bondState == BluetoothDevice.BOND_BONDED) { stopPairing(); ancs.connect(device) }
                // Asking to pair is what brings up the question on the iPhone.
                else if (Pairing.active && device.bondState == BluetoothDevice.BOND_NONE) log("pairing: asked the iPhone, started=${device.createBond()}")
            }
            if (newState == BluetoothGatt.STATE_DISCONNECTED) { connected.remove(device.address); if (subscribed?.address == device.address) subscribed = null; sent.release() }
        }

        override fun onMtuChanged(device: BluetoothDevice, mtu: Int) { mtus[device.address] = mtu; log("mtu=$mtu") }

        override fun onDescriptorWriteRequest(device: BluetoothDevice, requestId: Int, d: BluetoothGattDescriptor, prepared: Boolean,
                                              responseNeeded: Boolean, offset: Int, value: ByteArray) {
            if (d.uuid == CCCD) { subscribed = if (value.firstOrNull()?.toInt() == 1) device else null; log("notifications ${if (subscribed != null) "on" else "off"}"); if (subscribed != null) ancs.connect(device) }
            if (responseNeeded) server?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, 0, null)
        }

        override fun onCharacteristicWriteRequest(device: BluetoothDevice, requestId: Int, c: BluetoothGattCharacteristic, prepared: Boolean,
                                                  responseNeeded: Boolean, offset: Int, value: ByteArray) {
            if (responseNeeded) server?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, 0, null)
            if (c.uuid != CONTROL || value.isEmpty()) return
            io.execute { runCatching { handle(device, value) }.onFailure { log("command failed: $it"); frame(device, 0x1F, 0, it.toString().toByteArray()) } }
        }

        // Android answers no read by itself. An unanswered one blocks the iPhone's whole link until it gives up after 30 seconds.
        override fun onCharacteristicReadRequest(device: BluetoothDevice, requestId: Int, offset: Int, c: BluetoothGattCharacteristic) =
            answerRead(device, requestId, offset, if (c.uuid == STATUS) VERSION else null)

        override fun onDescriptorReadRequest(device: BluetoothDevice, requestId: Int, offset: Int, d: BluetoothGattDescriptor) =
            answerRead(device, requestId, offset, if (d.uuid == CCCD) byteArrayOf(if (subscribed?.address == device.address) 1 else 0, 0) else null)

        override fun onNotificationSent(device: BluetoothDevice, status: Int) { sent.release() }
    }

    private fun answerRead(device: BluetoothDevice, requestId: Int, offset: Int, value: ByteArray?) {
        val part = value?.let { readFrom(it, offset) }
        val status = when { value == null -> BluetoothGatt.GATT_READ_NOT_PERMITTED; part == null -> BluetoothGatt.GATT_INVALID_OFFSET; else -> BluetoothGatt.GATT_SUCCESS }
        log("read answered status=$status")
        server?.sendResponse(device, requestId, status, offset, part)
    }

    private fun handle(device: BluetoothDevice, cmd: ByteArray) {
        when (cmd[0].toInt()) {
            0x01 -> {
                val chunk = if (cmd.size >= 3) ((cmd[1].toInt() and 0xFF) or ((cmd[2].toInt() and 0xFF) shl 8)).takeIf { it in 17..500 } ?: 17 else 17
                val listing = buildString {
                    recFiles().forEach { append("${it.first},${it.second.length()}\n") }
                }.toByteArray()
                var p = 0; var seq = 0
                while (p < listing.size) { val n = minOf(chunk, listing.size - p); if (!frame(device, 0x12, seq++, listing.copyOfRange(p, p + n))) return; p += n }
                frame(device, 0x11, seq, ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN).putInt(listing.size).putInt(0).array())
            }
            0x03 -> sendText(device, 0x15, Status.text(ctx), chunkIn(cmd))
            0x05 -> sendText(device, 0x17, SeenApps.lines(ctx), chunkIn(cmd))
            0x06 -> sendText(device, 0x18, Catalog.text(ctx), chunkIn(cmd))
            0x47 -> {
                val text = String(cmd, 3, cmd.size - 3, Charsets.UTF_8)
                fun answer(r: Controls.Result) = result(device, cmd, r.outcome.code, r.value)
                // A face takes seconds to install. Other questions are answered meanwhile.
                if (text.startsWith("face=")) slow.execute { val r = Controls.set(ctx, text); if (!io.isShutdown) io.execute { answer(r) } }
                else answer(Controls.set(ctx, text))
            }
            0x48 -> result(device, cmd, Catalog.open(ctx, String(cmd, 3, cmd.size - 3, Charsets.UTF_8)).code, null)
            0x49 -> Photo.piece(le16(cmd, 1), cmd.copyOfRange(3, cmd.size))
            0x4A -> ByteBuffer.wrap(cmd, 3, 8).order(ByteOrder.LITTLE_ENDIAN).let { b ->
                val ok = Photo.finish(ctx, b.int, b.int.toLong() and 0xFFFFFFFFL)
                result(device, cmd, (if (ok) Controls.Outcome.DONE else Controls.Outcome.DIFFERENT).code, null)
            }
            0x44 -> Rules.receive(ctx, cmd[1].toInt(), String(cmd, 2, cmd.size - 2, Charsets.UTF_8))
            0x45 -> FindWatch.set(ctx, cmd.getOrNull(1)?.toInt() == 1)
            0x46 -> ancs.restart()
            0x43 -> Health.receiveAck(ctx, cmd[1].toInt(), String(cmd, 2, cmd.size - 2, Charsets.UTF_8))
            0x42 -> Contacts.receive(ctx, cmd[1].toInt(), String(cmd, 2, cmd.size - 2, Charsets.UTF_8))
            0x41 -> {
                val t = ByteBuffer.wrap(cmd, 1, 4).order(ByteOrder.LITTLE_ENDIAN).int.toLong() and 0xFFFFFFFFL
                LastSync.save(ctx, t); log("iPhone finished a sync")
            }
            0x02 -> {
                val nameLen = cmd[1].toInt() and 0xFF
                val name = String(cmd, 2, nameLen)
                val bb = ByteBuffer.wrap(cmd, 2 + nameLen, 8).order(ByteOrder.LITTLE_ENDIAN)
                val offset = bb.int; var length = bb.int
                // The central knows the negotiated packet size; trust it over our own guess.
                val requestedChunk = if (cmd.size >= 2 + nameLen + 10) ByteBuffer.wrap(cmd, 2 + nameLen + 8, 2).order(ByteOrder.LITTLE_ENDIAN).short.toInt() and 0xFFFF else 0
                val file = recFiles().firstOrNull { it.first == name }?.second
                if (file == null) { frame(device, 0x1F, 0, "unknown file".toByteArray()); return }
                val size = file.length().toInt()
                if (length == 0 || offset + length > size) length = size - offset
                if (length < 0) { frame(device, 0x1F, 0, "offset past end".toByteArray()); return }
                streamFile(device, file, offset, length, requestedChunk)
            }
        }
    }

    /** Answers a change with the request number it came with: [number u16][outcome u8][value as text, or nothing]. */
    private fun result(device: BluetoothDevice, cmd: ByteArray, code: Int, value: Int?) {
        frame(device, 0x19, 0, byteArrayOf(cmd[1], cmd[2], code.toByte()) + value?.toString().orEmpty().toByteArray())
    }

    private fun le16(b: ByteArray, at: Int) = (b[at].toInt() and 0xFF) or ((b[at + 1].toInt() and 0xFF) shl 8)

    /** The packet size asked for in bytes 1 and 2 of a command. */
    private fun chunkIn(cmd: ByteArray) = if (cmd.size >= 3) ((cmd[1].toInt() and 0xFF) or ((cmd[2].toInt() and 0xFF) shl 8)).coerceIn(17, 500) else 17

    private fun sendText(device: BluetoothDevice, type: Int, text: String, chunk: Int) {
        val bytes = text.toByteArray()
        var seq = 0
        for (p in bytes.indices step chunk) if (!frame(device, type, seq++, bytes.copyOfRange(p, minOf(p + chunk, bytes.size)))) return
        val crc = CRC32().apply { update(bytes) }
        frame(device, 0x11, seq, ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN).putInt(bytes.size).putInt(crc.value.toInt()).array())
    }

    /** Recording files the iPhone may fetch: files/rec/<session>/<file>.csv, named "<session>/<file>.csv". */
    private fun recFiles(): List<Pair<String, java.io.File>> {
        val root = java.io.File(ctx.filesDir, "rec")
        return root.listFiles { f -> f.isDirectory }.orEmpty().sortedBy { it.name }.flatMap { d ->
            d.listFiles { f -> f.isFile && f.name.endsWith(".csv") }.orEmpty().sortedBy { it.name }.map { "${d.name}/${it.name}" to it }
        }
    }

    private fun streamFile(device: BluetoothDevice, file: java.io.File, offset: Int, length: Int, requestedChunk: Int) {
        val chunk = if (requestedChunk in 17..500) requestedChunk else ((mtus[device.address] ?: 23) - 6).coerceAtLeast(17)
        log("streaming ${file.parentFile?.name}/${file.name}: $length bytes from $offset, chunk=$chunk")
        val crc = CRC32()
        val t0 = System.nanoTime()
        var seq = 0
        java.io.RandomAccessFile(file, "r").use { raf ->
            raf.seek(offset.toLong())
            var left = length
            val buf = ByteArray(chunk)
            while (left > 0) {
                val n = raf.read(buf, 0, minOf(chunk, left)); if (n <= 0) break
                val payload = buf.copyOf(n)
                crc.update(payload)
                if (!frame(device, 0x10, seq++, payload)) { log("transfer aborted"); return }
                left -= n
            }
        }
        val sent = length
        frame(device, 0x11, seq, ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN).putInt(sent).putInt(crc.value.toInt()).array())
        val s = (System.nanoTime() - t0) / 1e9
        log("sent $sent bytes in %.1fs (%.1f KB/s)".format(s, sent / 1024.0 / s.coerceAtLeast(0.001)))
    }

    /** Sends one notification and waits until the stack has actually sent it (simple flow control). */
    private fun frame(device: BluetoothDevice, type: Int, seq: Int, payload: ByteArray): Boolean {
        if (subscribed?.address != device.address) return false
        val buf = ByteBuffer.allocate(3 + payload.size).order(ByteOrder.LITTLE_ENDIAN).put(type.toByte()).putShort(seq.toShort()).put(payload).array()
        val srv = server ?: return false
        sent.drainPermits()
        val rc = srv.notifyCharacteristicChanged(device, dataChar, false, buf)
        if (rc != BluetoothGatt.GATT_SUCCESS) { log("notify rc=$rc"); return false }
        return sent.tryAcquire(2, TimeUnit.SECONDS)
    }
}
