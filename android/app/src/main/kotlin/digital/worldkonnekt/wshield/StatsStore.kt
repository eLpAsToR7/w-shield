package digital.worldkonnekt.wshield

import android.content.Context
import org.json.JSONObject
import java.io.File
import java.util.Calendar
import java.util.concurrent.atomic.AtomicLong

/**
 * Statistiques persistÃ©es :
 *  - compteurs cumulÃ©s "Ã  vie" (blocked / allowed / queries) ;
 *  - histogramme des 24 derniÃ¨res heures (nombre de requÃªtes bloquÃ©es par heure).
 *
 * Ã‰crit sur disque de faÃ§on opportuniste (toutes les ~30 s via `flush()`),
 * survit aux redÃ©marrages du service et du tÃ©lÃ©phone.
 */
class StatsStore(context: Context) {

    private val file = File(context.filesDir, "stats.json")

    val lifetimeBlocked = AtomicLong()
    val lifetimeAllowed = AtomicLong()
    val lifetimeQueries = AtomicLong()

    /** 24 seaux horaires glissants. `hourly[0]` = heure courante. */
    private val hourly = LongArray(24)
    private var currentHourEpoch = hourOf(System.currentTimeMillis())
    private val lock = Any()

    init {
        runCatching { if (file.exists()) load(file.readText()) }
    }

    fun onBlocked() {
        lifetimeBlocked.incrementAndGet()
        lifetimeQueries.incrementAndGet()
        synchronized(lock) {
            rollIfNeeded()
            hourly[0]++
        }
    }

    fun onAllowed() {
        lifetimeAllowed.incrementAndGet()
        lifetimeQueries.incrementAndGet()
        synchronized(lock) { rollIfNeeded() }
    }

    /** Copie de l'histogramme, de l'heure la plus ancienne Ã  la plus rÃ©cente. */
    fun history24h(): LongArray = synchronized(lock) {
        rollIfNeeded()
        LongArray(24) { hourly[23 - it] }
    }

    fun flush() {
        val json = synchronized(lock) {
            rollIfNeeded()
            JSONObject().apply {
                put("blocked", lifetimeBlocked.get())
                put("allowed", lifetimeAllowed.get())
                put("queries", lifetimeQueries.get())
                put("hour", currentHourEpoch)
                put("hourly", hourly.joinToString(","))
            }.toString()
        }
        runCatching { file.writeText(json) }
    }

    private fun rollIfNeeded() {
        val now = hourOf(System.currentTimeMillis())
        val delta = (now - currentHourEpoch).toInt()
        if (delta <= 0) return
        if (delta >= 24) {
            hourly.fill(0)
        } else {
            // dÃ©cale vers "le passÃ©"
            for (i in 23 downTo delta) hourly[i] = hourly[i - delta]
            for (i in 0 until delta) hourly[i] = 0
        }
        currentHourEpoch = now
    }

    private fun load(text: String) {
        val o = JSONObject(text)
        lifetimeBlocked.set(o.optLong("blocked"))
        lifetimeAllowed.set(o.optLong("allowed"))
        lifetimeQueries.set(o.optLong("queries"))
        currentHourEpoch = o.optLong("hour", currentHourEpoch)
        o.optString("hourly").split(",").forEachIndexed { i, s ->
            if (i < 24) hourly[i] = s.toLongOrNull() ?: 0
        }
        rollIfNeeded()
    }

    private fun hourOf(ms: Long): Long {
        val c = Calendar.getInstance()
        c.timeInMillis = ms
        c.set(Calendar.MINUTE, 0); c.set(Calendar.SECOND, 0); c.set(Calendar.MILLISECOND, 0)
        return c.timeInMillis / 3_600_000L
    }

    companion object {
        @Volatile private var instance: StatsStore? = null
        fun get(context: Context): StatsStore =
            instance ?: synchronized(this) {
                instance ?: StatsStore(context.applicationContext).also { instance = it }
            }
    }
}
