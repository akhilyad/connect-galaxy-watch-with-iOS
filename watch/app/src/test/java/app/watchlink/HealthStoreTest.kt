package app.watchlink

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.time.LocalDate

class HealthStoreTest {
    @get:Rule val tmp = TemporaryFolder()
    private var day = LocalDate.of(2026, 12, 22)
    private val store by lazy { HealthStore(tmp.root) { day } }
    private fun file(path: String) = File(tmp.root, path)

    @Test fun appendsAndSkipsUnusableReadings() {
        store.addHeart(listOf(HealthStore.Heart(1000, 72.0), HealthStore.Heart(2000, 0.0)))
        store.addHeart(listOf(HealthStore.Heart(3000, 80.5)))
        store.addSteps(listOf(HealthStore.Steps(1000, 2000, 12), HealthStore.Steps(2000, 3000, 0)))
        assertEquals("1000,72.0\n3000,80.5\n", file("20261222/hr.csv").readText())
        assertEquals("1000,2000,12\n", file("20261222/steps.csv").readText())
    }

    @Test fun readsTodaysNumbersForTheTile() {
        assertEquals(null, store.stepsToday()); assertEquals(null, store.lastHeart())
        val t = day.atStartOfDay(java.time.ZoneId.systemDefault()).toInstant().toEpochMilli()
        store.addSteps(listOf(HealthStore.Steps(t - 5000, t - 1000, 90), HealthStore.Steps(t, t + 1000, 12), HealthStore.Steps(t + 1000, t + 2000, 30)))
        store.addHeart(listOf(HealthStore.Heart(t, 72.0), HealthStore.Heart(t + 1, 80.5)))
        assertEquals(42L, store.stepsToday())
        assertEquals(81, store.lastHeart(t + 60_000)); assertEquals(null, store.lastHeart(t + 1 + 30 * 60_000))
    }

    @Test fun keepsTodayEvenWhenConfirmed() {
        store.addHeart(listOf(HealthStore.Heart(1000, 72.0)))
        store.prune(mapOf("20261222/hr.csv" to file("20261222/hr.csv").length()))
        assertTrue(file("20261222/hr.csv").exists())
    }

    @Test fun deletesAPastDayOnlyWhenEveryByteIsConfirmed() {
        store.addHeart(listOf(HealthStore.Heart(1000, 72.0)))
        val size = file("20261222/hr.csv").length()
        day = day.plusDays(1)
        store.prune(mapOf("20261222/hr.csv" to size - 1))
        assertTrue(file("20261222/hr.csv").exists())
        store.prune(mapOf("20261222/hr.csv" to size))
        assertFalse(file("20261222").exists())
    }

    @Test fun dropsUnconfirmedDataAfterTwoWeeks() {
        store.addHeart(listOf(HealthStore.Heart(1000, 72.0)))
        day = day.plusDays(14); store.prune(emptyMap())
        assertTrue(file("20261222/hr.csv").exists())
        day = day.plusDays(1); store.prune(emptyMap())
        assertFalse(file("20261222").exists())
    }
}
