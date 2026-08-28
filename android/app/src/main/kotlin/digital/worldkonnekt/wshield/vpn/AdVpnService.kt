package digital.worldkonnekt.wshield.vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.system.OsConstants
import android.util.Log
import java.net.InetAddress
import java.net.InetSocketAddress
import digital.worldkonnekt.wshield.MainActivity
import digital.worldkonnekt.wshield.VpnBus
import digital.worldkonnekt.wshield.filter.BlocklistEngine
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.OutputStream
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong
import kotlin.concurrent.thread

/**
 * VpnService qui n'intercepte que le trafic DNS (port 53) et le filtre
 * localement. Aucune donnÃ©e ne sort vers un serveur tiers ; les requÃªtes
 * autorisÃ©es sont relayÃ©es vers l'upstream via un socket `protect()`Ã©.
 *
 * Routes captÃ©es par le tun :
 *  - le DNS virtuel `10.111.0.2` annoncÃ© aux apps ;
 *  - les IP des rÃ©solveurs publics courants (apps qui codent leur DNS en dur) ;
 *  - tout l'IPv6 si `blockIpv6` (les paquets v6 sont simplement jetÃ©s).
 */
class AdVpnService : VpnService() {

    companion object {
        private const val TAG = "AdVpnService"
        const val ACTION_START = "digital.worldkonnekt.wshield.START"
        const val ACTION_STOP = "digital.worldkonnekt.wshield.STOP"

        private const val TUN_ADDRESS = "10.111.0.1"
        private const val TUN_ADDRESS6 = "fd00:1:1:1::1"
        private const val TUN_DNS = "10.111.0.2"
        private const val NOTIF_CHANNEL = "vpn_status"
        private const val NOTIF_ID = 42

        /**
         * RÃ©solveurs publics souvent codÃ©s en dur dans les apps / SmartTV.
         * RoutÃ©s en /32 vers le tun : le trafic DNS clair est filtrÃ©, tout le
         * reste (DoT 853, DoH 443 vers ces mÃªmes IP) est simplement jetÃ©.
         * Toujours actifs, mÃªme sans "anti-contournement".
         */
        private val PUBLIC_DNS = listOf(
            "8.8.8.8", "8.8.4.4",               // Google
            "1.1.1.1", "1.0.0.1",               // Cloudflare
            "9.9.9.9", "149.112.112.112",       // Quad9
            "208.67.222.222", "208.67.220.220", // OpenDNS
            "94.140.14.14", "94.140.15.15",     // AdGuard
            "76.76.2.0", "76.76.10.0",          // Control D
            "75.75.75.75", "75.75.76.76",       // Comcast
            "64.6.64.6", "64.6.65.6",           // Verisign / Neustar
            "156.154.70.1", "156.154.71.1",     // UltraDNS
            "4.2.2.1", "4.2.2.2",               // Level3
            "77.88.8.8", "77.88.8.1",           // Yandex
            "84.200.69.80", "84.200.70.40",     // DNS.WATCH
            "74.82.42.42",                      // Hurricane Electric
            "8.26.56.26", "8.20.247.20",        // Comodo Secure DNS
        )

        /**
         * Endpoints DoH / DoT / DoQ de fournisseurs tiers. RoutÃ©s vers le tun
         * uniquement si `blockDnsBypass` : empÃªche une app ou un navigateur
         * (Chrome, Firefox, "DNS privÃ©" d'Android) de contourner le filtrage
         * en parlant directement Ã  un rÃ©solveur chiffrÃ©.
         */
        private val DNS_BYPASS_ENDPOINTS = listOf(
            "1.1.1.2", "1.0.0.2", "1.1.1.3", "1.0.0.3",     // Cloudflare familles
            "94.140.14.15", "94.140.15.16",                 // AdGuard famille / non-filtrant
            "94.140.14.140", "94.140.14.141",               // AdGuard non-filtrant
            "9.9.9.10", "9.9.9.11", "149.112.112.10",       // Quad9 variantes
            "45.90.28.0", "45.90.30.0",                     // NextDNS
            "194.242.2.2", "194.242.2.3", "194.242.2.4",    // Mullvad
            "185.228.168.9", "185.228.169.9",               // CleanBrowsing
            "185.228.168.168", "185.228.169.168",           // CleanBrowsing famille
            "76.76.2.1", "76.76.10.1", "76.76.2.2",         // Control D
            "208.67.222.123", "208.67.220.123",             // OpenDNS FamilyShield
            "193.110.81.0", "185.253.5.0",                  // dns0.eu
            "193.110.81.9", "185.253.5.9",                  // dns0.eu ZERO
            "146.112.41.2",                                 // OpenDNS DoH
            "45.11.45.11", "76.76.19.19",                   // Control D / Alternate DNS
            "8.8.8.8", "8.8.4.4",                           // dns.google (DoH/DoT)
            "45.90.28.1", "45.90.30.1",                     // NextDNS Linode
        )

        @Volatile var isRunning = false
            private set

        @Volatile var upstreamDns = "1.1.1.1"
        @Volatile var dohUrl: String? = null   // null = DoH désactivé (UDP clair)
        @Volatile var blockIpv6 = true
        @Volatile var blockDnsBypass = true    // route aussi les endpoints DoH/DoT tiers
        @Volatile var excludedApps: List<String> = emptyList()
        @Volatile var blockedApps: List<String> = emptyList()  // apps sans Internet

        private val engine = BlocklistEngine()

        fun reloadBlocklist(path: String?) = engine.loadFromFile(path)
        fun setUserRules(allow: List<String>, block: List<String>) =
            engine.setUserRules(allow, block)
    }

