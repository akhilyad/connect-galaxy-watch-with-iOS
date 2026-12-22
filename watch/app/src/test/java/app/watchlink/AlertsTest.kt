package app.watchlink

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AlertsTest {
    @Test fun silentMessagesBuzzOnlyWhenAskedTo() {
        assertTrue(Alerts.buzz(17, 4, allMessages = true))
        assertFalse(Alerts.buzz(17, 4, allMessages = false))
    }

    @Test fun otherSilentNotificationsStaySilent() = assertFalse(Alerts.buzz(17, 6, allMessages = true))

    @Test fun normalNotificationsAlwaysBuzz() = assertTrue(Alerts.buzz(16, 6, allMessages = false))
}
