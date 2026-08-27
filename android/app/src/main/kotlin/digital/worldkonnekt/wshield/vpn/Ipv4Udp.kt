package digital.worldkonnekt.wshield.vpn

/** Construit un paquet IPv4 + UDP complet (en-tÃªtes + checksums) Ã  rÃ©injecter dans le tun. */
object Ipv4Udp {

    fun build(
        srcIp: ByteArray,
        srcPort: Int,
        dstIp: ByteArray,
        dstPort: Int,
        payload: ByteArray,
    ): ByteArray {
        val udpLen = 8 + payload.size
        val totalLen = 20 + udpLen
        val p = ByteArray(totalLen)

        // ---- En-tÃªte IPv4 (20 octets) ----
        p[0] = 0x45.toByte()                       // Version 4, IHL 5
        p[1] = 0                                   // DSCP/ECN
        p[2] = (totalLen ushr 8).toByte()
        p[3] = totalLen.toByte()
        p[4] = 0; p[5] = 0                         // Identification
        p[6] = 0x40                                // Flags: Don't Fragment
        p[7] = 0
        p[8] = 64                                  // TTL
        p[9] = 17                                  // Protocol UDP
        p[10] = 0; p[11] = 0                       // checksum (calculÃ© plus bas)
        System.arraycopy(srcIp, 0, p, 12, 4)
        System.arraycopy(dstIp, 0, p, 16, 4)
        val ipChk = checksum(p, 0, 20)
        p[10] = (ipChk ushr 8).toByte()
        p[11] = ipChk.toByte()

        // ---- En-tÃªte UDP (8 octets) ----
        p[20] = (srcPort ushr 8).toByte(); p[21] = srcPort.toByte()
        p[22] = (dstPort ushr 8).toByte(); p[23] = dstPort.toByte()
        p[24] = (udpLen ushr 8).toByte();  p[25] = udpLen.toByte()
        p[26] = 0; p[27] = 0                       // checksum
        System.arraycopy(payload, 0, p, 28, payload.size)

        val udpChk = udpChecksum(srcIp, dstIp, p, 20, udpLen)
        p[26] = (udpChk ushr 8).toByte()
        p[27] = udpChk.toByte()
        return p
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

    private fun udpChecksum(src: ByteArray, dst: ByteArray, packet: ByteArray, udpOffset: Int, udpLen: Int): Int {
        var sum = 0L
        // Pseudo-en-tÃªte
        sum += ((src[0].toInt() and 0xFF) shl 8) or (src[1].toInt() and 0xFF)
        sum += ((src[2].toInt() and 0xFF) shl 8) or (src[3].toInt() and 0xFF)
        sum += ((dst[0].toInt() and 0xFF) shl 8) or (dst[1].toInt() and 0xFF)
        sum += ((dst[2].toInt() and 0xFF) shl 8) or (dst[3].toInt() and 0xFF)
        sum += 17L
        sum += udpLen.toLong()
        var i = udpOffset
        val end = udpOffset + udpLen
        while (i + 1 < end) {
            sum += ((packet[i].toInt() and 0xFF) shl 8) or (packet[i + 1].toInt() and 0xFF)
            i += 2
        }
        if (i < end) sum += (packet[i].toInt() and 0xFF) shl 8
        while (sum shr 16 != 0L) sum = (sum and 0xFFFF) + (sum shr 16)
        val chk = (sum.inv() and 0xFFFF).toInt()
        return if (chk == 0) 0xFFFF else chk
    }
}
