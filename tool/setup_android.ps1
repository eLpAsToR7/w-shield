# Prépare le projet après un clone frais.
# Usage :  powershell -ExecutionPolicy Bypass -File tool/setup_android.ps1
# Le dossier android/ est déjà dans le dépôt : pas besoin de `flutter create`.

$ErrorActionPreference = "Stop"
Set-Location (Split-Path $PSScriptRoot -Parent)

Write-Host "==> flutter pub get" -ForegroundColor Cyan
flutter pub get

Write-Host "==> icônes + splash" -ForegroundColor Cyan
dart run flutter_launcher_icons
dart run flutter_native_splash:create

Write-Host "==> analyse" -ForegroundColor Cyan
flutter analyze

Write-Host "`nOK. Pour une build release signée : crée android/key.properties" -ForegroundColor Cyan
Write-Host "(voir android/key.properties.example), puis :  flutter build apk --release --split-per-abi"
