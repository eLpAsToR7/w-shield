package com.adsblocker.app.vpn

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build

/** Redémarre la protection au boot si l'utilisateur l'a demandé.
 *  Ne peut PAS appeler VpnService.prepare() ici : le consentement VPN doit déjà
 *  avoir été accordé une première fois (il l'est tant que l'utilisateur ne l'a
 *  pas révoqué). */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        val prefs: SharedPreferences =
            context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        // clé écrite par shared_preferences côté Flutter : "flutter.autoStartOnBoot"
        if (prefs.getBoolean("flutter.autoStartOnBoot", false)) {
            val svc = Intent(context, AdVpnService::class.java)
                .setAction(AdVpnService.ACTION_START)
            if (Build.VERSION.SDK_INT >= 26) {
                context.startForegroundService(svc)
            } else {
                context.startService(svc)
            }
        }
    }
}
