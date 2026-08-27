package digital.worldkonnekt.wshield

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

/**
 * Pont d'Ã©vÃ©nements natif -> Flutter. Tous les envois sont marshalÃ©s sur le
 * thread principal, seul autorisÃ© Ã  pousser dans un EventSink.
 */
object VpnBus {
    @Volatile
    var sink: EventChannel.EventSink? = null

    private val main = Handler(Looper.getMainLooper())

    private fun send(map: Map<String, Any?>) {
        val s = sink ?: return
        main.post { runCatching { s.success(map) } }
    }

    fun emitState(value: String) = send(mapOf("type" to "state", "value" to value))

    fun emitError(message: String) = send(mapOf("type" to "error", "message" to message))

    fun emitStats(blocked: Long, allowed: Long, queries: Long, sinceEpochMs: Long) =
        send(
            mapOf(
                "type" to "stats",
                "blocked" to blocked,
                "allowed" to allowed,
                "queries" to queries,
                "sinceEpochMs" to sinceEpochMs,
            )
        )

    fun emitLog(domain: String, blocked: Boolean) =
        send(mapOf("type" to "log", "domain" to domain, "blocked" to blocked))
}
