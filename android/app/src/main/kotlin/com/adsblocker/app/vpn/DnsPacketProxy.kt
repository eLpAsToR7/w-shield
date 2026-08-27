package com.adsblocker.app.vpn

import com.adsblocker.app.filter.BlocklistEngine
import java.io.OutputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress

/**
 * Traite un paquet IPv4/UDP contenant une requête DNS lu depuis le tun.
 *
 *  1. Parse IPv4 + UDP, ne garde que le trafic vers le port 53.
 *  2. Extrait le QNAME de la requête DNS.
 *  3. Bloqué   -> forge une réponse (A 0.0.0.0 / NXDOMAIN) réécrite dans le tun,
 *                aucune connexion réseau.
 *  4. Autorisé -> relaie la charge DNS vers l'upstream via un socket protégé,
 *                réinjecte la réponse dans le tun avec les en-têtes inversés.
 *
 * IPv4 + UDP uniquement (voir ROADMAP pour IPv6 / TCP-53 / DoH).
 */
class DnsPacketProxy(
    private val engine: BlocklistEngine,
    private val protect: (DatagramSocket) -> Boolean,
    private val upstreamProvider: () -> String,
    private val onResult: (domain: String, blocked: Boolean) -> Unit,
) {

    /** @param length octets valides dans `packet`. `tunOut` = flux d'écriture du tun. */
    fun handle(packet: ByteArray, length: Int, tunOut: OutputStream) {
        if (length < 28) return
        if ((packet[0].toInt() ushr 4 and 0xF) != 4) return           // IPv4 seulement
        val ihl = (packet[0].toInt() and 0xF) * 4
        if (packet[9].toInt() and 0xFF != PROTO_UDP) return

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

        val blocked = engine.isBlocked(qname)
        onResult(qname, blocked)

        val srcIp = packet.copyOfRange(12, 16)
        val dstIp = packet.copyOfRange(16, 20)

        val response: ByteArray = if (blocked) {
            DnsCodec.sinkhole(dns)
        } else {
            // Vers le DNS virtuel -> on choisit l'upstream configuré.
            // Vers un résolveur en dur -> on relaie tel quel (préserve le split-DNS).
            val target = if (dstIp.contentEquals(TUN_DNS_BYTES)) {
                upstreamProvider()
            } else {
                "${dstIp[0].toInt() and 0xFF}.${dstIp[1].toInt() and 0xFF}." +
                    "${dstIp[2].toInt() and 0xFF}.${dstIp[3].toInt() and 0xFF}"
            }
            runCatching { relay(dns, target) }.getOrNull() ?: return
        }

        // Réécrit un paquet IPv4/UDP src<->dst inversés.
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

        /** 10.111.0.2 en octets — le DNS virtuel annoncé aux apps. */
        private val TUN_DNS_BYTES = byteArrayOf(10, 111, 0, 2)
    }
}
