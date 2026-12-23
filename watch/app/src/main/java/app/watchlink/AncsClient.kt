package app.watchlink

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothProfile
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.UUID
import app.watchlink.tiles.MusicTileService

/**
 * The watch as a client of the iPhone's two Apple Bluetooth services, over one GATT connection:
 *  - ANCS (notifications and calls): subscribe, fetch attributes, show on the watch, run positive/negative actions.
 *  - AMS (media): track info and playback state become a MediaSession; transport buttons become Remote Commands.
 * Identifiers and formats are from Apple's specifications (see docs/PROTOCOL.md). The watch must be bonded to the iPhone, and
 * "Share System Notifications" must be on for it in iOS Settings > Bluetooth.
 * All GATT writes go through one queue, because Android allows a single operation in flight.
 */
class AncsClient(private val ctx: Context, private val log: (String) -> Unit) {
    companion object {
        val ANCS: UUID = UUID.fromString("7905F431-B5CE-4E99-A40F-4B1E122D00D0")
        /** Services only Apple devices offer: notifications, media, and Continuity, which is there even when sharing is off. */
        private val IPHONE_SERVICES get() = listOf(ANCS, AMS, UUID.fromString("D0611E78-BBB4-4591-A5F8-487910AE4366"))
        private val NOTIFICATION_SOURCE: UUID = UUID.fromString("9FBF120D-6301-42D9-8C58-25E699A21DBD")
        private val CONTROL_POINT: UUID = UUID.fromString("69D1D8F3-45E1-49A8-9821-9BBDFDAAD9D9")
        private val DATA_SOURCE: UUID = UUID.fromString("22EAC6E9-24D6-4BB5-BE44-B36ACE7C7BFB")
        private val AMS: UUID = UUID.fromString("89D3502B-0F36-433A-8EF4-C502AD55F8DC")
        private val REMOTE_COMMAND: UUID = UUID.fromString("9B3C81D8-57B1-4A8A-B8DF-0E56F7CA51C2")
        private val ENTITY_UPDATE: UUID = UUID.fromString("2F7CABCE-808D-411F-9A0C-BB92BA96C102")
        private val ENTITY_ATTRIBUTE: UUID = UUID.fromString("C6B2F38C-23AB-46D8-A6AB-A3A870BBD5D7")
        private val CCCD: UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")
        private const val CATEGORY_MISSED_CALL = 2
        private const val CATEGORY_CALL_IN_PROGRESS = 12   // not in Apple's list; seen while a call is going on
        private const val CHANNEL = "ancs2"
        private const val QUIET_CHANNEL = "ancs_quiet"
        private const val MEDIA_CHANNEL = "media"
        private const val CALL_CHANNEL = "calls"
        private const val MAX_SHOWN = 20             // Android refuses more than 50 per app
        private const val PROBE_APP = "com.apple.MobileSMS"
        private const val LATEST = "latest date"
        private const val SUBSCRIBE_CHECK_MS = 20_000L
        private const val RESTART_PAUSE_MS = 10_000L

        // AMS RemoteCommandID values (Apple AMS spec, Appendix Table A-1)
        const val CMD_PLAY = 0; const val CMD_PAUSE = 1; const val CMD_TOGGLE = 2; const val CMD_NEXT = 3; const val CMD_PREVIOUS = 4
        const val CMD_VOLUME_UP = 5; const val CMD_VOLUME_DOWN = 6

        @Volatile var current: AncsClient? = null

        private val APP_NAMES = mapOf(
            "net.whatsapp.WhatsApp" to "WhatsApp", "com.apple.MobileSMS" to "Messages", "com.apple.mobilephone" to "Phone",
            "com.apple.facetime" to "FaceTime", "com.apple.mobilemail" to "Mail", "com.google.Gmail" to "Gmail",
            "com.burbn.instagram" to "Instagram", "ph.telegra.Telegraph" to "Telegram", "com.apple.mobilecal" to "Calendar",
        )
    }

    private var gatt: BluetoothGatt? = null
    private var control: BluetoothGattCharacteristic? = null
    private var remote: BluetoothGattCharacteristic? = null
    private var entityAttribute: BluetoothGattCharacteristic? = null
    private val readQueue = ArrayDeque<Pair<Int, Int>>()   // (entity, attribute) for each outstanding Entity Attribute read, in order
    private var lastTrackRead = 0L
    private val rx = ByteArrayOutputStream()

    // One GATT operation at a time.
    private val ops = ArrayDeque<() -> Boolean>()
    private var busy = false

    /** Pending ANCS Control Point requests: (isAppRequest, uid, bundle id). One response outstanding at a time. */
    private class Request(val app: Boolean, val uid: Long, val bundle: String, val old: Boolean = false)
    private val queue = ArrayDeque<Request>()
    private val watchdog = android.os.Handler(android.os.Looper.getMainLooper())
    private val retried = HashSet<Long>()
    private var requestTimeout = Runnable {}
    private var lastDevice: BluetoothDevice? = null
    private var misses = 0

    private val meta = java.util.concurrent.ConcurrentHashMap<Long, IntArray>()   // uid -> [eventFlags, categoryId]
    private val catchUp = CatchUp()
    private var lastSeen: String? = null            // date of the newest notification before this connection
    private var missedAlerted = false
    private var inFlight: Request? = null
    private var ready = false
    private val prefs = ctx.getSharedPreferences("ancs-apps", Context.MODE_PRIVATE)
    private val asked = HashSet<String>()
    private val nm = ctx.getSystemService(NotificationManager::class.java)

