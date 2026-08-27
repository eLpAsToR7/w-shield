# Mise en route

État actuel (fait) :
- ✅ Flutter 3.47.1 installé dans `C:\src\flutter` (ajouté au PATH utilisateur)
- ✅ Android Studio + SDK 36 + ton téléphone (SM P613) branché en ADB Wi-Fi
- ✅ Scaffolding Android généré et configuré (`flutter create` + patch Gradle)
- ✅ `flutter analyze` : 0 problème — `flutter test` : 10/10
- ⏳ **Build APK à lancer par toi** (voir §2)

---

## 1. Ouvrir un terminal neuf

Le PATH a été modifié : **ferme et rouvre PowerShell** (ou VS Code) pour que
`flutter` soit reconnu. Vérifie :

```bash
flutter --version
```

## 2. Lancer l'app sur le téléphone

Téléphone en mode développeur + débogage USB (ou Wi-Fi déjà appairé). Puis :

```bash
cd "C:\Users\Rev_ WIlly DIEUDONNE\Desktop\ADS BLOCKEr"
flutter run
```

La **première** compilation Gradle télécharge Gradle + dépendances (~5-15 min).
Au 1ᵉʳ clic sur le bouclier, Android demande l'autorisation VPN → accepte.

> **Note** : je n'ai pas pu faire ce build depuis ma session — l'environnement
> qui exécute mes commandes bloque les sockets AF_UNIX, ce qui casse le démon
> Gradle (`Unable to establish loopback connection`). **Ton poste n'a pas ce
> problème** (Android Studio y compile normalement). Si jamais tu le rencontres,
> c'est côté antivirus/pare-feu d'entreprise — autorise `java.exe`.

## 3. Construire l'APK de distribution

```bash
flutter build apk --release
```
Sortie : `build\app\outputs\flutter-apk\app-release.apk`

APK signé avec la clé debug pour l'instant. Pour une vraie clé de release :
https://docs.flutter.dev/deployment/android#signing-the-app

## 4. Build automatique (gratuit)

Pousse le dépôt sur GitHub : `.github\workflows\build.yml` compile l'APK à
chaque push (onglet **Actions → Artifacts**). Le CI utilise un runner Linux qui
n'a pas le souci AF_UNIX.

## 5. Corrections attendues au 1ᵉʳ run

Le code Dart est vérifié. Le code Kotlin natif (VpnService, WorkManager, tuile)
n'a jamais été compilé — prévois 1-2 allers-retours sur des erreurs de
compilation Kotlin. Colle-moi les messages d'erreur, je corrige.

## Dépannage

| Symptôme | Solution |
|---|---|
| `flutter` non reconnu | rouvre le terminal (PATH), ou `C:\src\flutter\bin\flutter` |
| Build : `Unable to establish loopback connection` | pare-feu/AV bloque java — autorise `C:\Program Files\Android\Android Studio\jbr\bin\java.exe` |
| `Unresolved reference: work` | vérifie que `android/app/build.gradle.kts` contient le bloc `dependencies { implementation("androidx.work:...") }` |
| Aucune requête dans le Journal | l'app testée utilise DoH/DoT (DNS chiffré) — non filtrable sans root |
| Sites cassés | désactive la liste « AdGuard DNS », garde « OISD Small » |
| VPN se coupe en veille | Réglages Android → Batterie → AdsBlocker → « Sans restriction » |