    private var tun: ParcelFileDescriptor? = null
    private var reader: Thread? = null
    private var pool: ThreadPoolExecutor? = null

    // Client DoH mis en cache, reconstruit quand l'URL change.
    private var dohClient: DohClient? = null
    private var dohClientUrl: String? = null
    @Synchronized
    private fun doh(): DohClient? {
        val url = dohUrl
        if (url.isNullOrBlank()) {
            dohClient = null; dohClientUrl = null; return null
        }
        if (url != dohClientUrl) {
            dohClient = DohClient(this, url); dohClientUrl = url
        }
        return dohClient
    }
    private val writeLock = Any()
    @Volatile private var stopping = false

    // --- Bloqueur d'app (expérimental) : attribue une requête DNS à son app ---
    private val connManager by lazy { getSystemService(ConnectivityManager::class.java) }
    // Cache court port -> (bloqué, horodatage). TTL 2 s pour absorber les rafales
    // d'une même socket sans mal-attribuer un port réutilisé.
    private val appCache = java.util.concurrent.ConcurrentHashMap<Int, LongArray>()

    /** true si la requête DNS provient d'une app listée dans [blockedApps]. */
    private fun isAppBlocked(
        srcIp: ByteArray, srcPort: Int, dstIp: ByteArray, dstPort: Int,
    ): Boolean {
        val list = blockedApps
        if (list.isEmpty() || Build.VERSION.SDK_INT < 29) return false
        val now = System.currentTimeMillis()
        appCache[srcPort]?.let { if (now - it[1] < 2_000L) return it[0] == 1L }
        val hit = runCatching {
            val cm = connManager ?: return@runCatching false
            val local = InetSocketAddress(InetAddress.getByAddress(srcIp), srcPort)
            val remote = InetSocketAddress(InetAddress.getByAddress(dstIp), dstPort)
            val uid = cm.getConnectionOwnerUid(OsConstants.IPPROTO_UDP, local, remote)
            val pkgs = if (uid > 0) packageManager.getPackagesForUid(uid) else null
            Log.d(TAG, "WSH-APPBLOCK ${ipStr(srcIp)}:$srcPort -> ${ipStr(dstIp)}:$dstPort " +
                "uid=$uid pkgs=${pkgs?.joinToString()}")
            pkgs?.any(list::contains) ?: false
        }.getOrElse {
            Log.d(TAG, "WSH-APPBLOCK échec: ${it.message}")
            false
        }
        if (appCache.size > 512) appCache.clear()
        appCache[srcPort] = longArrayOf(if (hit) 1L else 0L, now)
        return hit
    }

    private fun ipStr(b: ByteArray) =
        "${b[0].toInt() and 0xFF}.${b[1].toInt() and 0xFF}." +
            "${b[2].toInt() and 0xFF}.${b[3].toInt() and 0xFF}"

    private val blocked = AtomicLong()
    private val allowed = AtomicLong()
    private val queries = AtomicLong()
    private val dropped = AtomicLong()
    private var startedAt = 0L

