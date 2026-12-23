package app.watchlink

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.SystemClock
import androidx.health.services.client.HealthServices
import androidx.health.services.client.PassiveListenerService
import androidx.health.services.client.data.DataPointContainer
import androidx.health.services.client.data.DataType
import androidx.health.services.client.data.PassiveListenerConfig
import com.google.common.util.concurrent.FutureCallback
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.MoreExecutors
import java.io.File
import java.time.Instant

/** Asks Wear OS for heart rate and steps in the background. The system collects and batches them, so nothing here stays awake. */
object Health {
    fun store(ctx: Context) = HealthStore(File(ctx.filesDir, "rec"))

    private fun granted(ctx: Context, permission: String) = ctx.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    fun register(ctx: Context) {
        val app = ctx.applicationContext
        val types = buildSet<DataType<*, *>> {
            if (granted(app, Manifest.permission.BODY_SENSORS)) add(DataType.HEART_RATE_BPM)
            if (granted(app, Manifest.permission.ACTIVITY_RECOGNITION)) add(DataType.STEPS)
        }
        if (types.isEmpty()) { LinkLog.log("health: no permission yet"); return }
        val config = PassiveListenerConfig.builder().setDataTypes(types).build()
        val result = HealthServices.getClient(app).passiveMonitoringClient.setPassiveListenerServiceAsync(HealthService::class.java, config)
        Futures.addCallback(result, object : FutureCallback<Void?> {
            override fun onSuccess(r: Void?) = LinkLog.log("health: collecting ${types.joinToString { it.name }}")
            override fun onFailure(t: Throwable) = LinkLog.log("health: could not start: $t")
        }, MoreExecutors.directExecutor())
    }

    private val pending = StringBuilder()

    /** The iPhone's list of what it holds, in ordered pieces: flag bit 0 starts a list, bit 1 ends it. */
    fun receiveAck(ctx: Context, flag: Int, text: String) {
        if (flag and 1 != 0) pending.setLength(0)
        pending.append(text)
        if (flag and 2 == 0) return
        val acked = pending.lines().mapNotNull { l -> l.split(',').takeIf { it.size == 2 }?.let { p -> p[1].toLongOrNull()?.let { p[0] to it } } }.toMap()
        store(ctx).prune(acked)
    }
}

class HealthService : PassiveListenerService() {
    override fun onNewDataPointsReceived(dataPoints: DataPointContainer) {
        LinkLog.init(this)
        val boot = Instant.ofEpochMilli(System.currentTimeMillis() - SystemClock.elapsedRealtime())
        val store = Health.store(this)
        val heart = dataPoints.getData(DataType.HEART_RATE_BPM).map { HealthStore.Heart(it.getTimeInstant(boot).toEpochMilli(), it.value) }
        val steps = dataPoints.getData(DataType.STEPS).map {
            HealthStore.Steps(it.getStartInstant(boot).toEpochMilli(), it.getEndInstant(boot).toEpochMilli(), it.value)
        }
        store.addHeart(heart)
        store.addSteps(steps)
        // A bpm of 0 means the watch is not on a wrist.
        if (heart.any { it.bpm > 0 }) Seen.mark(this, "hr.csv")
        if (steps.any { it.count > 0 }) Seen.mark(this, "steps.csv")
    }

    override fun onPermissionLost() { LinkLog.init(this); LinkLog.log("health: permission was taken away") }
}
