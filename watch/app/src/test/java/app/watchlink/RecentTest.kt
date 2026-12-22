package app.watchlink

import org.junit.Assert.assertEquals
import org.junit.Test

class RecentTest {
    private fun item(time: Long, text: String) = Recent.Item(time, "WhatsApp", "Someone", text)

    @Test fun aResentMessageIsNotListedTwice() =
        assertEquals(listOf(item(3, "b"), item(1, "a")), Recent.merge(listOf(item(3, "b"), item(2, "a")), item(1, "a"), replace = true))

    @Test fun twoNewMessagesWithTheSameTextAreBothListed() =
        assertEquals(listOf(item(2, "ok"), item(1, "ok")), Recent.merge(listOf(item(1, "ok")), item(2, "ok"), replace = false))
}