    // Media state
    private var session: MediaSession? = null
    private var title = ""; private var artist = ""; private var album = ""; private var durationMs = 0L
    private var playState = PlaybackState.STATE_NONE; private var rate = 1f; private var positionMs = 0L

    init {
        current = this
        // Channel settings cannot change once created, so the old silent "ancs" channel is replaced by new ones.
        nm.deleteNotificationChannel("ancs")
        nm.createNotificationChannel(NotificationChannel(CHANNEL, "iPhone notifications", NotificationManager.IMPORTANCE_HIGH).apply {
            enableVibration(true); vibrationPattern = longArrayOf(0, 180, 90, 180)
        })
        nm.createNotificationChannel(NotificationChannel(QUIET_CHANNEL, "iPhone notifications (silent ones)", NotificationManager.IMPORTANCE_LOW))
        nm.createNotificationChannel(NotificationChannel(MEDIA_CHANNEL, "Now playing", NotificationManager.IMPORTANCE_LOW))
        if (!prefs.getBoolean("flood cleared", false)) {
            // Version 0.1.7 could fill the watch with old notifications. This only clears them here, not on the iPhone.
            shown().forEach { nm.cancel(it.id) }
            prefs.edit().putBoolean("flood cleared", true).apply()
        }
        nm.createNotificationChannel(NotificationChannel(CALL_CHANNEL, "Incoming calls", NotificationManager.IMPORTANCE_HIGH))
    }

    /** The iPhone's notifications on the watch now, oldest first, without calls and music. */
    private fun shown() = nm.activeNotifications.filter { it.notification.channelId == CHANNEL || it.notification.channelId == QUIET_CHANNEL }.sortedBy { it.postTime }

    // ---------------------------------------------------------------- connection

    private val adapter = ctx.getSystemService(android.bluetooth.BluetoothManager::class.java).adapter
    private val main = android.os.Handler(android.os.Looper.getMainLooper())
    private val notIphones = HashSet<String>()      // paired devices that turned out to be something else, such as an Android phone
    private var pending: BluetoothDevice? = null    // connected to us while another device was still being checked
    private var linkUp = false
    private var waiting = false                     // the open client is a background wait, not a direct attempt
    private var refreshed = false                   // the iPhone's services were already looked up afresh on this link
    private var attempt = 0
    private var stopped = false
    private var restartedAt = 0L
    private var checkMs = SUBSCRIBE_CHECK_MS        // grows while subscribing keeps failing, so a hopeless link is not restarted all day

    /** Called when a paired device has connected to the watch, so a direct connection is quick. */
    @Synchronized fun connect(device: BluetoothDevice) {
        if (stopped || device.address in notIphones) return
        if (gatt != null) {
            if (device.address != lastDevice?.address) { pending = device; return }
            // A background wait normally notices by itself that the iPhone is here. Step in only when it doesn't.
            if (!linkUp && waiting) { main.removeCallbacks(hurry); main.postDelayed(hurry, 3000) }
            return
        }
        open(device, background = false)
    }
    private val hurry = Runnable {
        synchronized(this@AncsClient) { val d = lastDevice; if (!stopped && !linkUp && waiting && d != null) { close(); open(d, background = false) } }
    }

    /** Connects to the remembered iPhone. No app is needed on the iPhone for this. */
    @Synchronized fun reconnect() {
        main.removeCallbacks(reconnectTask)
        if (stopped || linkUp) return
        val device = Phone.paired(ctx, adapter) ?: return
        close()
        val background = Reconnect.inBackground(attempt)
        attempt++
        open(device, background)
        if (background) main.postDelayed(reconnectTask, Reconnect.BACKGROUND_RESTART_MS)
    }
    private val reconnectTask = Runnable { reconnect() }

    private fun open(device: BluetoothDevice, background: Boolean) {
        lastDevice = device
        waiting = background
        log("ANCS: connecting to the iPhone (bond=${device.bondState}${if (background) ", in the background" else ""})")
        gatt = device.connectGatt(ctx, background, callback, BluetoothDevice.TRANSPORT_LE)
    }

    /** Ends the connection for good; a new client is made when the service starts again. */
    @Synchronized fun shutdown() { stopped = true; main.removeCallbacksAndMessages(null); close() }

    /** iOS shows its notification service only to accessories the user allows, and Android caches the old list, so look again. */
    private fun rediscover(g: BluetoothGatt) {
        synchronized(ops) { ops.clear(); busy = false }
        dropCache(g)
        look(500)
    }

    /** Not a public call. When Android refuses it, the plain lookup still runs. */
    private fun dropCache(g: BluetoothGatt) { runCatching { BluetoothGatt::class.java.getMethod("refresh").invoke(g) } }

    /** Asks for the iPhone's services after [ms]. A newer call replaces one still waiting. */
    private fun look(ms: Long) { main.removeCallbacks(lookNow); main.postDelayed(lookNow, ms) }
    private val lookNow = Runnable { gatt?.let { if (linkUp) { if (looks > 1) dropCache(it); it.discoverServices() } } }
    private var looks = 0                           // looks in a row that found no iPhone service
    private val lookAgain = Runnable { gatt?.let { if (linkUp && !NowPlaying.notifications) rediscover(it) } }

    @Synchronized fun close() {
        runCatching { gatt?.close() }
        linkUp = false; refreshed = false; looks = 0; main.removeCallbacks(lookNow); NowPlaying.notifications = false
        main.removeCallbacks(lookAgain); main.removeCallbacks(readOld); main.removeCallbacks(checkSubscribed)
        gatt = null; control = null; remote = null; entityAttribute = null; inFlight = null; ready = false; busy = false
        readQueue.clear()
        NowPlaying.connected = false; NowPlaying.playing = false
        ops.clear(); queue.clear()
        session?.isActive = false
        // Without the link the end of a call can't be heard about, so don't leave one ringing. The ids are only valid per connection.
        meta.forEach { (uid, m) -> if (m[1] == 1) nm.cancel(uid.toInt()) }
        meta.clear()
        nm.cancel(7001)
    }

