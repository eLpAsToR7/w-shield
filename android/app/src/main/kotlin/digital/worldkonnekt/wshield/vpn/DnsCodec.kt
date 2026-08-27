package digital.worldkonnekt.wshield.vpn

import java.io.ByteArrayOutputStream

/** Encodage/dÃ©codage minimal des messages DNS (RFC 1035) â€” assez pour lire le
 *  QNAME et forger une rÃ©ponse "sinkhole". */
object DnsCodec {

    /** Lit le premier QNAME de la section Question. */
    fun readQName(dns: ByteArray): String? {
        if (dns.size < 12) return null
        var pos = 12 // aprÃ¨s l'en-tÃªte fixe
        val sb = StringBuilder()
        while (pos < dns.size) {
            val len = dns[pos].toInt() and 0xFF
            if (len == 0) break
            if (len and 0xC0 != 0) return null // pas de compression dans une question
            pos++
            if (pos + len > dns.size) return null
            if (sb.isNotEmpty()) sb.append('.')
            sb.append(String(dns, pos, len, Charsets.US_ASCII))
            pos += len
        }
        return sb.toString().lowercase().ifEmpty { null }
    }

    /**
     * RÃ©ponse au client :
     *  - QTYPE A (1)    -> une rÃ©ponse A pointant vers 0.0.0.0, TTL court
     *  - autre QTYPE     -> NXDOMAIN
     * On recopie l'ID et la Question d'origine.
     */
    fun sinkhole(query: ByteArray): ByteArray {
        val out = ByteArrayOutputStream()
        // --- En-tÃªte ---
        out.write(query[0].toInt()); out.write(query[1].toInt())        // ID
        val qtype = questionType(query)
        val isA = qtype == 1
        // Flags : QR=1, Opcode=0, AA=1, RD (copie), RA=1, RCODE = 0 (A) ou 3 (NXDOMAIN)
        val rd = query[2].toInt() and 0x01
        out.write(0x80 or (rd shl 0) or 0x04)   // QR + AA + RD
        out.write(if (isA) 0x80 else 0x83)      // RA + RCODE
        writeU16(out, 1)                        // QDCOUNT
        writeU16(out, if (isA) 1 else 0)        // ANCOUNT
        writeU16(out, 0)                        // NSCOUNT
        writeU16(out, 0)                        // ARCOUNT

        // --- Question (copiÃ©e telle quelle) ---
        val qEnd = questionEnd(query)
        out.write(query, 12, qEnd - 12)

        // --- Answer (uniquement si A) ---
        if (isA) {
            out.write(0xC0); out.write(0x0C)    // pointeur vers le QNAME (offset 12)
            writeU16(out, 1)                    // TYPE A
            writeU16(out, 1)                    // CLASS IN
            writeU32(out, 60)                   // TTL 60 s
            writeU16(out, 4)                    // RDLENGTH
            out.write(byteArrayOf(0, 0, 0, 0))  // 0.0.0.0
        }
        return out.toByteArray()
    }

    private fun questionEnd(dns: ByteArray): Int {
        var pos = 12
        while (pos < dns.size) {
            val len = dns[pos].toInt() and 0xFF
            pos++
            if (len == 0) break
            pos += len
        }
        return pos + 4 // QTYPE + QCLASS
    }

    private fun questionType(dns: ByteArray): Int {
        val end = questionEnd(dns)
        if (end - 4 < 0 || end > dns.size) return 0
        return ((dns[end - 4].toInt() and 0xFF) shl 8) or (dns[end - 3].toInt() and 0xFF)
    }

    private fun writeU16(o: ByteArrayOutputStream, v: Int) {
        o.write((v ushr 8) and 0xFF); o.write(v and 0xFF)
    }

    private fun writeU32(o: ByteArrayOutputStream, v: Int) {
        o.write((v ushr 24) and 0xFF); o.write((v ushr 16) and 0xFF)
        o.write((v ushr 8) and 0xFF); o.write(v and 0xFF)
    }
}
