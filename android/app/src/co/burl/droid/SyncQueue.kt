package co.burl.droid

// The order notebooks sync in (plan 1507, M8; Paul, REVIEW 1908 item 4:
// "one sync at a time, the rest queue; Sync all walks the list").
//
// One notebook syncs at a time, because one engine thread does every sync
// (EngineThread). Asking for a second used to be refused (SyncRunner.begin);
// now it waits its turn here. This class only keeps the order: who runs,
// who waits and in what place. Starting each sync is the caller's.
//
// No Android types here, so the build's JVM tests run it.
class SyncQueue {
    sealed class Added {
        // Nothing was running: `id` runs now.
        object Runs : Added()
        // `id` waits, `place` syncs ahead of it (1: next).
        data class Waits(val place: Int) : Added()
        // `id` is already running or waiting; nothing changed.
        object Already : Added()
    }

    private val lock = Any()
    private val waiting = ArrayDeque<String>()
    @Volatile var running: String? = null
        private set

    fun add(id: String): Added = synchronized(lock) {
        when {
            running == id || id in waiting -> Added.Already
            running == null -> { running = id; Added.Runs }
            else -> { waiting.addLast(id); Added.Waits(waiting.size) }
        }
    }

    // Sync all: every id in list order, each added as `add` would. The
    // answers come back in the same order.
    fun addAll(ids: List<String>): List<Added> = ids.map { add(it) }

    // Takes `id` out of the line before it runs. A running sync is not
    // removed here; that is Cancel's, which stops it where it is.
    fun cancel(id: String): Boolean = synchronized(lock) { waiting.remove(id) }

    // The running sync ended, however it ended: the next one in line runs,
    // and is returned, or null when the line is empty.
    fun finished(): String? = synchronized(lock) {
        running = waiting.removeFirstOrNull()
        running
    }

    // 0 for the one running, 1 for the next, and on; null when `id` is in
    // neither.
    fun place(id: String): Int? = synchronized(lock) {
        if (running == id) 0 else waiting.indexOf(id).takeIf { it >= 0 }?.plus(1)
    }

    fun waitingIds(): List<String> = synchronized(lock) { waiting.toList() }
}