    /** Starts the notification session over, for the iPhone app's repair button. */
    fun restart() {
        // A second tap while the first is still setting up would break it.
        val now = android.os.SystemClock.elapsedRealtime()
        synchronized(this) {
            if (restartedAt != 0L && now - restartedAt < RESTART_PAUSE_MS) return log("ANCS: already starting over")
            restartedAt = now
        }
        log("ANCS: starting over on request")
        reopen()
    }

    private fun reopen() {
        val d = synchronized(this) { lastDevice.also { close() } }
        if (d != null) watchdog.postDelayed({ connect(d) }, 1500) else reconnect()
    }

    /** Android can get stuck and refuse every request on a link that looks fine. Only a new connection helps then. */
    private val checkSubscribed = Runnable {
        if (linkUp && !NowPlaying.notifications && control != null) {
            log("ANCS: still not subscribed, starting over")
            checkMs = minOf(checkMs * 2, 600_000L)
            reopen()
        }
    }

    /**
     * Asks the iPhone something harmless. A session can go silent while the link still looks connected; two unanswered
     * questions in a row make [pump] open a fresh one.
     */
    fun probe() {
        val g = gatt ?: return
        if (!ready || !NowPlaying.notifications) return
        synchronized(queue) { if (queue.isEmpty() && inFlight == null) queue.addLast(Request(true, 0, PROBE_APP)) else return }
        pump(g)
    }

    private fun submit(op: () -> Boolean) { synchronized(ops) { ops.addLast(op); drain() } }
    private fun drain() {
        if (busy) return
        val op = ops.removeFirstOrNull() ?: return
        busy = true
        val seq = ++opSeq
        // A Bluetooth operation whose callback never arrives would otherwise block every later one.
        watchdog.postDelayed({ synchronized(ops) { if (busy && opSeq == seq) { log("ANCS: a Bluetooth operation never finished, unblocking"); busy = false; drain() } } }, 3000)
        // An operation that throws must not leave the queue marked busy.
        if (!runCatching(op).onFailure { log("ANCS: a step failed: $it") }.getOrDefault(false)) { busy = false; drain() }
    }
    private var opSeq = 0
    private fun opDone() { synchronized(ops) { busy = false; drain() } }

    private fun write(c: BluetoothGattCharacteristic, bytes: ByteArray) = submit {
        val rc = gatt?.writeCharacteristic(c, bytes, BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT)
        if (rc != 0) log("ANCS: write rc=$rc")
        rc == 0
    }

    private fun subscribeTo(c: BluetoothGattCharacteristic) = submit {
        val g = gatt ?: return@submit false
        g.setCharacteristicNotification(c, true)
        val d = c.getDescriptor(CCCD) ?: return@submit false
        g.writeDescriptor(d, BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE) == 0
    }

    private fun registerMedia(eu: BluetoothGattCharacteristic) {
        write(eu, byteArrayOf(0, 0, 1, 2))          // Player: name, playback info, volume
        write(eu, byteArrayOf(1, 0, 1, 2, 3))       // Queue: index, count, shuffle, repeat
        write(eu, byteArrayOf(2, 0, 1, 2, 3))       // Track: artist, album, title, duration
    }

