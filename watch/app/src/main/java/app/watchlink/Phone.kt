package app.watchlink

import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.content.Context

/** The iPhone this watch belongs to, remembered so the watch can reconnect without any app on the iPhone. */
object Phone {
    private fun prefs(ctx: Context) = ctx.getSharedPreferences("watchlink", Context.MODE_PRIVATE)
    fun address(ctx: Context): String? = prefs(ctx).getString("phone", null)
    fun save(ctx: Context, address: String) = prefs(ctx).edit().putString("phone", address).apply()
    fun forget(ctx: Context) = prefs(ctx).edit().remove("phone").apply()

    /** The remembered iPhone, or null when there is none or its pairing was removed. */
    fun paired(ctx: Context, adapter: BluetoothAdapter): BluetoothDevice? {
        val address = address(ctx) ?: return null
        return runCatching { adapter.bondedDevices.firstOrNull { it.address == address } }.getOrNull()
    }
}

/** What the home screen shows while the watch waits to be found in the iPhone's Bluetooth settings. */
object Pairing {
    @Volatile var active = false
    @Volatile var name = ""
    @Volatile var error: String? = null
}

object Reconnect {
    /** After this many quick tries, Android waits for the iPhone in the background, which uses little power. */
    const val QUICK_TRIES = 6
    /** The iPhone changes its Bluetooth address regularly, and a background wait can miss that, so it is restarted this often. */
    const val BACKGROUND_RESTART_MS = 15 * 60_000L

    /** 1 s, 2 s, 4 s ... up to one minute. */
    fun delayMs(attempt: Int): Long = minOf(1000L shl attempt.coerceIn(0, 6), 60_000L)
    fun inBackground(attempt: Int) = attempt >= QUICK_TRIES

    enum class Found { IPHONE, LOOK_AGAIN, OTHER }
    /** After this many looks without an iPhone service, a new connection is opened. */
    const val LOOKS = 8

    /**
     * What a list of Bluetooth services says about a device. Right after a connection the list can come back empty,
     * and the remembered iPhone has shown its services before, so neither is proof of another device.
     */
    fun judge(apple: Boolean, services: Int, remembered: Boolean) =
        if (apple) Found.IPHONE else if (remembered || services == 0) Found.LOOK_AGAIN else Found.OTHER
    fun lookMs(look: Int): Long = minOf(delayMs(look), 15_000L)
}