    private val stats by lazy { digital.worldkonnekt.wshield.StatsStore.get(this) }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> { stopVpn(); return START_NOT_STICKY }
            else -> startVpn()
        }
        return START_STICKY
    }

    private fun startVpn() {
        if (isRunning) return
        stopping = false
        startedAt = System.currentTimeMillis()
        blocked.set(0); allowed.set(0); queries.set(0); dropped.set(0)

        if (engine.size == 0) {
            engine.loadFromFile(File(filesDir, "filters/compiled_hosts.txt").path)
        }

        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIF_ID, buildNotification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIF_ID, buildNotification())
        }

        val builder = Builder()
            .setSession("AdsBlocker")
            .setMtu(1500)
            .addAddress(TUN_ADDRESS, 24)
            .addDnsServer(TUN_DNS)
            .addRoute(TUN_DNS, 32)
            .setBlocking(true)

        PUBLIC_DNS.forEach { runCatching { builder.addRoute(it, 32) } }
        if (blockDnsBypass) {
            DNS_BYPASS_ENDPOINTS.forEach { runCatching { builder.addRoute(it, 32) } }
        }

        if (blockIpv6) {
            // Capte tout l'IPv6 -> les paquets v6 sont jetÃ©s (pas de fuite DNS v6).
            runCatching {
                builder.addAddress(TUN_ADDRESS6, 64)
                builder.addRoute("::", 0)
            }
        }

        if (Build.VERSION.SDK_INT >= 29) builder.setMetered(false)

        excludedApps.forEach { pkg ->
            runCatching { builder.addDisallowedApplication(pkg) }
                .onFailure { Log.w(TAG, "exclusion impossible pour $pkg: ${it.message}") }
        }
        // Ne jamais filtrer notre propre trafic (tÃ©lÃ©chargement des listes).
        runCatching { builder.addDisallowedApplication(packageName) }

        val fd = builder.establish()
        if (fd == null) {
            VpnBus.emitError("Impossible d'Ã©tablir l'interface VPN")
            stopSelf()
            return
        }
        tun = fd
        isRunning = true
        VpnBus.emitState("on")

        pool = Executors.newFixedThreadPool(8) as ThreadPoolExecutor
        reader = thread(name = "advpn-reader") { readLoop(fd) }
        startStatsTicker()
    }

    private fun readLoop(fd: ParcelFileDescriptor) {
        val proxy = DnsPacketProxy(
            engine = engine,
            protect = { s -> protect(s) },
            upstreamProvider = { upstreamDns },
            dohProvider = { doh() },
            strictProvider = { blockDnsBypass },
            appBlocked = { s, sp, d, dp -> isAppBlocked(s, sp, d, dp) },
            onResult = { domain, isBlocked ->
                queries.incrementAndGet()
                if (isBlocked) {
                    blocked.incrementAndGet(); stats.onBlocked()
                } else {
                    allowed.incrementAndGet(); stats.onAllowed()
                }
                VpnBus.emitLog(domain, isBlocked)
            },
        )

        val input = FileInputStream(fd.fileDescriptor)
        val output = FileOutputStream(fd.fileDescriptor)
        val syncOut = object : OutputStream() {
            override fun write(b: Int) {}
            override fun write(b: ByteArray) = synchronized(writeLock) { output.write(b) }
            override fun write(b: ByteArray, off: Int, len: Int) =
                synchronized(writeLock) { output.write(b, off, len) }
        }

        val buf = ByteArray(32_767)
        try {
            while (!stopping) {
                val n = input.read(buf)
                if (n <= 0) continue

                // IPv6 : jetÃ© (voir blockIpv6). On ne traite que l'IPv4.
                if ((buf[0].toInt() ushr 4 and 0xF) != 4) {
                    dropped.incrementAndGet()
                    continue
                }

                val packet = buf.copyOf(n)
                try {
                    pool?.execute {
                        runCatching { proxy.handle(packet, packet.size, syncOut) }
                            .onFailure { Log.w(TAG, "paquet ignorÃ©: ${it.message}") }
                    }
                } catch (_: RejectedExecutionException) {
                    dropped.incrementAndGet()
                }
            }
        } catch (e: Exception) {
            if (!stopping) Log.e(TAG, "boucle VPN interrompue", e)
        } finally {
            runCatching { input.close() }
            runCatching { output.close() }
        }
    }

    private fun startStatsTicker() {
        thread(name = "advpn-stats") {
            var tick = 0
            while (!stopping) {
                VpnBus.emitStats(blocked.get(), allowed.get(), queries.get(), startedAt)
                if (++tick % 30 == 0) stats.flush()
                try { Thread.sleep(1_000) } catch (_: InterruptedException) { break }
            }
        }
    }

    private fun stopVpn() {
        if (stopping && !isRunning) return
        stopping = true
        isRunning = false
        pool?.let { p ->
            p.shutdownNow()
            runCatching { p.awaitTermination(2, TimeUnit.SECONDS) }
        }
        pool = null
        reader?.interrupt()
        reader = null
        runCatching { tun?.close() }
        tun = null
        runCatching { stats.flush() }
        VpnBus.emitStats(blocked.get(), allowed.get(), queries.get(), startedAt)
        VpnBus.emitState("off")
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onRevoke() { stopVpn() }
    override fun onDestroy() { stopVpn(); super.onDestroy() }

    private fun buildNotification(): Notification {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(NOTIF_CHANNEL, "Protection", NotificationManager.IMPORTANCE_LOW)
            )
        }
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val stop = PendingIntent.getService(
            this, 1,
            Intent(this, AdVpnService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return Notification.Builder(this, NOTIF_CHANNEL)
            .setContentTitle("AdsBlocker actif")
            .setContentText("Filtrage DNS des publicitÃ©s et traqueurs")
            .setSmallIcon(android.R.drawable.ic_lock_lock)
            .setContentIntent(open)
            .addAction(
                Notification.Action.Builder(
                    null as android.graphics.drawable.Icon?, "DÃ©sactiver", stop,
                ).build()
            )
            .setOngoing(true)
            .build()
    }
}
