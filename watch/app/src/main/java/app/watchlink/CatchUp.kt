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
        const val FLOOD_COUNT = 8          // this many within FLOOD_MS is a list being sent again, not new messages
        const val FLOOD_MS = 2_000L
        const val FLOOD_READ_MS = 120_000L // reading a long list one by one takes this long at most

        /** Dates are the iPhone's own (yyyyMMdd'T'HHmmss), so they sort as text. Without a previous date nothing counts as missed. */
        fun missed(date: String, lastSeen: String?) = !lastSeen.isNullOrEmpty() && date > lastSeen
    }

    private val ids = TreeSet<Long>()
    private var began = 0L
    private var until = 0L
    private val recent = ArrayDeque<Long>()
    private var floodUntil = 0L

    @Synchronized fun start(now: Long) { ids.clear(); began = now; until = now + START_MS }

    /** True when this notification belongs to the burst. */
    @Synchronized fun isOld(now: Long, markedOld: Boolean): Boolean {
        val old = now <= until && now - began <= LIMIT_MS
        if (old) until = maxOf(until, now + GAP_MS)
        return old || markedOld
    }

    @Synchronized fun arrived(now: Long) {
        recent.addLast(now)
        while (recent.size > FLOOD_COUNT) recent.removeFirst()
        if (recent.size == FLOOD_COUNT && now - recent.first() <= FLOOD_MS) floodUntil = now + FLOOD_READ_MS
    }

    /**
     * True for a notification from such a list that is no newer than [newest], the latest one already handled. Dates alone
     * can't decide it: they are local time, so after a flight west every new message would look old.
     */
    @Synchronized fun isRepeat(now: Long, date: String, newest: String) =
        now < floodUntil && date.isNotEmpty() && newest.isNotEmpty() && date <= newest

    /** The iPhone numbers its notifications upwards, so the highest numbers are the newest. */
    @Synchronized fun add(uid: Long) { ids.add(uid); if (ids.size > KEEP) ids.pollFirst() }

    @Synchronized fun take(): List<Long> = ids.toList().also { ids.clear() }
}
