package app.watchlink

import java.io.File
import java.time.LocalDate
import java.time.format.DateTimeFormatter

/**
 * Health readings waiting for the iPhone: files/rec/<yyyyMMdd>/hr.csv and steps.csv.
 * A reading goes into the file of the day it is written, not the day it was measured, so a past day's file never
 * changes again. That is what makes it safe to delete once the iPhone has confirmed every byte.
 */
class HealthStore(private val root: File, private val today: () -> LocalDate = LocalDate::now) {
    companion object {
        const val MAX_AGE_DAYS = 14L
        private val DAY: DateTimeFormatter = DateTimeFormatter.BASIC_ISO_DATE
        private val lock = Any()
    }

    data class Heart(val at: Long, val bpm: Double)
    data class Steps(val start: Long, val end: Long, val count: Long)

    fun addHeart(readings: List<Heart>) = append("hr.csv", readings.filter { it.bpm > 0 }.map { "${it.at},${it.bpm}" })
    fun addSteps(readings: List<Steps>) = append("steps.csv", readings.filter { it.count > 0 && it.end >= it.start }.map { "${it.start},${it.end},${it.count}" })

    /** Fields are fixed words and numbers, never text from a notification. */
    fun addEvent(at: Long, kind: String, outcome: String) = append("events.csv", listOf("$at,$kind,$outcome"))

    private fun append(name: String, lines: List<String>) {
        if (lines.isEmpty()) return
        synchronized(lock) {
            val dir = File(root, today().format(DAY)).also { it.mkdirs() }
            File(dir, name).appendText(lines.joinToString("\n", postfix = "\n"))
        }
    }

    private fun todayLines(name: String) = synchronized(lock) { File(File(root, today().format(DAY)), name).takeIf { it.exists() }?.readLines().orEmpty() }

    /** Null before the first steps of the day. */
    fun stepsToday(zone: java.time.ZoneId = java.time.ZoneId.systemDefault()): Long? {
        val midnight = today().atStartOfDay(zone).toInstant().toEpochMilli()
        return todayLines("steps.csv").mapNotNull { l -> l.split(',').takeIf { it.size == 3 }?.takeIf { (it[0].toLongOrNull() ?: 0) >= midnight }?.get(2)?.toLongOrNull() }.takeIf { it.isNotEmpty() }?.sum()
    }

    /** Today's newest heart rate, or null when it is more than half an hour old and no longer says anything about now. */
    fun lastHeart(now: Long = System.currentTimeMillis()): Int? = todayLines("hr.csv").lastOrNull()?.split(',')
        ?.takeIf { it.size == 2 && now - (it[0].toLongOrNull() ?: 0) < 30 * 60_000L }?.get(1)?.toDoubleOrNull()?.let { Math.round(it).toInt() }

    /** [acked] maps "day/file.csv" to the byte count the iPhone has confirmed. Today's files are never touched. */
    fun prune(acked: Map<String, Long>) = synchronized(lock) {
        val now = today()
        root.listFiles { f -> f.isDirectory }.orEmpty().forEach { dir ->
            val day = runCatching { LocalDate.parse(dir.name, DAY) }.getOrNull() ?: return@forEach
            if (!day.isBefore(now)) return@forEach
            val expired = day.isBefore(now.minusDays(MAX_AGE_DAYS))
            dir.listFiles().orEmpty().forEach { f -> if (expired || acked["${dir.name}/${f.name}"] == f.length()) f.delete() }
            if (dir.listFiles().isNullOrEmpty()) dir.delete()
        }
    }
}
