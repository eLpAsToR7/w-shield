package digital.worldkonnekt.wshield.vpn

import android.net.VpnService
import okhttp3.Dns
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.net.InetAddress
import java.net.Socket
import java.util.concurrent.TimeUnit
import javax.net.SocketFactory

/**
 * Résout des requêtes DNS via DNS-over-HTTPS (RFC 8484).
 *
 * - Chaque socket est `protect()`é pour ne pas repasser par le tunnel VPN.
 * - Le nom d'hôte du résolveur DoH est résolu via des IP « bootstrap » codées
 *   en dur (sinon boucle : résoudre le DoH nécessiterait le DNS…).
 */
class DohClient(private val vpn: VpnService, private val endpoint: String) {

    private val dnsMessage = "application/dns-message".toMediaType()

    private val client: OkHttpClient = OkHttpClient.Builder()
        .socketFactory(ProtectedSocketFactory(vpn))
        .dns(BootstrapDns)
        .callTimeout(6, TimeUnit.SECONDS)
        .connectTimeout(4, TimeUnit.SECONDS)
        .retryOnConnectionFailure(true)
        .build()

    /** @return la réponse DNS en wire-format, ou null en cas d'échec. */
    fun resolve(query: ByteArray): ByteArray? = try {
        val req = Request.Builder()
            .url(endpoint)
            .header("Accept", "application/dns-message")
            .post(query.toRequestBody(dnsMessage))
            .build()
        client.newCall(req).execute().use { resp ->
            if (resp.isSuccessful) resp.body?.bytes() else null
        }
    } catch (_: Exception) {
        null
    }

    private class ProtectedSocketFactory(private val vpn: VpnService) : SocketFactory() {
        private val delegate = getDefault()
        private fun protect(s: Socket): Socket { vpn.protect(s); return s }
        override fun createSocket(): Socket = protect(delegate.createSocket())
        override fun createSocket(host: String, port: Int): Socket =
            protect(delegate.createSocket(host, port))
        override fun createSocket(host: String, port: Int, localHost: InetAddress, localPort: Int): Socket =
            protect(delegate.createSocket(host, port, localHost, localPort))
        override fun createSocket(host: InetAddress, port: Int): Socket =
            protect(delegate.createSocket(host, port))
        override fun createSocket(address: InetAddress, port: Int, localAddress: InetAddress, localPort: Int): Socket =
            protect(delegate.createSocket(address, port, localAddress, localPort))
    }

    /** IP publiques des principaux fournisseurs DoH. */
    private object BootstrapDns : Dns {
        private val table = mapOf(
            "cloudflare-dns.com" to listOf("1.1.1.1", "1.0.0.1"),
            "dns.google" to listOf("8.8.8.8", "8.8.4.4"),
            "dns.quad9.net" to listOf("9.9.9.9", "149.112.112.112"),
            "dns.adguard-dns.com" to listOf("94.140.14.14", "94.140.15.15"),
            "doh.mullvad.net" to listOf("194.242.2.2"),
            "dns.nextdns.io" to listOf("45.90.28.0", "45.90.30.0"),
        )
        override fun lookup(hostname: String): List<InetAddress> {
            val ips = table[hostname] ?: return Dns.SYSTEM.lookup(hostname)
            return ips.map { InetAddress.getByName(it) }
        }
    }

    companion object {
        /** Presets exposés à Flutter. */
        val presets = linkedMapOf(
            "Cloudflare" to "https://cloudflare-dns.com/dns-query",
            "Quad9" to "https://dns.quad9.net/dns-query",
            "AdGuard DNS" to "https://dns.adguard-dns.com/dns-query",
            "Google" to "https://dns.google/dns-query",
            "Mullvad" to "https://doh.mullvad.net/dns-query",
        )
    }
}
