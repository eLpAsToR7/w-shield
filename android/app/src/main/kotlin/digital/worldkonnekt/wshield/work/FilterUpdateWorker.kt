package digital.worldkonnekt.wshield.work

import android.content.Context
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ListenableWorker.Result
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import digital.worldkonnekt.wshield.vpn.AdVpnService
import java.io.BufferedReader
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit

/**
 * RafraÃ®chit les listes de blocage DNS en arriÃ¨re-plan (survit Ã  la fermeture
 * de l'app). Ne recompile QUE la partie hosts ; la partie cosmÃ©tique est
 * recompilÃ©e par Flutter au prochain lancement.
 *
 * Les URLs des listes activÃ©es sont Ã©crites par Flutter dans
 * `filesDir/filters/sources.txt` (une URL par ligne).
 */
class FilterUpdateWorker(ctx: Context, params: WorkerParameters) :
    CoroutineWorker(ctx, params) {

    override suspend fun doWork(): Result {
        val dir = File(applicationContext.filesDir, "filters")
        val sources = File(dir, "sources.txt")
        if (!sources.exists()) return Result.success()

        val urls = sources.readLines().map { it.trim() }.filter { it.isNotEmpty() }
        if (urls.isEmpty()) return Result.success()

        val domains = HashSet<String>(300_000)
        for (url in urls) {
            runCatching { download(url) }.onSuccess { body ->
                body.lineSequence().forEach { line ->
                    parseHost(line)?.let { domains.add(it) }
                }
            }.onFailure { return Result.retry() }
        }
        if (domains.isEmpty()) return Result.retry()

        val out = File(dir, "compiled_hosts.txt")
        out.writeText(domains.joinToString("\n"))
        AdVpnService.reloadBlocklist(out.path)
        return Result.success()
    }

    private fun download(spec: String): String {
        val conn = (URL(spec).openConnection() as HttpURLConnection).apply {
            connectTimeout = 15_000
            readTimeout = 30_000
            instanceFollowRedirects = true
            setRequestProperty("User-Agent", "AdsBlocker/1.0")
        }
        try {
            if (conn.responseCode !in 200..299) error("HTTP ${conn.responseCode}")
            return conn.inputStream.bufferedReader().use { it.readText() }
        } finally {
            conn.disconnect()
        }
    }

    /** Sous-ensemble du parseur Dart : formats hosts, `||dom^`, domaine brut. */
    private fun parseHost(raw: String): String? {
        var line = raw.trim()
        if (line.isEmpty() || line[0] == '#' || line[0] == '!') return null
        if (line.contains("##") || line.contains("#@#")) return null

        if (line.startsWith("||")) {
            val cut = line.indexOfFirst { it == '^' || it == '/' || it == '$' || it == '*' }
            line = line.substring(2, if (cut == -1) line.length else cut)
            return sanitize(line)
        }
        val parts = line.split(Regex("\\s+"))
        if (parts.size >= 2 &&
            (parts[0] == "0.0.0.0" || parts[0] == "127.0.0.1" || parts[0] == "::")
        ) {
            return sanitize(parts[1])
        }
        if (!line.contains(' ') && line.contains('.') && !line.contains('/')) {
            return sanitize(line)
        }
        return null
    }

    private fun sanitize(d: String): String? {
        val s = d.lowercase().removePrefix("*.")
        if (s.isEmpty() || s == "localhost") return null
        if (!Regex("^[a-z0-9.\\-_]+\\.[a-z]{2,}$").matches(s)) return null
        return s
    }

    companion object {
        private const val NAME = "filter-update"

        fun schedule(context: Context, intervalHours: Long) {
            val hours = intervalHours.coerceIn(1, 168)
            val req = PeriodicWorkRequestBuilder<FilterUpdateWorker>(hours, TimeUnit.HOURS)
                .setConstraints(
                    Constraints.Builder()
                        .setRequiredNetworkType(NetworkType.CONNECTED)
                        .build()
                )
                .build()
            WorkManager.getInstance(context).enqueueUniquePeriodicWork(
                NAME, ExistingPeriodicWorkPolicy.UPDATE, req,
            )
        }
    }
}
