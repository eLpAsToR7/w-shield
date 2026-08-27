# Prépare le projet Android après un clone.
# Usage :  powershell -ExecutionPolicy Bypass -File tool/setup_android.ps1
# Prérequis : Flutter SDK dans le PATH, exécuté depuis la racine du projet.

$ErrorActionPreference = "Stop"
Set-Location (Split-Path $PSScriptRoot -Parent)

Write-Host "==> flutter create (scaffolding Android)" -ForegroundColor Cyan
flutter create --org com.adsblocker --project-name adsblocker --platforms=android .

Write-Host "==> Suppression du MainActivity généré en doublon" -ForegroundColor Cyan
$dup = "android/app/src/main/kotlin/com/adsblocker/adsblocker"
if (Test-Path $dup) { Remove-Item -Recurse -Force $dup }

Write-Host "==> Restauration de nos fichiers natifs" -ForegroundColor Cyan
git checkout -- android/app/src/main/AndroidManifest.xml android/app/src/main/kotlin

# --- Patch build.gradle(.kts) ---
$kts = "android/app/build.gradle.kts"
$gr  = "android/app/build.gradle"

function Patch-Gradle($path, $isKts) {
    $c = Get-Content $path -Raw

    if ($isKts) {
        $c = $c -replace 'namespace\s*=\s*"[^"]*"', 'namespace = "com.adsblocker.app"'
        $c = $c -replace 'applicationId\s*=\s*"[^"]*"', 'applicationId = "com.adsblocker.app"'
        $c = $c -replace 'minSdk\s*=\s*[^\r\n]+', 'minSdk = 24'
        $c = $c -replace 'targetSdk\s*=\s*[^\r\n]+', 'targetSdk = 34'
        if ($c -notmatch 'work-runtime-ktx') {
            $c = $c -replace '(?s)dependencies\s*\{', @"
dependencies {
    implementation("androidx.work:work-runtime-ktx:2.9.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")
"@
        }
    } else {
        $c = $c -replace 'namespace\s+"[^"]*"', 'namespace "com.adsblocker.app"'
        $c = $c -replace 'applicationId\s+"[^"]*"', 'applicationId "com.adsblocker.app"'
        $c = $c -replace 'minSdkVersion\s+[^\r\n]+', 'minSdkVersion 24'
        $c = $c -replace 'targetSdkVersion\s+[^\r\n]+', 'targetSdkVersion 34'
        if ($c -notmatch 'work-runtime-ktx') {
            $c = $c -replace '(?s)dependencies\s*\{', @"
dependencies {
    implementation "androidx.work:work-runtime-ktx:2.9.1"
    implementation "org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1"
"@
        }
    }
    Set-Content $path $c -Encoding utf8
    Write-Host "    patché : $path" -ForegroundColor Green
}

if (Test-Path $kts)      { Patch-Gradle $kts $true }
elseif (Test-Path $gr)   { Patch-Gradle $gr  $false }
else { Write-Warning "build.gradle introuvable — patch manuel (voir tool/android-gradle-snippets.md)" }

Write-Host "==> flutter pub get" -ForegroundColor Cyan
flutter pub get

Write-Host "`nOK. Lance :  flutter run" -ForegroundColor Cyan
