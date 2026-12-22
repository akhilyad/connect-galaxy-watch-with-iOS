package app.watchlink

import java.util.TreeSet

/**
 * After every (re)connection the iPhone sends all the notifications it still holds, and it doesn't reliably mark them as old.
 * This tells that first burst apart from new ones and keeps only the latest few of it. No Android classes, so it can be tested.
 */
class CatchUp {
    companion object {
        const val KEEP = 40
        const val GAP_MS = 2_000L          // the burst is over once nothing has arrived for this long
        const val START_MS = 5_000L        // time for the first one to arrive
        const val LIMIT_MS = 30_000L

        /** Dates are the iPhone's own (yyyyMMdd'T'HHmmss), so they sort as text. Without a previous date nothing counts as missed. */
        fun missed(date: String, lastSeen: String?) = !lastSeen.isNullOrEmpty() && date > lastSeen
    }

    private val ids = TreeSet<Long>()
    private var began = 0L
    private var until = 0L

    @Synchronized fun start(now: Long) { ids.clear(); began = now; until = now + START_MS }

    /** True when this notification belongs to the burst. */
    @Synchronized fun isOld(now: Long, markedOld: Boolean): Boolean {
        val old = now <= until && now - began <= LIMIT_MS
        if (old) until = maxOf(until, now + GAP_MS)
        return old || markedOld
    }

    /** The iPhone numbers its notifications upwards, so the highest numbers are the newest. */
    @Synchronized fun add(uid: Long) { ids.add(uid); if (ids.size > KEEP) ids.pollFirst() }

    @Synchronized fun take(): List<Long> = ids.toList().also { ids.clear() }
}
