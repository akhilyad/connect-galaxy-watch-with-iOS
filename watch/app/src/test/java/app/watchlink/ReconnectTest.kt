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

    @Test fun anEmptyAnswerIsNotProofOfAnotherDevice() {
        // Seen on the real watch right after an app update: the first list of services was empty.
        assertEquals(Reconnect.Found.LOOK_AGAIN, Reconnect.judge(apple = false, services = 0, remembered = true))
        assertEquals(Reconnect.Found.LOOK_AGAIN, Reconnect.judge(apple = false, services = 0, remembered = false))
    }

    @Test fun theRememberedIPhoneIsNeverGivenUp() {
        assertEquals(Reconnect.Found.LOOK_AGAIN, Reconnect.judge(apple = false, services = 4, remembered = true))
        assertEquals(Reconnect.Found.OTHER, Reconnect.judge(apple = false, services = 4, remembered = false))
        assertEquals(Reconnect.Found.IPHONE, Reconnect.judge(apple = true, services = 4, remembered = false))
    }

    @Test fun lookingAgainAlwaysPauses() {
        assertEquals(listOf(1000L, 2000L, 4000L, 8000L, 15_000L, 15_000L), (0..5).map(Reconnect::lookMs))
    }
}
