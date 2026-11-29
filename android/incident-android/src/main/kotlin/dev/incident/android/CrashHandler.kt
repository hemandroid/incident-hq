package dev.incident.android

/** Records the crash, then always hands it to the previously installed handler. */
class CrashHandler(
    private val previous: Thread.UncaughtExceptionHandler?,
    private val record: (Thread, Throwable) -> Unit,
) : Thread.UncaughtExceptionHandler {
    override fun uncaughtException(thread: Thread, error: Throwable) {
        try {
            record(thread, error) // synchronous write to the store, no network
        } catch (_: Throwable) {
            // A failure to record must never replace the original crash.
        } finally {
            previous?.uncaughtException(thread, error)
        }
    }
}
