package app.watchlink

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class RulesTest {
    @Test fun readsMutedAppsAndQuietHours() {
        val r = Rules.parse("mute\tnet.whatsapp.WhatsApp\nquiet\t1320\t420\n")
        assertEquals(setOf("net.whatsapp.WhatsApp"), r.muted)
        assertTrue(r.isQuiet(1320)); assertTrue(r.isQuiet(0)); assertTrue(r.isQuiet(419))
        assertFalse(r.isQuiet(420)); assertFalse(r.isQuiet(1319))
    }

    @Test fun quietHoursWithinOneDay() {
        val r = Rules.parse("quiet\t780\t840")
        assertTrue(r.isQuiet(780)); assertFalse(r.isQuiet(840)); assertFalse(r.isQuiet(0))
    }

    @Test fun ignoresBrokenLines() {
        assertEquals(Rules(), Rules.parse("quiet\t9999\t1\nmute\t\nhello\n"))
        assertFalse(Rules.parse("").isQuiet(100))
    }

    @Test fun eventKindsNeverCarryDetails() = assertEquals(listOf("alert", "call", "missed", "message"), listOf(0, 1, 2, 4).map(Events::kind))
}
