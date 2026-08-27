# Soumettre W-Shield à F-Droid

F-Droid = catalogue libre, gratuit, large audience. Le processus est **long
(plusieurs semaines de revue)** et exige que la build soit **reproductible sur
leur serveur** (pas de binaire pré-compilé).

## Pré-requis
- Dépôt **public** sur GitHub : `eLpAsToR7/w-shield`
- Licence libre : ✅ GPL-3.0-or-later (`LICENSE.md`)
- Aucune dépendance à des services propriétaires (Firebase, GMS…) : ✅
- Des **tags de version** `vX.Y.Z` sur les commits publiés : voir workflow release

## Étapes

1. **Rendre le repo public** (GitHub → Settings → Danger Zone → Change visibility).

2. **Créer au moins une release taguée** (`git tag v0.4.0 && git push --tags`)
   pour que F-Droid ait un point de build.

3. **Récupérer l'empreinte de ta clé de signature** :
   ```bash
   & (Get-ChildItem "$env:LOCALAPPDATA\Android\Sdk\build-tools\*\apksigner.bat" | Select-Object -Last 1) verify --print-certs "build\app\outputs\flutter-apk\app-arm64-v8a-release.apk"
   ```
   Note le `SHA-256` et remplace `PLACEHOLDER_SHA256_DE_TA_CLE` dans
   `fdroid/digital.worldkonnekt.wshield.yml` (F-Droid vérifie que l'APK que tu
   publies est signé par la même clé).

4. **Forker `https://gitlab.com/fdroid/fdroiddata`**, y copier la recette :
   `metadata/digital.worldkonnekt.wshield.yml` (contenu de `fdroid/…yml`).

5. **Tester la build localement** avec l'outil F-Droid (Docker) :
   ```bash
   git clone https://gitlab.com/fdroid/fdroidserver
   # suivre https://f-droid.org/docs/Building_Applications
   fdroid build -v -l digital.worldkonnekt.wshield
   ```
   Ça échoue souvent au premier essai (SDK Flutter, NDK, versions) — itérer sur
   la section `Builds:` de la recette.

6. **Ouvrir une Merge Request** sur `fdroiddata`. Un mainteneur F-Droid relit,
   demande des ajustements, puis l'app entre au catalogue.

## Notes Flutter + F-Droid
- F-Droid provisionne le SDK Flutter via `srclibs: [flutter@stable]`.
- La `signingConfigs` de `build.gradle.kts` doit être neutralisée pendant la
  build F-Droid (ils signent avec **leur** clé de repo, pas la tienne) — géré
  par le `prebuild:` de la recette.
- Docs officielles : https://f-droid.org/docs/Reproducible_Builds/ et
  https://gitlab.com/fdroid/wiki/-/wikis/HOWTO:-Flutter
