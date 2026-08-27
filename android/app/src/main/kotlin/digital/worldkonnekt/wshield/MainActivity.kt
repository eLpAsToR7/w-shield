package digital.worldkonnekt.wshield

import android.app.Activity
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.net.VpnService
import android.content.Context
import android.os.Bundle
import androidx.annotation.NonNull
import digital.worldkonnekt.wshield.vpn.AdVpnService
import digital.worldkonnekt.wshield.work.FilterUpdateWorker
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        const val EXTRA_START_VPN = "start_vpn"
    }

    private val METHOD_CHANNEL = "adsblocker/vpn"
    private val EVENT_CHANNEL = "adsblocker/vpn_events"
    private val VPN_REQUEST_CODE = 0x0F17

    private var pendingStart = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (intent?.getBooleanExtra(EXTRA_START_VPN, false) == true) requestStart()

        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val hours = runCatching {
            prefs.getLong("flutter.updateIntervalHours", 24L)
        }.getOrDefault(24L)
        FilterUpdateWorker.schedule(this, hours)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.getBooleanExtra(EXTRA_START_VPN, false) == true) requestStart()
    }

    /** Demande le consentement VPN si besoin puis dÃ©marre le service. */
    private fun requestStart() {
        val prepare = VpnService.prepare(this)
        if (prepare != null) {
            pendingStart = true
            startActivityForResult(prepare, VPN_REQUEST_CODE)
        } else {
            startVpn()
        }
    }

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(args: Any?, sink: EventChannel.EventSink?) {
                    VpnBus.sink = sink
                    VpnBus.emitState(if (AdVpnService.isRunning) "on" else "off")
                }

                override fun onCancel(args: Any?) {
                    VpnBus.sink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isRunning" -> result.success(AdVpnService.isRunning)

                    "start" -> {
                        requestStart()
                        result.success(null)
                    }

                    "stop" -> {
                        startService(
                            Intent(this, AdVpnService::class.java)
                                .setAction(AdVpnService.ACTION_STOP)
                        )
                        result.success(null)
                    }

                    "reloadBlocklist" -> {
                        val path = call.argument<String>("path")
                        AdVpnService.reloadBlocklist(path)
                        result.success(null)
                    }

                    "setUpstreamDns" -> {
                        AdVpnService.upstreamDns = call.argument<String>("dns") ?: "1.1.1.1"
                        result.success(null)
                    }

                    "setDohUrl" -> {
                        val u = call.argument<String>("url")
                        AdVpnService.dohUrl = if (u.isNullOrBlank()) null else u
                        result.success(null)
                    }

                    "setUserRules" -> {
                        AdVpnService.setUserRules(
                            call.argument<List<String>>("allow") ?: emptyList(),
                            call.argument<List<String>>("block") ?: emptyList(),
                        )
                        result.success(null)
                    }

                    "setBlockIpv6" -> {
                        AdVpnService.blockIpv6 = call.argument<Boolean>("value") ?: true
                        result.success(null)
                    }

                    "setBlockDnsBypass" -> {
                        AdVpnService.blockDnsBypass = call.argument<Boolean>("value") ?: true
                        result.success(null)
                    }

                    "setExcludedApps" -> {
                        AdVpnService.excludedApps =
                            call.argument<List<String>>("packages") ?: emptyList()
                        result.success(null)
                    }

                    "getInstalledApps" -> result.success(installedApps())

                    "getStats" -> {
                        val s = StatsStore.get(this)
                        result.success(
                            mapOf(
                                "lifetimeBlocked" to s.lifetimeBlocked.get(),
                                "lifetimeAllowed" to s.lifetimeAllowed.get(),
                                "lifetimeQueries" to s.lifetimeQueries.get(),
                                "history24h" to s.history24h().toList(),
                            )
                        )
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun startVpn() {
        startService(
            Intent(this, AdVpnService::class.java).setAction(AdVpnService.ACTION_START)
        )
    }

    /** Apps lanÃ§ables par l'utilisateur, triÃ©es par nom. */
    private fun installedApps(): List<Map<String, String>> {
        val pm = packageManager
        return pm.getInstalledApplications(0)
            .asSequence()
            .filter { pm.getLaunchIntentForPackage(it.packageName) != null }
            .filter { it.packageName != packageName }
            .map {
                mapOf(
                    "package" to it.packageName,
                    "label" to pm.getApplicationLabel(it).toString(),
                    "system" to ((it.flags and ApplicationInfo.FLAG_SYSTEM) != 0).toString(),
                )
            }
            .sortedBy { it["label"]?.lowercase() }
            .toList()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == VPN_REQUEST_CODE && pendingStart) {
            pendingStart = false
            if (resultCode == Activity.RESULT_OK) {
                startVpn()
            } else {
                VpnBus.emitError("Consentement VPN refusÃ©")
                VpnBus.emitState("off")
            }
        }
    }
}
