package app.watchlink

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CallTrackerTest {
    private val t = CallTracker()

    @Test fun answeredCallIsIncomingAndTimedFromTheAnswer() {
        assertNull(t.onState("RINGING", null, 1_000))
        assertNull(t.onState("RINGING", "123", 1_010))
        assertNull(t.onState("OFFHOOK", "123", 6_000))
        assertEquals(CallTracker.Call(CallTracker.Kind.INCOMING, "123", 1_000, 45), t.onState("IDLE", null, 51_000))
        assertNull(t.onState("IDLE", "123", 51_010))
    }

    @Test fun unansweredCallIsMissed() {
        t.onState("RINGING", "123", 1_000)
        assertEquals(CallTracker.Call(CallTracker.Kind.MISSED, "123", 1_000, 0), t.onState("IDLE", null, 9_000))
    }

    @Test fun callWithoutRingingIsOutgoing() {
        t.onState("OFFHOOK", "123", 1_000)
        assertEquals(CallTracker.Kind.OUTGOING, t.onState("IDLE", null, 4_000)?.kind)
    }

    @Test fun theNumberDoesNotCarryOverToTheNextCall() {
        t.onState("RINGING", "123", 1_000); t.onState("IDLE", null, 2_000)
        t.onState("RINGING", null, 3_000)
        assertEquals("", t.onState("IDLE", null, 4_000)?.number)
    }
}
