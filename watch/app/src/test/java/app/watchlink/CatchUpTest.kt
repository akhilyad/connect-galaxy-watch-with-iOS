package app.watchlink

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CatchUpTest {
    @Test fun theFirstBurstIsOldAndLaterOnesAreNew() {
        val c = CatchUp().apply { start(0) }
        for (t in 1_000L..12_000L step 500) assertTrue(c.isOld(t, false))
        assertFalse(c.isOld(14_500, false))
        assertTrue(c.isOld(14_600, true))
    }

    @Test fun aSteadyStreamStopsCountingAsTheBurst() {
        val c = CatchUp().apply { start(0) }
        for (t in 0L..CatchUp.LIMIT_MS step 1_000) c.isOld(t, false)
        assertFalse(c.isOld(CatchUp.LIMIT_MS + 1, false))
    }

    @Test fun onlyTheNewestAreKept() {
        val c = CatchUp()
        (230L downTo 1L).forEach(c::add)
        assertEquals((191L..230L).toList(), c.take())
        assertTrue(c.take().isEmpty())
    }

    @Test fun onlyLaterDatesAreMissed() {
        assertTrue(CatchUp.missed("20261222T164800", "20261222T164700"))
        assertFalse(CatchUp.missed("20261222T164700", "20261222T164700"))
        assertFalse(CatchUp.missed("20261222T164700", null))
        assertFalse(CatchUp.missed("", "20261222T164700"))
    }
}
