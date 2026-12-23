package app.watchlink

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ControlsTest {
    private var value = 3
    private fun set(wanted: Int, allowed: Boolean = true, write: (Int) -> Unit = { value = it }) =
        Controls.apply(wanted, 0, 7, allowed, { value }, write, pause = {})

    @Test fun readsOnlyAKeyAndANumber() {
        assertEquals("media" to 5, Controls.parse("media=5"))
        assertNull(Controls.parse("media"))
        assertNull(Controls.parse("media=loud"))
        assertNull(Controls.parse("=5"))
        assertNull(Controls.parse("a=1=2"))
    }

    @Test fun reportsTheValueTheWatchReallyHas() {
        assertEquals(Controls.Result(Controls.Outcome.DONE, 5), set(5))
        assertEquals(Controls.Result(Controls.Outcome.DONE, 7), set(99))
        assertEquals(Controls.Result(Controls.Outcome.DIFFERENT, 7), set(2) { })
    }

    @Test fun saysWhenAChangeIsNotAllowed() {
        assertEquals(Controls.Result(Controls.Outcome.NOT_ALLOWED, 3), set(5, allowed = false))
        assertEquals(Controls.Result(Controls.Outcome.NOT_ALLOWED, 3), set(5) { throw SecurityException() })
    }

    @Test fun waitsForASettingThatIsSlow() {
        var reads = 0
        val r = Controls.apply(1, 0, 1, true, { if (++reads > 2) 1 else 0 }, {}, pause = {})
        assertEquals(Controls.Result(Controls.Outcome.DONE, 1), r)
    }

    @Test fun catalogLinesStayOnePerItem() {
        val text = Catalog.lines(listOf(Catalog.Item("tile", "b/.T", "Heart\trate\n"), Catalog.Item("app", "z/.A", "Zoom"), Catalog.Item("app", "a/.A", "alarm"), Catalog.Item("app", "x/.A", " ")))
        assertEquals("app\ta/.A\talarm\napp\tz/.A\tZoom\ntile\tb/.T\tHeart rate\n", text)
    }

    @Test fun rulesChecksumMatchesTheIPhones() {
        assertEquals(0xCBF43926L, Rules.checksum("123456789"))
        assertTrue(Rules.checksum("") == 0L)
    }
}
