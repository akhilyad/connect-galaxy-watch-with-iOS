package app.watchlink

import app.watchlink.tiles.Glance
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class FacesTest {
    @Test fun aChoiceNamesOneFaceAndColour() {
        assertEquals("clear-mint", Faces.file(0))
        assertEquals("stack-coral", Faces.file(7))
        assertEquals("photo-lilac", Faces.file(19))
        assertNull(Faces.file(20))
        assertNull(Faces.file(-1))
    }

    @Test fun everyFaceIsBuiltWithItsToken() {
        val dir = File("src/main/assets/faces")
        if (System.getenv("CI") == null && !dir.exists()) return   // built by watch/faces/build.sh
        (0 until 20).forEach { i -> listOf("apk", "txt").forEach { assertTrue("${Faces.file(i)}.$it", File(dir, "${Faces.file(i)}.$it").length() > 0) } }
    }

    @Test fun theTileShowsAtMostThreeLines() {
        assertEquals(listOf(Glance.Line.STEPS, Glance.Line.HEART, Glance.Line.BATTERY), Glance.lines(Glance.ALL))
        assertEquals(listOf(Glance.Line.LINK), Glance.lines(16))
        assertTrue(Glance.lines(0).isEmpty())
    }
}
