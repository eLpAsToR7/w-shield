# AdsBlocker — Bloqueur de pubs / trackers / spam (Android)

Application Android (APK, sans root) qui bloque les publicités, traqueurs, domaines de spam
et scripts de bannières cookies **dans toutes les applications et navigateurs** de l'appareil.

Fonctionne via un **VPN local** (`VpnService`) : aucun trafic ne quitte l'appareil vers un
serveur tiers, le VPN sert uniquement à intercepter et filtrer les requêtes DNS localement.

> Interface : **Flutter**. Cœur réseau : **Kotlin natif** (obligatoire, aucun framework
> cross-platform ne donne accès au tunnel VPN).

---

## Ce que ça bloque

| Niveau | Couverture | Statut |
|---|---|---|
| **DNS** | Domaines de pub/tracking/spam → toutes les apps + navigateurs | 🟢 fait (v0.2) |
| **Cosmétique + cookies** | Blocs pub masqués + bannières cookies supprimées **dans le navigateur intégré** | 🟢 fait (v0.3) |
| **Contenu HTTP/HTTPS des autres apps** | Masquage d'éléments hors navigateur (proxy + CA locale) | 🔴 v0.4, non commencé, fragile |

### Limites assumées (imposées par Android, pas par le code)
- Sans root, on ne peut pas filtrer *à l'intérieur* d'une connexion HTTPS d'une autre app
  sans un proxy MITM + un certificat que l'utilisateur installe **à la main**. Beaucoup
  d'apps (banques, réseaux sociaux) refusent ce certificat (*certificate pinning*).
- Le blocage DNS ne peut pas cacher une pub servie depuis le **même domaine** que le contenu
  (ex. pubs Facebook/YouTube first-party). Ça, seul un filtrage cosmétique le fait.
- Le **DNS chiffré (DoH/DoT)** d'une autre app contourne le filtre : on n'intercepte
  que le DNS en clair (port 53). Les résolveurs publics courants codés en dur
  (8.8.8.8, 1.1.1.1, …) sont malgré tout captés et re-routés.
- Le **trafic IPv6** est bloqué entièrement par défaut (réglage) pour éviter les
  fuites de requêtes DNS via IPv6 — désactivable dans Réglages.
- **Google Play interdit** ce type d'app → distribution par APK direct ou F-Droid.

---

## Architecture

```
┌───────────────────────────────────────────────┐
│                Flutter UI (lib/)              │
│  Dashboard+graphe · Navigateur · Filtres ·    │
│  Journal · Réglages (DNS, IPv6, apps exclues) │
│  FilterListRepository : télécharge/compile    │
│     -> compiled_hosts.txt  (moteur DNS)       │
│     -> compiled_cosmetic.json (navigateur)    │
└───────────────┬───────────────────────────────┘
                │ MethodChannel + EventChannel ("adsblocker/vpn")
┌───────────────▼───────────────────────────────┐
│            Android natif (Kotlin)            │
│                                              │
│  AdVpnService (VpnService)                    │
│  ├─ readLoop  -> pool de 8 threads            │
│  ├─ DnsPacketProxy : IPv4/UDP/DNS, bloque ou  │
│  │                   relaie (socket protégé)  │
│  ├─ DnsCodec / Ipv4Udp : forge les réponses   │
│  └─ BlocklistEngine : match domaine+sous-dom. │
│                                              │
│  StatsStore        : compteurs + histo 24 h   │
│  FilterUpdateWorker: refresh listes (WorkMgr) │
│  QuickTileService  : tuile Réglages rapides   │
│  BootReceiver      : redémarrage au boot      │
└──────────────────────────────────────────────┘
```

### Flux d'une requête DNS
1. Une app résout `ads.example.com`.
2. Le paquet UDP:53 arrive sur l'interface `tun`.
3. `DnsPacketProxy` extrait le nom demandé.
4. `BlocklistEngine.isBlocked(name)` →
   - **bloqué** : on répond immédiatement `0.0.0.0` / `NXDOMAIN` (pas de connexion réseau).
   - **autorisé** : le paquet est relayé vers le DNS upstream via un socket `protect()`é,
     la réponse est réinjectée dans `tun`.
5. Compteur `blocked++` envoyé à Flutter via l'`EventChannel`.

---

## Sources de listes (gratuites)

| Liste | Usage | URL |
|---|---|---|
| StevenBlack hosts | pubs + malware + fakenews | `https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts` |
| AdGuard DNS filter | pubs/trackers mobiles | `https://filters.adtidy.org/extension/chromium/filters/15.txt` |
| OISD basic | équilibré, peu de casse | `https://big.oisd.nl` |
| EasyList / EasyPrivacy | cosmétique (v2, navigateur) | `https://easylist.to/easylist/easylist.txt` |

Toutes sont mises en cache localement dans `filesDir/filters/`.

---

## Développement

### Prérequis (tous gratuits)
- Flutter SDK ≥ 3.19  — https://docs.flutter.dev/get-started/install/windows
- Android Studio + Android SDK (API 34), un émulateur ou un téléphone en mode dev.
- JDK 17+ (déjà présent).

### Lancer
```bash
flutter pub get
flutter run            # sur appareil/émulateur Android
```
Au premier démarrage du VPN, Android affiche une demande de consentement système : normal.

### Build APK de distribution
```bash
flutter build apk --release
# sortie : build/app/outputs/flutter-apk/app-release.apk
```

Voir [ROADMAP.md](ROADMAP.md) pour l'état d'avancement détaillé.

## Légal
Outil de contrôle de son propre appareil. Le blocage de publicités est légal pour
l'utilisateur final. Ne pas redistribuer sur Google Play (violation des CGU).
