# Roadmap

## v0.1 — Squelette (fait par ce scaffold)
- [x] Structure de projet Flutter + module Android Kotlin
- [x] `AndroidManifest` avec permission `VpnService`
- [x] `AdVpnService` : création interface tun, cycle start/stop
- [x] `DnsPacketProxy` : parsing IPv4 + UDP + DNS, réponse sinkhole
- [x] `BlocklistEngine` : chargement hosts, `isBlocked()`, allowlist
- [x] Pont `MethodChannel` / `EventChannel` vers Flutter
- [x] UI Dashboard : bouton ON/OFF + compteurs

## v0.2 — DNS solide
- [x] Téléchargement + parsing réel des listes (StevenBlack, OISD, AdGuard, EasyPrivacy)
- [x] Cache disque + mise à jour périodique (intervalle configurable, défaut 24 h)
- [x] Capture des résolveurs publics codés en dur (8.8.8.8, 1.1.1.1, …)
- [x] Blocage total IPv6 (option, évite les fuites DNS v6)
- [x] DNS upstream configurable (presets Cloudflare / Quad9 / AdGuard / Google / FDN + IP perso)
- [x] Relais concurrent (pool de 8 threads) + timeout 5 s + écriture tun synchronisée
- [x] Écran "Journal" temps réel (domaines vus / bloqués)
- [x] Allowlist / blocklist manuelle éditable
- [x] Mode "par application" (`addDisallowedApplication` + écran de sélection)
- [x] Redémarrage auto du VPN au boot (`BOOT_COMPLETED`)
- [x] Action "Désactiver" dans la notification
- [x] Persistance stats (`StatsStore` JSON) + histogramme 24 h dans le Dashboard
- [x] Refresh en arrière-plan via `WorkManager` (`FilterUpdateWorker`, survit à la fermeture)
- [x] Tuile de réglages rapides (`QuickTileService`)
- [ ] Support des requêtes DNS en TCP/53 (rare, fallback quand réponse tronquée)
- [ ] Cosmétique : ingérer la totalité des règles génériques EasyList (perf à valider)

## v0.3 — Navigateur intégré (cosmétique + cookies)  ✅
- [x] `WebView` (webview_flutter) avec blocage réseau via les listes DNS partagées
- [x] Injection d'une feuille de style de masquage (générique + spécifique EasyList)
- [x] Anti-bannières cookies (`cookie_zapper.js` : APIs CMP + clic "tout refuser" + masquage)
- [x] Barre d'URL, navigation, compteur de blocages par page, toggle cosmétique
- [ ] Onglets multiples + historique + favoris
- [ ] `shouldInterceptRequest` (Android) pour bloquer les sous-ressources, pas seulement les navigations

## v0.4 — Filtrage de contenu (proxy HTTP/S) — optionnel, avancé, NON commencé
- [ ] Proxy local transparent (redirection tun → 127.0.0.1:port)
- [ ] Pile TCP/IP userspace (lwIP / tun2socks) en NDK
- [ ] Génération d'une CA locale + assistant d'installation du certificat
- [ ] Filtrage requêtes + réécriture de réponses HTML (masquage éléments)
- [ ] Détection du certificate pinning → bypass propre (app en exclusion)

## v1.0 — Distribution
- [x] CI GitHub Actions qui produit `app-release.apk` (`.github/workflows/build.yml`)
- [x] Métadonnées F-Droid (`fastlane/metadata/...`)
- [x] Licence GPL-3.0-or-later
- [ ] Signature release (keystore) + ProGuard/R8
- [ ] Icône + écran de démarrage personnalisés
- [ ] Soumission F-Droid (build reproductible, `metadata/*.yml` dans fdroiddata)
- [ ] Updater interne (vérifie les releases GitHub)
- [ ] Traduction anglaise

## Éventuellement plus tard
- [ ] Portage iOS (Network Extension + Safari Content Blocker) — nécessite compte Apple 99 $/an
- [ ] Mode DNS-over-HTTPS chiffré vers l'upstream
- [ ] Sync des réglages via fichier exporté (pas de cloud)
