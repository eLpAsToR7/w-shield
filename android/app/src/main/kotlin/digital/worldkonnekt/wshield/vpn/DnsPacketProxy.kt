package digital.worldkonnekt.wshield.vpn

import digital.worldkonnekt.wshield.filter.BlocklistEngine
import java.io.OutputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress

/**
 * Traite un paquet IPv4/UDP contenant une requÃªte DNS lu depuis le tun.
 *
 *  1. Parse IPv4 + UDP, ne garde que le trafic vers le port 53.
 *  2. Extrait le QNAME de la requÃªte DNS.
 *  3. BloquÃ©   -> forge une rÃ©ponse (A 0.0.0.0 / NXDOMAIN) rÃ©Ã©crite dans le tun,
 *                aucune connexion rÃ©seau.
 *  4. AutorisÃ© -> relaie la charge DNS vers l'upstream via un socket protÃ©gÃ©,
 *                rÃ©injecte la rÃ©ponse dans le tun avec les en-tÃªtes inversÃ©s.
 *
 * IPv4 + UDP uniquement (voir ROADMAP pour IPv6 / TCP-53 / DoH).
 */
class DnsPacketProxy(
    private val engine: BlocklistEngine,
    private val protect: (DatagramSocket) -> Boolean,
    private val upstreamProvider: () -> String,
    private val dohProvider: () -> DohClient?,
    private val strictProvider: () -> Boolean,
    private val appBlocked: (srcIp: ByteArray, srcPort: Int, dstIp: ByteArray, dstPort: Int) -> Boolean,
    private val onResult: (domain: String, blocked: Boolean) -> Unit,
) {

    /** @param length octets valides dans `packet`. `tunOut` = flux d'Ã©criture du tun. */
    fun handle(packet: ByteArray, length: Int, tunOut: OutputStream) {
        if (length < 28) return
        if ((packet[0].toInt() ushr 4 and 0xF) != 4) return           // IPv4 seulement
        val ihl = (packet[0].toInt() and 0xF) * 4
        val proto = packet[9].toInt() and 0xFF

        // Tout paquet reçu ici vise le DNS virtuel ou une IP de résolveur captée.
        // Un segment TCP => tentative de DNS-over-TLS (853), DoH (443) ou DNS/TCP
        // (53). On répond RST : l'app bascule aussitôt sur l'UDP/53 clair filtré.
        if (proto == PROTO_TCP) {
            if (strictProvider() && length >= ihl + 4) {
                val dp = readU16(packet, ihl + 2)
                if (dp == 53 || dp == 443 || dp == 853) {
                    Ipv4Tcp.buildRst(packet, length)?.let { tunOut.write(it) }
                }
            }
            return
        }
        if (proto != PROTO_UDP) return

        val udpStart = ihl
        val srcPort = readU16(packet, udpStart)
        val dstPort = readU16(packet, udpStart + 2)
        if (dstPort != 53) return
        val udpLen = readU16(packet, udpStart + 4)
        val dnsStart = udpStart + 8
        val dnsLen = udpLen - 8
        if (dnsLen <= 0 || dnsStart + dnsLen > length) return

        val dns = packet.copyOfRange(dnsStart, dnsStart + dnsLen)
        val qname = runCatching { DnsCodec.readQName(dns) }.getOrNull() ?: return

        val srcIp = packet.copyOfRange(12, 16)
        val dstIp = packet.copyOfRange(16, 20)

        // App sans Internet : toutes ses résolutions échouent (sinkhole).
        val blocked = engine.isBlocked(qname) ||
            appBlocked(srcIp, srcPort, dstIp, dstPort)
        onResult(qname, blocked)

        val response: ByteArray = if (blocked) {
            DnsCodec.sinkhole(dns)
        } else {
            val toVirtual = dstIp.contentEquals(TUN_DNS_BYTES)
            // DoH activé + requête vers notre DNS virtuel -> résolution chiffrée
            // (repli UDP clair si le DoH échoue).
            val doh = if (toVirtual) dohProvider() else null
            val target = if (toVirtual) {
                upstreamProvider()
            } else {
                "${dstIp[0].toInt() and 0xFF}.${dstIp[1].toInt() and 0xFF}." +
                    "${dstIp[2].toInt() and 0xFF}.${dstIp[3].toInt() and 0xFF}"
            }
            val r = doh?.resolve(dns)
                ?: runCatching { relay(dns, target) }.getOrNull()
            r ?: return
        }

        // RÃ©Ã©crit un paquet IPv4/UDP src<->dst inversÃ©s.
        val reply = Ipv4Udp.build(
            srcIp = dstIp, srcPort = dstPort,
            dstIp = srcIp, dstPort = srcPort,
            payload = response,
        )
        tunOut.write(reply)
    }

    private fun relay(dnsQuery: ByteArray, target: String): ByteArray {
        DatagramSocket().use { sock ->
            protect(sock)
            sock.soTimeout = 5_000
            val upstream = InetAddress.getByName(target)
            sock.send(DatagramPacket(dnsQuery, dnsQuery.size, InetSocketAddress(upstream, 53)))
            val buf = ByteArray(1500)
            val resp = DatagramPacket(buf, buf.size)
            sock.receive(resp)
            return buf.copyOfRange(0, resp.length)
        }
    }

    private fun readU16(b: ByteArray, o: Int) =
        ((b[o].toInt() and 0xFF) shl 8) or (b[o + 1].toInt() and 0xFF)

    companion object {
        const val PROTO_UDP = 17
        const val PROTO_TCP = 6

        /** 10.111.0.2 en octets â€” le DNS virtuel annoncÃ© aux apps. */
        private val TUN_DNS_BYTES = byteArrayOf(10, 111, 0, 2)
    }
}
