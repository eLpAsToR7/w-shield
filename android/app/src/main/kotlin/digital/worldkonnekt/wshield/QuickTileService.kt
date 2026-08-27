package digital.worldkonnekt.wshield

import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import androidx.annotation.RequiresApi
import digital.worldkonnekt.wshield.vpn.AdVpnService

/** Tuile "RÃ©glages rapides" pour activer/couper la protection sans ouvrir l'app. */
@RequiresApi(Build.VERSION_CODES.N)
class QuickTileService : TileService() {

    override fun onStartListening() {
        super.onStartListening()
        refresh()
    }

    override fun onClick() {
        super.onClick()
        if (AdVpnService.isRunning) {
            startService(
                Intent(this, AdVpnService::class.java).setAction(AdVpnService.ACTION_STOP)
            )
        } else {
            val prepare = VpnService.prepare(this)
            if (prepare == null) {
                startService(
                    Intent(this, AdVpnService::class.java).setAction(AdVpnService.ACTION_START)
                )
            } else {
                // Consentement VPN pas encore accordÃ© : on ouvre l'app pour le demander.
                val open = Intent(this, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    .putExtra(MainActivity.EXTRA_START_VPN, true)
                startActivityAndCollapse(open)
            }
        }
        refresh()
    }

    private fun refresh() {
        val tile = qsTile ?: return
        tile.state = if (AdVpnService.isRunning) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.label = "AdsBlocker"
        tile.updateTile()
    }
}
