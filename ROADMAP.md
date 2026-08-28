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
- [x] DNS en TCP/53 : RST immédiat (force le repli UDP) — voir Phase 4
- [ ] Cosmétique : ingérer la totalité des règles génériques EasyList (perf à valider)

## v0.3 — Navigateur intégré (cosmétique + cookies)  ✅
- [x] `WebView` (webview_flutter) avec blocage réseau via les listes DNS partagées
- [x] Injection d'une feuille de style de masquage (générique + spécifique EasyList)
- [x] Anti-bannières cookies (`cookie_zapper.js` : APIs CMP + clic "tout refuser" + masquage)
- [x] Barre d'URL, navigation, compteur de blocages par page, toggle cosmétique
- [x] Onglets multiples + historique + favoris
- [x] `shouldInterceptRequest` (Android) pour bloquer les sous-ressources (voir Phase 3)

## « W-Shield au top » — combler l'écart avec RethinkDNS / NetGuard
- [x] **Phase 1 — DNS chiffré (DoH, RFC 8484)** : client OkHttp + sockets `protect()`, bootstrap
  DNS codé en dur, repli UDP clair, presets Cloudflare / Quad9 / AdGuard / Google / Mullvad.
- [x] **Phase 1b — Anti-contournement** : route les endpoints DoH/DoT tiers vers le tun
  (`DNS_BYPASS_ENDPOINTS`), option « Empêcher le contournement du DNS » (défaut ON).
- [x] **Phase 2 — Listes perso + catégories** : ajout par URL, suppression, état persistant,
  sections par catégorie, 4 listes livrées en plus (URLhaus, Phishing Army, IDCAC, EasyList FR).
- [x] **Phase 3 — Blocage des sous-ressources dans le navigateur** : migration
  `webview_flutter` → `flutter_inappwebview`. `shouldInterceptRequest` bloque scripts,
  images, pixels, XHR (pas seulement les navigations) ; `shouldOverrideUrlLoading` pour
  la page principale ; CSS de masquage via `injectCSSCode`, cookies tiers coupés.
- [x] **Phase 4 — Durcissement** : RST immédiat sur DoT (853), DoH (443) et DNS/TCP (53)
  vers tout résolveur capté (`Ipv4Tcp.buildRst`), au lieu d'un drop silencieux → repli
  instantané sur l'UDP/53 filtré. Liste de résolveurs élargie (~70 IP, `PUBLIC_DNS` +
  `DNS_BYPASS_ENDPOINTS`). RST conditionné par « Empêcher le contournement du DNS ».
  Reste : DNS-over-QUIC (UDP 853) traité par simple drop (repli QUIC rapide côté client).
- **Phase 5 — VPN « changer de pays » (BYOC WireGuard)** : W-Shield devient client
  WireGuard, l'utilisateur importe sa propre config (Proton VPN gratuit, Mullvad, VPS perso…).
  0 € d'infra, aucune responsabilité de nœud de sortie. Lib `com.wireguard.android:tunnel`
  (Apache-2.0) + `wireguard-go` (MIT) → **pas de changement de licence**.
  - [x] 5.1 — plomberie : `WgManager.kt` (GoBackend), pont MethodChannel
    (`wgValidate/wgConnect/wgDisconnect/wgStatus`), consentement VPN partagé,
    exclusion mutuelle avec `AdVpnService`.
  - [x] 5.2 — UI : `VpnCountryPage` (import `.conf` fichier + collage, liste de configs,
    connexion/déconnexion, stats rx/tx, « Vérifier mon IP », toggle DNS filtrant).
  - [~] 5.3 — polish : carte VPN sur le Dashboard (fait). Reste : notification
    dédiée, reconnexion au boot, détection de coupure.

- **Phase 6 — combler l'écart avec RethinkDNS / NetGuard**
  - [x] Nettoyage des paramètres de pistage dans le navigateur (`UrlCleaner`,
    `assets/browser/tracking_params.txt`) + toggle.
  - [x] Stubs anti-casse (GA, GTM, AdSense, Meta Pixel) au lieu d'une réponse vide.
  - [x] Correctif : les règles AdBlock scopées (`$domain=`, `$redirect`…) ne
    sont plus réduites à un blocage global (sur-blocage).
  - [x] Journal filtrable + actions par domaine (autoriser/bloquer d'un tap, copie).
  - [x] Sauvegarde / restauration des réglages (`BackupService`, JSON).
  - [x] **Bloqueur d'app par DNS** : `blockedApps`, `getConnectionOwnerUid`
    (5-tuple réel) pour attribuer chaque requête DNS à son app, sinkhole si
    l'app est bloquée. Fail-safe. **Testé OK sur SM-P613** (Coursera, Cursa).
    Limite : une app à DNS chiffré interne passe quand même.
  - [ ] Pare-feu par app complet (nécessite un forwarding userspace TCP/UDP — gros).
  - [ ] Filtrage HTTPS / MITM (écarté, fragile).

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
- [x] Signature release (keystore depuis `key.properties`)  ·  R8 abandonné (casse le démarrage)
- [x] Icône + écran de démarrage personnalisés (bouclier W-Shield + splash WKD)
- [ ] Soumission F-Droid (build reproductible, `metadata/*.yml` dans fdroiddata)
- [x] Updater interne (vérifie les releases GitHub)
- [ ] Traduction anglaise

## Éventuellement plus tard
- [ ] Portage iOS (Network Extension + Safari Content Blocker) — nécessite compte Apple 99 $/an
- [x] Mode DNS-over-HTTPS chiffré vers l'upstream (voir Phase 1)
- [ ] Sync des réglages via fichier exporté (pas de cloud)