    private val callback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(g: BluetoothGatt, status: Int, newState: Int) {
            if (g !== gatt) { runCatching { g.close() }; return }
            log("ANCS: gatt state=$newState status=$status")
            if (newState == BluetoothProfile.STATE_CONNECTED) { linkUp = true; main.removeCallbacks(reconnectTask); g.requestMtu(185) }
            else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                close()
                main.removeCallbacks(reconnectTask)
                if (!stopped) main.postDelayed(reconnectTask, Reconnect.delayMs(attempt))
            }
        }

        override fun onMtuChanged(g: BluetoothGatt, mtu: Int, status: Int) { log("ANCS: mtu=$mtu"); if (looks == 0) look(0) }

        override fun onServicesDiscovered(g: BluetoothGatt, status: Int) {
            log("ANCS: services found: " + g.services.joinToString { it.uuid.toString().take(8) })
            if (g !== gatt) return
            val found = Reconnect.judge(IPHONE_SERVICES.any { g.getService(it) != null }, g.services.size, g.device.address == Phone.address(ctx))
            if (found == Reconnect.Found.LOOK_AGAIN) {
                if (looks >= Reconnect.LOOKS) {
                    log("ANCS: the iPhone still shows no services, connecting again")
                    synchronized(this@AncsClient) { close(); if (!stopped) main.postDelayed(reconnectTask, Reconnect.delayMs(attempt)) }
                } else {
                    val wait = Reconnect.lookMs(looks++)
                    log("ANCS: no iPhone services yet, looking again in $wait ms")
                    look(wait)
                }
                return
            }
            looks = 0; main.removeCallbacks(lookNow)
            if (found == Reconnect.Found.OTHER) {
                log("ANCS: this device is not an iPhone, leaving it alone")
                val next = synchronized(this@AncsClient) { notIphones.add(g.device.address); close(); pending.also { pending = null } }
                if (next != null) connect(next) else if (!stopped) main.postDelayed(reconnectTask, Reconnect.delayMs(attempt))
                return
            }
            if (g.device.bondState == BluetoothDevice.BOND_BONDED) Phone.save(ctx, g.device.address)
            attempt = 0
            val ancs = g.getService(ANCS)
            NowPlaying.notifications = false        // until the iPhone has confirmed the subscription
            main.removeCallbacks(lookAgain); main.removeCallbacks(checkSubscribed)
            if (ancs == null) main.postDelayed(lookAgain, 60_000)
            if (ancs == null) log("ANCS: service NOT available. Open iPhone Settings > Bluetooth, tap (i) next to this watch, and turn on Share System Notifications.")
            else {
                control = ancs.getCharacteristic(CONTROL_POINT)
                main.postDelayed(checkSubscribed, checkMs)
                // The spec says to subscribe to Data Source first, then Notification Source.
                ancs.getCharacteristic(DATA_SOURCE)?.let { subscribeTo(it) }
                submit { lastSeen = prefs.getString(LATEST, null); missedAlerted = false; catchUp.start(android.os.SystemClock.elapsedRealtime()); false }
                ancs.getCharacteristic(NOTIFICATION_SOURCE)?.let { subscribeTo(it) }
            }
            g.getService(AMS)?.let { ams ->
                remote = ams.getCharacteristic(REMOTE_COMMAND)
                // The spec requires subscribing to Entity Update before writing to it.
                ams.getCharacteristic(ENTITY_UPDATE)?.let { eu ->
                    subscribeTo(eu)
                    registerMedia(eu)
                    // The iPhone may ignore early registrations; repeat once the link has settled.
                    // By then this connection may have been replaced, and its characteristics must not be used on the new one.
                    main.postDelayed({ if (g === gatt) { log("AMS: registering again"); registerMedia(eu) } }, 4000)
                }
                entityAttribute = ams.getCharacteristic(ENTITY_ATTRIBUTE)
                // The iPhone does not push track changes to us, so ask for them directly once the link has settled and after each playback change.
                main.postDelayed({ if (g === gatt) refreshTrack() }, 3000)
            } ?: log("AMS: media service not found")
            submit { ready = true; NowPlaying.connected = true; runCatching { MusicTileService.refresh(ctx) }; log(if (NowPlaying.notifications) "ANCS: subscribed. Waiting for iPhone notifications and media." else "ANCS: set up, but not subscribed to notifications"); pump(g); false }
        }

        /** iOS publishes ANCS only once Share System Notifications is on, so look again when it says its services changed. */
        override fun onServiceChanged(g: BluetoothGatt) { log("ANCS: the iPhone's services changed"); if (control == null && looks == 0) look(500) }

        override fun onDescriptorWrite(g: BluetoothGatt, d: BluetoothGattDescriptor, status: Int) {
            log("ANCS: subscribe ${d.characteristic.uuid.toString().take(8)} status=$status")
            if (g !== gatt) return
            if (status == BluetoothGatt.GATT_SUCCESS && d.characteristic.uuid == NOTIFICATION_SOURCE) {
                NowPlaying.notifications = true
                checkMs = SUBSCRIBE_CHECK_MS
                main.removeCallbacks(checkSubscribed)
            }
            if (status != BluetoothGatt.GATT_SUCCESS && d.characteristic.uuid == NOTIFICATION_SOURCE) {
                // Usually an outdated list of services, for example after the iPhone restarted.
                NowPlaying.notifications = false
                if (!refreshed) { refreshed = true; rediscover(g); return }
                main.removeCallbacks(lookAgain); main.postDelayed(lookAgain, 60_000)
            }
            opDone()
        }

        override fun onCharacteristicRead(g: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray, status: Int) {
            val which = readQueue.removeFirstOrNull()
            if (which != null && status == BluetoothGatt.GATT_SUCCESS) applyEntity(which.first, which.second, String(value, Charsets.UTF_8))
            else if (status != 0xA2) log("AMS: read of ${which ?: "?"} failed status=$status")   // 0xA2 just means the attribute is empty
            opDone()
        }

        override fun onCharacteristicWrite(g: BluetoothGatt, c: BluetoothGattCharacteristic, status: Int) {
            if (c.uuid == ENTITY_UPDATE || c.uuid == ENTITY_ATTRIBUTE) log("AMS: write to ${c.uuid.toString().take(8)} status=$status")
            if (c.uuid == CONTROL_POINT) log("ANCS: control point write status=$status")
            if (status != BluetoothGatt.GATT_SUCCESS) {
                log("ANCS: write to ${c.uuid.toString().take(8)} status=$status")
                if (c.uuid == CONTROL_POINT) { inFlight = null; watchdog.removeCallbacks(requestTimeout) }
            }
            opDone()
            // For example a notification that was already gone: carry on with the next one.
            if (status != BluetoothGatt.GATT_SUCCESS && c.uuid == CONTROL_POINT) pump(g)
        }

        override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray) {
            when (c.uuid) {
                NOTIFICATION_SOURCE -> onEvent(g, value)
                DATA_SOURCE -> { log("ANCS: data source ${value.size} bytes"); onData(g, value) }
                ENTITY_UPDATE -> onEntityUpdate(value)
                REMOTE_COMMAND -> log("AMS: supported commands ${value.joinToString { (it.toInt() and 0xFF).toString() }}")
            }
        }
    }

    // ---------------------------------------------------------------- notifications and calls (ANCS)

    /** ActionID 0 = positive (for example Answer), 1 = negative (for example Decline). */
    fun perform(uid: Long, action: Int) {
        val c = control ?: return
        write(c, ByteBuffer.allocate(6).order(ByteOrder.LITTLE_ENDIAN).put(2).putInt(uid.toInt()).put(action.toByte()).array())
        log("ANCS: action $action on $uid")
    }

    private fun onEvent(g: BluetoothGatt, v: ByteArray) {
        if (v.size < 8) return
        val event = v[0].toInt() and 0xFF
        val flags = v[1].toInt() and 0xFF
        val category = v[2].toInt() and 0xFF
        val uid = ByteBuffer.wrap(v, 4, 4).order(ByteOrder.LITTLE_ENDIAN).int.toLong() and 0xFFFFFFFFL
        log("ANCS: event=$event flags=$flags category=$category uid=$uid")
        when (event) {
            0, 1 -> {
                if (category == CATEGORY_CALL_IN_PROGRESS) return   // the watch's phone app already shows it
                meta[uid] = intArrayOf(flags, category)
                catchUp.arrived(android.os.SystemClock.elapsedRealtime())
                // A ringing call is never old news, unless the iPhone says so.
                val old = catchUp.isOld(android.os.SystemClock.elapsedRealtime(), flags and 4 != 0) && !(category == 1 && flags and 4 == 0)
                if (old) { catchUp.add(uid); main.removeCallbacks(readOld); main.postDelayed(readOld, CatchUp.GAP_MS) }
                else {
                    // New ones go ahead of old ones that are still waiting.
                    synchronized(queue) { val i = queue.indexOfFirst { it.old }; queue.add(if (i < 0) queue.size else i, Request(false, uid, "")) }
                    pump(g)
                }
            }
            2 -> { nm.cancel(uid.toInt()); meta.remove(uid); if (CallActivity.uid == uid) CallActivity.current?.finish() }
        }
    }

    /** False once the iPhone has removed the notification, which for a call means it was answered, declined or missed. */
    fun isActive(uid: Long) = meta.containsKey(uid)

    /** Once the first burst is over, reads the newest of it: for the Messages screen, and to alert for what was missed. */
    private val readOld = Runnable {
        val ids = catchUp.take()
        log("ANCS: reading ${ids.size} notifications from before this connection")
        synchronized(queue) { ids.forEach { queue.addLast(Request(false, it, "", old = true)) } }
        gatt?.let { pump(it) }
    }

    private fun pump(g: BluetoothGatt) {
        if (!ready) return
        // Skip notifications the iPhone removed while they waited, such as an ended call.
        val c = control ?: return
        val req = synchronized(queue) {
            if (inFlight != null) return
            while (queue.firstOrNull()?.let { !it.app && !meta.containsKey(it.uid) } == true) queue.removeFirst()
            (queue.removeFirstOrNull() ?: return).also { inFlight = it; rx.reset() }
        }
        // If the iPhone's reply never completes, give up on this request so later notifications are not stuck behind it.
        watchdog.removeCallbacks(requestTimeout)
        requestTimeout = Runnable {
            if (inFlight === req) {
                log("ANCS: no reply for ${if (req.app) "app " + req.bundle else "notification " + req.uid}, moving on")
                inFlight = null
                if (!req.app && retried.add(req.uid)) synchronized(queue) { queue.addFirst(req) }   // one retry
                else if (req.app && req.bundle == PROBE_APP && misses == 0) synchronized(queue) { queue.addFirst(req) }
                if (++misses >= 2) {
                    // The session with the iPhone has gone stale (it can after several reconnects): open a fresh one.
                    log("ANCS: the session looks stale, reconnecting")
                    Events.record(ctx, "alerts", "stale")
                    misses = 0
                    reopen()
                } else gatt?.let { pump(it) }
            }
        }
        watchdog.postDelayed(requestTimeout, 4000)
        val bytes = if (req.app) {
            val id = req.bundle.toByteArray(Charsets.UTF_8)
            ByteBuffer.allocate(id.size + 3).put(1).put(id).put(0).put(0).array()   // Get App Attributes: display name
        } else {
            val bb = ByteBuffer.allocate(24).order(ByteOrder.LITTLE_ENDIAN)
            bb.put(0).putInt(req.uid.toInt())
            bb.put(0)                                   // AppIdentifier
            bb.put(1).putShort(100)                     // Title, max 100 bytes
            bb.put(2).putShort(100)                     // Subtitle
            bb.put(3).putShort(300)                     // Message
            bb.put(5); bb.put(6); bb.put(7)             // Date, PositiveActionLabel, NegativeActionLabel
            bb.array().copyOf(bb.position())
        }
        write(c, bytes)
    }

    private fun onData(g: BluetoothGatt, v: ByteArray) {
        rx.write(v)
        val b = rx.toByteArray()
        val req = inFlight ?: return
        if (req.app) return onAppData(g, b, req)
        if (b.size < 5 || b[0].toInt() != 0) return
        val uid = ByteBuffer.wrap(b, 1, 4).order(ByteOrder.LITTLE_ENDIAN).int.toLong() and 0xFFFFFFFFL
        var p = 5
        val attrs = HashMap<Int, String>()
        while (p + 3 <= b.size) {
            val id = b[p].toInt() and 0xFF
            val len = (b[p + 1].toInt() and 0xFF) or ((b[p + 2].toInt() and 0xFF) shl 8)
            if (p + 3 + len > b.size) return          // more fragments to come
            attrs[id] = String(b, p + 3, len, Charsets.UTF_8)
            p += 3 + len
        }
        if (attrs.size < 6) return                    // wait until every requested attribute has arrived
        inFlight = null
        watchdog.removeCallbacks(requestTimeout)
        misses = 0
        val date = attrs[5].orEmpty()
        val newest = prefs.getString(LATEST, "").orEmpty()
        // The iPhone can also send its whole list again in the middle of a connection, unmarked. Its dates give those away.
        val again = !req.old && meta[uid]?.get(1) != 1 && catchUp.isRepeat(android.os.SystemClock.elapsedRealtime(), date, newest)
        remember(uid, attrs, req.old || again)
        if (again) log("ANCS: $uid was already shown, not repeating it")
        else if (!req.old) { deliver(uid, attrs); if (date > newest) prefs.edit().putString(LATEST, date).apply() }
        else {
            if (CatchUp.missed(date, lastSeen) && meta[uid]?.get(1) != 1) {
                // Arrived while the watch was away. One buzz is enough for all of them.
                deliver(uid, attrs, quiet = missedAlerted); missedAlerted = true
            }
            if (date > newest) prefs.edit().putString(LATEST, date).apply()
        }
        pump(g)
    }

    private fun onAppData(g: BluetoothGatt, b: ByteArray, req: Request) {
        if (b.isEmpty() || b[0].toInt() != 1) return
        val nul = (1 until b.size).firstOrNull { b[it].toInt() == 0 } ?: return
        val p = nul + 1
        if (p + 3 > b.size) return
        val len = (b[p + 1].toInt() and 0xFF) or ((b[p + 2].toInt() and 0xFF) shl 8)
        if (p + 3 + len > b.size) return
        val name = String(b, p + 3, len, Charsets.UTF_8)
        if (name.isNotEmpty()) { prefs.edit().putString(req.bundle, name).apply(); log("ANCS: app ${req.bundle} is called \"$name\"") }
        inFlight = null
        watchdog.removeCallbacks(requestTimeout)
        misses = 0
        Seen.mark(ctx, "reply")
        pump(g)
    }

    // ------------------------------------------------------------ app icons
    // iOS never sends an app's icon, only its bundle id. The icon is looked up once from Apple's public App Store
    // lookup service (no account or key) and kept on the watch; until then a letter badge stands in.

    private val iconDir by lazy { java.io.File(ctx.cacheDir, "icons").also { it.mkdirs() } }
    private val iconsTried = HashSet<String>()
    private fun iconFile(bundle: String) = java.io.File(iconDir, bundle.replace(Regex("[^A-Za-z0-9._-]"), "_") + ".png")

    private fun appIcon(bundle: String): android.graphics.Bitmap? =
        iconFile(bundle).takeIf { it.exists() }?.let { android.graphics.BitmapFactory.decodeFile(it.path) }

    private fun fetchIcon(bundle: String, done: () -> Unit) {
        if (!iconsTried.add(bundle)) return
        Thread {
            runCatching {
                val q = java.net.URL("https://itunes.apple.com/lookup?bundleId=" + java.net.URLEncoder.encode(bundle, "UTF-8"))
                val conn = (q.openConnection() as java.net.HttpURLConnection).apply { connectTimeout = 8000; readTimeout = 8000 }
                val url = org.json.JSONObject(conn.inputStream.bufferedReader().readText()).optJSONArray("results")
                    ?.optJSONObject(0)?.optString("artworkUrl100").orEmpty()
                if (url.isEmpty()) { log("ANCS: no App Store icon for $bundle"); return@runCatching }
                val bytes = (java.net.URL(url).openConnection() as java.net.HttpURLConnection).apply { connectTimeout = 8000; readTimeout = 8000 }.inputStream.readBytes()
                iconFile(bundle).writeBytes(bytes)
                log("ANCS: saved the icon for $bundle")
                watchdog.post(done)
            }.onFailure { log("ANCS: icon lookup for $bundle failed: ${it.javaClass.simpleName}"); iconsTried.remove(bundle) }
        }.start()
    }

    /** A round letter badge in a colour derived from the app's name, standing in for the app's icon, which iOS never sends. */
    private fun appAvatar(app: String): android.graphics.Bitmap {
        val size = 128
        val bmp = android.graphics.Bitmap.createBitmap(size, size, android.graphics.Bitmap.Config.ARGB_8888)
        val c = android.graphics.Canvas(bmp)
        val p = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG)
        p.color = android.graphics.Color.HSVToColor(floatArrayOf((app.hashCode().mod(360)).toFloat(), 0.55f, 0.75f))
        c.drawCircle(size / 2f, size / 2f, size / 2f, p)
        p.color = android.graphics.Color.WHITE; p.textSize = 64f; p.textAlign = android.graphics.Paint.Align.CENTER; p.isFakeBoldText = true
        c.drawText(app.firstOrNull()?.uppercase() ?: "i", size / 2f, size / 2f + 22f, p)
        return bmp
    }

    private fun appName(bundle: String): String {
        APP_NAMES[bundle]?.let { return it }
        prefs.getString(bundle, null)?.let { return it }
        if (bundle.isNotEmpty() && asked.add(bundle)) queue.addLast(Request(true, 0, bundle))   // learn it for next time
        return bundle.substringAfterLast('.').ifEmpty { "iPhone" }
    }

    /** Keeps messages for the Messages screen. Incoming calls go to the call history instead. */
    private fun remember(uid: Long, a: Map<Int, String>, old: Boolean) {
        val title = a[1].orEmpty()
        if (meta[uid]?.get(1) == 1) { if (!old) CallHistory.callerName = title; return }
        val app = appName(a[0].orEmpty())
        val now = System.currentTimeMillis()
        val time = if (!old) now else runCatching { java.text.SimpleDateFormat("yyyyMMdd'T'HHmmss", java.util.Locale.US).parse(a[5].orEmpty())!!.time }.getOrDefault(now)
        Recent.add(ctx, Recent.Item(minOf(time, now), app, title.ifEmpty { app },
            listOf(a[2].orEmpty(), a[3].orEmpty()).filter { it.isNotEmpty() }.joinToString("\n")), replace = old)
    }

    private fun deliver(uid: Long, a: Map<Int, String>, update: Boolean = false, checked: Boolean = false, quiet: Boolean = false) {
        val (flags, category) = meta[uid]?.let { it[0] to it[1] } ?: (0 to 0)
        if (category == 1 && !update && !checked && CallControl.audioLink(ctx)) {
            // With the hands-free link up, the watch's own phone app rings and carries the sound, but it hears about the call
            // later than we do: up to 2 seconds for a WhatsApp call. Keep checking, and only ring here when it doesn't get the call.
            val giveUp = android.os.SystemClock.elapsedRealtime() + 4000
            main.post(object : Runnable {
                override fun run() {
                    if (!isActive(uid)) return
                    if (CallControl.hasCall(ctx)) { log("call: the watch's own phone app is showing it"); Seen.mark(ctx, "call"); Events.record(ctx, "call", "phoneapp") }
                    else if (android.os.SystemClock.elapsedRealtime() < giveUp) main.postDelayed(this, 250)
                    else deliver(uid, a, checked = true)
                }
            })
            return
        }
        val app = appName(a[0].orEmpty())
        val bundle = a[0].orEmpty()
        SeenApps.add(ctx, bundle, app)
        if (!update) Seen.mark(ctx, if (category == 1) "call" else "alert")
        if (category != 1 && bundle in Rules.load(ctx).muted) { if (!update) Events.record(ctx, Events.kind(category), "muted"); return }
        log("ANCS: showing a notification from $app")
        if (!update && bundle.isNotEmpty() && !iconFile(bundle).exists()) fetchIcon(bundle) { if (meta.containsKey(uid)) deliver(uid, a, update = true, quiet = quiet) }
        val channel = if (category == 1) CALL_CHANNEL else if (quiet || Rules.quietNow(ctx) || !Alerts.buzz(flags, category, Alerts.allMessages(ctx))) QUIET_CHANNEL else CHANNEL
        val title = a[1].orEmpty().ifEmpty { app }
        val text = listOf(a[2].orEmpty(), a[3].orEmpty()).filter { it.isNotEmpty() }.joinToString("\n")   // subtitle + message
        val open = PendingIntent.getActivity(ctx, 0, Intent(ctx, RecentActivity::class.java), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val b = Notification.Builder(ctx, channel)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setLargeIcon(appIcon(bundle) ?: appAvatar(app))
            .setOnlyAlertOnce(update)   // swapping in the real icon later must not buzz again
            .setContentTitle(title)
            .setContentText(text.substringBefore('\n'))
            .setStyle(Notification.BigTextStyle().bigText(text.ifEmpty { title }))
            .setSubText(app)
            .setContentIntent(open)
            .setAutoCancel(true)
            .setShowWhen(true)
            .setGroup("$channel $app")   // without one Android adds its own summary alert
            .addExtras(android.os.Bundle().apply { putString("android.substName", app) })   // shows the iPhone app's name where the system allows it
            .setCategory(if (category == 1) Notification.CATEGORY_CALL else Notification.CATEGORY_MESSAGE)
        val missed = category == CATEGORY_MISSED_CALL
        fun action(id: Int, label: String): Notification.Action {
            if (missed && id == 0) {
                // Call back from the watch: opens the watch's own call screen, which dials and shows the call.
                val i = Intent(ctx, InCallActivity::class.java).putExtra("who", a[1].orEmpty()).putExtra("dial", true).putExtra("uid", uid)
                val pi = PendingIntent.getActivity(ctx, (uid.toInt() * 2) + id, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
                return Notification.Action.Builder(null, label, pi).build()
            }
            val i = Intent(ctx, AncsActionReceiver::class.java).putExtra("uid", uid).putExtra("action", id)
            val pi = PendingIntent.getBroadcast(ctx, (uid.toInt() * 2) + id, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            return Notification.Action.Builder(null, label, pi).build()
        }
        if (flags and 8 != 0) b.addAction(action(0, a[6].orEmpty().ifEmpty { "OK" }))
        if (flags and 16 != 0) b.addAction(action(1, a[7].orEmpty().ifEmpty { "Dismiss" }))
        if (category == 1) {
            // An incoming call gets a full-screen screen with big Answer and Decline buttons, even when the watch screen is off.
            val i = Intent(ctx, CallActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra("uid", uid).putExtra("caller", a[1].orEmpty().ifEmpty { a[3].orEmpty() }.ifEmpty { "Unknown" })
                .putExtra("detail", a[3].orEmpty().takeIf { it != a[1] }.orEmpty())
                .putExtra("pos", flags and 8 != 0).putExtra("neg", flags and 16 != 0)
                .putExtra("posLabel", a[6].orEmpty().ifEmpty { "Answer" }).putExtra("negLabel", a[7].orEmpty().ifEmpty { "Decline" })
            // Only the first time: the later icon update must not open the call screen again.
            if (!update) b.setFullScreenIntent(PendingIntent.getActivity(ctx, uid.toInt(), i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE), true)
            log("call: watch phone system has the call = ${CallControl.hasCall(ctx)}")
            log("ANCS: incoming call (answer=${flags and 8 != 0}, decline=${flags and 16 != 0})")
        }
        // Make room by taking the oldest off the watch. They stay on the iPhone and in the Messages screen.
        if (!update) shown().dropLast(MAX_SHOWN - 1).forEach { nm.cancel(it.id) }
        nm.notify(uid.toInt(), b.build())
        if (!update) Events.record(ctx, Events.kind(category), if (!nm.areNotificationsEnabled()) "blocked" else if (channel == QUIET_CHANNEL) "quiet" else "shown")
    }

    // ---------------------------------------------------------------- media (AMS)

    /** Sends a Remote Command to the iPhone's active player (see CMD_* constants). */
    fun mediaCommand(id: Int) {
        val c = remote ?: return log("AMS: no remote command characteristic")
        write(c, byteArrayOf(id.toByte()))
        log("AMS: command $id")
    }

    /** Reads the current track's title, artist, album and duration straight from the iPhone. */
    private fun refreshTrack() {
        val ea = entityAttribute ?: return
        lastTrackRead = System.currentTimeMillis()
        for (attr in intArrayOf(2, 0, 1, 3)) {       // title, artist, album, duration
            write(ea, byteArrayOf(2, attr.toByte()))
            submit { readQueue.addLast(2 to attr); gatt?.readCharacteristic(ea) == true }
        }
        submit { publishMedia(); false }
    }

    private fun onEntityUpdate(v: ByteArray) {
        if (v.size < 3) return
        Seen.mark(ctx, "media")
        val entity = v[0].toInt() and 0xFF
        val attr = v[1].toInt() and 0xFF
        val value = String(v, 3, v.size - 3, Charsets.UTF_8)
        log("AMS: entity=$entity attribute=$attr updated")
        if (v[2].toInt() and 1 != 0) log("AMS: value for entity $entity attribute $attr was truncated")
        applyEntity(entity, attr, value)
        publishMedia()
    }

    private fun applyEntity(entity: Int, attr: Int, value: String) {
        when (entity) {
            0 -> when (attr) {                       // Player
                1 -> { val before = playState; parsePlayback(value); if (before != playState || System.currentTimeMillis() - lastTrackRead > 8000) refreshTrack() }
                2 -> log("AMS: volume $value")
            }
            2 -> when (attr) {                       // Track
                0 -> artist = value
                1 -> album = value
                2 -> title = value
                3 -> durationMs = ((value.toFloatOrNull() ?: 0f) * 1000).toLong()
            }
        }
    }

    private fun parsePlayback(value: String) {
        val p = value.split(',')
        if (p.size < 3) return
        playState = when (p[0].toIntOrNull()) {
            0 -> PlaybackState.STATE_PAUSED; 1 -> PlaybackState.STATE_PLAYING
            2 -> PlaybackState.STATE_REWINDING; 3 -> PlaybackState.STATE_FAST_FORWARDING
            else -> PlaybackState.STATE_NONE
        }
        rate = p[1].toFloatOrNull() ?: 1f
        positionMs = ((p[2].toFloatOrNull() ?: 0f) * 1000).toLong()
        log("AMS: playback state=${p[0]} rate=${p[1]} elapsed=${p[2]}s")
    }

    private fun publishMedia() {
        NowPlaying.title = title; NowPlaying.artist = artist; NowPlaying.playing = playState == PlaybackState.STATE_PLAYING
        NowPlaying.connected = true
        NowPlaying.positionMs = positionMs; NowPlaying.durationMs = durationMs; NowPlaying.rate = rate
        NowPlaying.stamp = android.os.SystemClock.elapsedRealtime()
        runCatching { MusicTileService.refresh(ctx) }
        val s = session ?: MediaSession(ctx, "WatchLink").also { ms ->
            ms.setCallback(object : MediaSession.Callback() {
                override fun onPlay() = mediaCommand(CMD_PLAY)
                override fun onPause() = mediaCommand(CMD_PAUSE)
                override fun onSkipToNext() = mediaCommand(CMD_NEXT)
                override fun onSkipToPrevious() = mediaCommand(CMD_PREVIOUS)
            }, main)   // Bluetooth callbacks run on threads without a looper, so name one
            session = ms
        }
        s.setMetadata(MediaMetadata.Builder().putString(MediaMetadata.METADATA_KEY_TITLE, title)
            .putString(MediaMetadata.METADATA_KEY_ARTIST, artist).putString(MediaMetadata.METADATA_KEY_ALBUM, album)
            .putLong(MediaMetadata.METADATA_KEY_DURATION, durationMs).build())
        s.setPlaybackState(PlaybackState.Builder()
            .setActions(PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE or
                PlaybackState.ACTION_SKIP_TO_NEXT or PlaybackState.ACTION_SKIP_TO_PREVIOUS)
            .setState(playState, positionMs, rate).build())
        s.isActive = title.isNotEmpty() || playState != PlaybackState.STATE_NONE
        if (title.isEmpty()) return
        fun act(label: String, cmd: Int): Notification.Action {
            val i = Intent(ctx, AncsActionReceiver::class.java).putExtra("media", cmd)
            val pi = PendingIntent.getBroadcast(ctx, 9000 + cmd, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            return Notification.Action.Builder(null, label, pi).build()
        }
        val playing = playState == PlaybackState.STATE_PLAYING
        val n = Notification.Builder(ctx, MEDIA_CHANNEL)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(title).setContentText(listOf(artist, album).filter { it.isNotEmpty() }.joinToString(" · "))
            .setOngoing(playing)
            .addAction(act("Previous", CMD_PREVIOUS))
            .addAction(act(if (playing) "Pause" else "Play", if (playing) CMD_PAUSE else CMD_PLAY))
            .addAction(act("Next", CMD_NEXT))
            .setStyle(Notification.MediaStyle().setMediaSession(s.sessionToken).setShowActionsInCompactView(0, 1, 2))
            .build()
        nm.notify(7001, n)
    }
}

class AncsActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val client = AncsClient.current ?: return
        if (intent.hasExtra("media")) client.mediaCommand(intent.getIntExtra("media", 2))
        else client.perform(intent.getLongExtra("uid", 0), intent.getIntExtra("action", 0))
    }
}
