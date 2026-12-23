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

    @Test fun aListSentAgainLaterIsNotRepeated() {
        // Seen on the real iPhone: 245 old notifications, not marked as old, 25 seconds after connecting.
        val c = CatchUp()
        c.start(0)
        (0 until 245).forEach { c.arrived(25_000L + it * 46) }
        assertTrue(c.isRepeat(40_000, "20261223T120000", "20261223T140000"))
        assertFalse("a really new one still alerts", c.isRepeat(40_000, "20261223T140100", "20261223T140000"))
        assertFalse("nothing to compare with", c.isRepeat(40_000, "20261223T120000", ""))
        assertFalse("long over", c.isRepeat(400_000, "20261223T120000", "20261223T140000"))
    }

    @Test fun aFewMessagesInARowAreNotAList() {
        val c = CatchUp()
        (0 until 7).forEach { c.arrived(it * 100L) }
        assertFalse(c.isRepeat(800, "20261223T120000", "20261223T140000"))
    }
}
