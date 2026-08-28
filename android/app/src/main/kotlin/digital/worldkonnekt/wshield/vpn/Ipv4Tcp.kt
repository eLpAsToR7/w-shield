package digital.worldkonnekt.wshield.vpn

/**
 * Forge un segment TCP RST en réponse à un segment entrant lu dans le tun.
 *
 * Utilisé pour le durcissement anti-contournement : quand une app tente du
 * DNS-over-TLS (853), du DNS-over-HTTPS (443) ou du DNS en TCP (53) vers un
 * résolveur qu'on capture, on répond immédiatement RST plutôt que de laisser
 * la connexion expirer. L'app bascule alors tout de suite sur l'UDP/53 clair,
 * que W-Shield filtre.
 *
 * Comme le tun ne route que le DNS virtuel et des IP de résolveurs, tout
 * segment TCP reçu ici est forcément à destination d'un de ces hôtes.
 */
object Ipv4Tcp {

    private const val FIN = 0x01
    private const val SYN = 0x02
    private const val RST = 0x04
    private const val ACK = 0x10

    /** @return le paquet IPv4+TCP (RST) à réécrire dans le tun, ou null si `packet` n'est pas du TCP exploitable. */
    fun buildRst(packet: ByteArray, length: Int): ByteArray? {
        if (length < 20) return null
        if ((packet[0].toInt() ushr 4 and 0xF) != 4) return null
        val ihl = (packet[0].toInt() and 0xF) * 4
        if (packet[9].toInt() and 0xFF != 6) return null            // proto TCP
        if (length < ihl + 20) return null

        val srcIp = packet.copyOfRange(12, 16)
        val dstIp = packet.copyOfRange(16, 20)
        val srcPort = readU16(packet, ihl)
        val dstPort = readU16(packet, ihl + 2)
        val seq = readU32(packet, ihl + 4)
        val ackNum = readU32(packet, ihl + 8)
        val dataOff = (packet[ihl + 12].toInt() and 0xF0) ushr 4
        val flags = packet[ihl + 13].toInt() and 0xFF
        val payloadLen = length - ihl - dataOff * 4
        // Longueur "consommée" par le segment entrant (SYN et FIN comptent pour 1).
        var segLen = payloadLen.toLong()
        if (flags and SYN != 0) segLen += 1
        if (flags and FIN != 0) segLen += 1

        val outSeq: Long
        val outAck: Long
        val outFlags: Int
        if (flags and ACK != 0) {
            outSeq = ackNum
            outAck = 0
            outFlags = RST
        } else {
            outSeq = 0
            outAck = (seq + segLen) and 0xFFFFFFFFL
            outFlags = RST or ACK
        }

        val totalLen = ihl.coerceAtMost(20) + 20   // on ré-émet un IHL de 20
        val p = ByteArray(40)
        // ---- IPv4 (20) ----
        p[0] = 0x45.toByte()
        p[2] = (totalLen ushr 8).toByte(); p[3] = totalLen.toByte()
        p[6] = 0x40                                  // Don't Fragment
        p[8] = 64                                    // TTL
        p[9] = 6                                     // TCP
        System.arraycopy(dstIp, 0, p, 12, 4)        // src <-> dst inversés
        System.arraycopy(srcIp, 0, p, 16, 4)
        val ipChk = checksum(p, 0, 20)
        p[10] = (ipChk ushr 8).toByte(); p[11] = ipChk.toByte()

        // ---- TCP (20) ----
        p[20] = (dstPort ushr 8).toByte(); p[21] = dstPort.toByte()
        p[22] = (srcPort ushr 8).toByte(); p[23] = srcPort.toByte()
        writeU32(p, 24, outSeq)
        writeU32(p, 28, outAck)
        p[32] = 0x50                                 // data offset 5, pas d'options
        p[33] = outFlags.toByte()
        p[34] = 0; p[35] = 0                         // window 0
        p[36] = 0; p[37] = 0                         // checksum (calculé)
        p[38] = 0; p[39] = 0                         // urgent ptr
        val tcpChk = tcpChecksum(p, 12, 16, p, 20, 20)
        p[36] = (tcpChk ushr 8).toByte(); p[37] = tcpChk.toByte()
        return p
    }

    private fun readU16(b: ByteArray, o: Int) =
        ((b[o].toInt() and 0xFF) shl 8) or (b[o + 1].toInt() and 0xFF)

    private fun readU32(b: ByteArray, o: Int): Long {
        var v = 0L
        for (i in 0 until 4) v = (v shl 8) or (b[o + i].toLong() and 0xFF)
        return v
    }

    private fun writeU32(b: ByteArray, o: Int, v: Long) {
        b[o] = (v ushr 24).toByte()
        b[o + 1] = (v ushr 16).toByte()
        b[o + 2] = (v ushr 8).toByte()
        b[o + 3] = v.toByte()
    }

    private fun checksum(data: ByteArray, offset: Int, length: Int): Int {
        var sum = 0L
        var i = offset
        val end = offset + length
        while (i + 1 < end) {
            sum += ((data[i].toInt() and 0xFF) shl 8) or (data[i + 1].toInt() and 0xFF)
            i += 2
        }
        if (i < end) sum += (data[i].toInt() and 0xFF) shl 8
        while (sum shr 16 != 0L) sum = (sum and 0xFFFF) + (sum shr 16)
        return (sum.inv() and 0xFFFF).toInt()
    }

    private fun tcpChecksum(
        pkt: ByteArray, srcOff: Int, dstOff: Int,
        seg: ByteArray, segOff: Int, segLen: Int,
    ): Int {
        var sum = 0L
        for (i in 0 until 4 step 2) {
            sum += ((pkt[srcOff + i].toInt() and 0xFF) shl 8) or (pkt[srcOff + i + 1].toInt() and 0xFF)
        }
        for (i in 0 until 4 step 2) {
            sum += ((pkt[dstOff + i].toInt() and 0xFF) shl 8) or (pkt[dstOff + i + 1].toInt() and 0xFF)
        }
        sum += 6L
        sum += segLen.toLong()
        var i = segOff
        val end = segOff + segLen
        while (i + 1 < end) {
            sum += ((seg[i].toInt() and 0xFF) shl 8) or (seg[i + 1].toInt() and 0xFF)
            i += 2
        }
        if (i < end) sum += (seg[i].toInt() and 0xFF) shl 8
        while (sum shr 16 != 0L) sum = (sum and 0xFFFF) + (sum shr 16)
        val chk = (sum.inv() and 0xFFFF).toInt()
        return if (chk == 0) 0xFFFF else chk
    }
}
