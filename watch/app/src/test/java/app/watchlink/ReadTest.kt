package app.watchlink

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ReadTest {
    private val value = "watchlink/2".toByteArray()

    @Test fun answersTheWholeValueOrTheRest() {
        assertArrayEquals(value, LinkServer.readFrom(value, 0))
        assertArrayEquals("/2".toByteArray(), LinkServer.readFrom(value, 9))
        assertArrayEquals(ByteArray(0), LinkServer.readFrom(value, value.size))
    }

    @Test fun refusesAnOffsetPastTheEnd() {
        assertNull(LinkServer.readFrom(value, value.size + 1))
        assertNull(LinkServer.readFrom(value, -1))
    }
}
