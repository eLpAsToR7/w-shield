package digital.worldkonnekt.wshield.vpn

import android.content.Context
import com.wireguard.android.backend.GoBackend
import com.wireguard.android.backend.Tunnel
import com.wireguard.config.Config
import java.io.BufferedReader
import java.io.StringReader

/**
 * Mode « VPN pays » : tunnel WireGuard vers le serveur de l'utilisateur, via
 * `com.wireguard.android:tunnel` (wireguard-go en userspace, sans root).
 *
 * Exclusif avec [AdVpnService] : Android n'autorise qu'un seul VpnService actif.
 * Le filtrage des pubs en mode VPN se fait par le DNS du tunnel (voir [FILTER_DNS]).
 */
object WgManager {

    /** DNS filtrant injecté dans la config si l'option est active (AdGuard DNS). */
    const val FILTER_DNS = "94.140.14.14, 94.140.15.15, 2a10:50c0::ad1:ff, 2a10:50c0::ad2:ff"

    private var backend: GoBackend? = null
    private val tunnel = WsTunnel()

    @Volatile
    var lastError: String? = null
        private set

    // État qu'on connaît de façon sûre : `setState(UP)` a réussi et pas de `disconnect` depuis.
    @Volatile
    private var intendedUp = false

    private class WsTunnel : Tunnel {
        override fun getName() = "wshield"
        override fun onStateChange(newState: Tunnel.State) {}
    }

    private fun backend(ctx: Context): GoBackend =
        backend ?: GoBackend(ctx.applicationContext).also { backend = it }

    /** Source fiable : l'état rapporté par le backend, sinon notre intention. */
    fun isUp(ctx: Context): Boolean = runCatching {
        backend(ctx).getState(tunnel) == Tunnel.State.UP
    }.getOrDefault(intendedUp)

    /** Valide une config `.conf`. @return null si OK, sinon le message d'erreur. */
    fun validate(text: String): String? = try {
        Config.parse(BufferedReader(StringReader(text)))
        null
    } catch (e: Exception) {
        e.message ?: "Configuration WireGuard invalide"
    }

    /** @return null si le tunnel est monté, sinon le message d'erreur. */
    fun connect(ctx: Context, text: String, filterDns: Boolean): String? = try {
        val raw = if (filterDns) injectDns(text, FILTER_DNS) else text
        val cfg = Config.parse(BufferedReader(StringReader(raw)))
        backend(ctx).setState(tunnel, Tunnel.State.UP, cfg)
        intendedUp = true
        lastError = null
        null
    } catch (e: Exception) {
        intendedUp = false
        lastError = e.message
        e.message ?: "Échec de la connexion WireGuard"
    }

    fun disconnect(ctx: Context) {
        intendedUp = false
        runCatching { backend(ctx).setState(tunnel, Tunnel.State.DOWN, null) }
    }

    fun status(ctx: Context): Map<String, Any?> {
        val up = isUp(ctx)
        val stats = if (up) {
            runCatching { backend(ctx).getStatistics(tunnel) }.getOrNull()
        } else null
        return mapOf(
            "up" to up,
            "rx" to (stats?.totalRx() ?: 0L),
            "tx" to (stats?.totalTx() ?: 0L),
            "error" to lastError,
        )
    }

    /**
     * Remplace la ligne `DNS =` de la section `[Interface]` (ou l'ajoute) par
     * [dns]. Manipulation texte volontaire : ne touche à aucun autre champ.
     */
    private fun injectDns(text: String, dns: String): String {
        val out = StringBuilder()
        var inInterface = false
        var wrote = false
        for (line in text.lines()) {
            val t = line.trim()
            if (t.startsWith("[")) {
                if (inInterface && !wrote) {
                    out.append("DNS = ").append(dns).append('\n'); wrote = true
                }
                inInterface = t.equals("[Interface]", ignoreCase = true)
                out.append(line).append('\n')
                continue
            }
            if (inInterface && t.startsWith("DNS", ignoreCase = true) && t.contains('=')) {
                if (!wrote) {
                    out.append("DNS = ").append(dns).append('\n'); wrote = true
                }
                continue // supprime l'ancienne ligne DNS
            }
            out.append(line).append('\n')
        }
        if (inInterface && !wrote) out.append("DNS = ").append(dns).append('\n')
        return out.toString()
    }
}
