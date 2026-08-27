# Mise en route (Windows, budget 0)

Tout est gratuit. Aucune inscription payante pour tester ou distribuer un APK.

## 1. Installer les outils

| Outil | Lien | Note |
|---|---|---|
| Flutter SDK ≥ 3.27 | https://docs.flutter.dev/get-started/install/windows | ajoute `flutter\bin` au PATH |
| Android Studio | https://developer.android.com/studio | SDK Android (API 34) + un émulateur |
| JDK 17+ | déjà installé | — |

```bash
flutter doctor
flutter doctor --android-licenses
```

## 2. Préparer le projet (script automatique)

Ce dépôt contient tout le code (`lib/` + natif Kotlin), mais **pas** les fichiers
Gradle (générés par Flutter). Depuis la racine du projet :

```bash
powershell -ExecutionPolicy Bypass -File tool/setup_android.ps1
```

Le script : lance `flutter create`, supprime le `MainActivity` généré en doublon,
restaure nos fichiers natifs, patche `build.gradle(.kts)` (package `com.adsblocker.app`,
`minSdk 24`, dépendances WorkManager + coroutines), puis `flutter pub get`.

> Si le patch automatique échoue, applique-le à la main : `tool/android-gradle-snippets.md`.

## 3. Lancer

```bash
flutter run
```

Au 1ᵉʳ clic sur le bouclier, Android affiche « … souhaite configurer une
connexion VPN ». Accepte. Le VPN est **local** : il ne fait que filtrer le DNS.

## 4. Construire l'APK

```bash
flutter build apk --release
```
Sortie : `build/app/outputs/flutter-apk/app-release.apk`.

Le workflow GitHub Actions (`.github/workflows/build.yml`) produit le même APK
à chaque push — récupérable dans l'onglet *Actions* > *Artifacts* (gratuit).

Pour signer proprement (obligatoire pour livrer des mises à jour) :
https://docs.flutter.dev/deployment/android#signing-the-app

## 5. Tests

```bash
flutter test          # parsing des listes
flutter analyze
```

## Dépannage

| Symptôme | Cause / solution |
|---|---|
| Aucune requête dans le Journal | l'app cible utilise DoH/DoT (DNS chiffré) — non filtrable sans root |
| Sites cassés | liste trop agressive → désactive AdGuard DNS, garde OISD Small |
| Le VPN se coupe en veille | Réglages Android → Batterie → AdsBlocker → « Sans restriction » |
| Navigateur : page blanche sur http | vérifie `usesCleartextTraffic="true"` dans le manifest |
| `Unresolved reference: work` | dépendance `androidx.work` non ajoutée (voir étape 2) |
| Doublon de classe `MainActivity` | supprime `android/app/src/main/kotlin/com/adsblocker/adsblocker/` |
