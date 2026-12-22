package app.watchlink

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ReconnectTest {
    @Test fun waitsLongerAfterEachTryButNeverOverAMinute() {
        assertEquals(listOf(1000L, 2000L, 4000L, 8000L), (0..3).map(Reconnect::delayMs))
        assertEquals(60_000L, Reconnect.delayMs(6))
        assertEquals(60_000L, Reconnect.delayMs(1000))
    }

    @Test fun movesToTheBackgroundAfterTheQuickTries() {
        assertFalse(Reconnect.inBackground(Reconnect.QUICK_TRIES - 1))
        assertTrue(Reconnect.inBackground(Reconnect.QUICK_TRIES))
    }
}
