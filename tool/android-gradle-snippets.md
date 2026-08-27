# Modifications Gradle à appliquer après `flutter create`

`flutter create` génère `android/app/build.gradle.kts` (Kotlin DSL, Flutter ≥ 3.29)
ou `android/app/build.gradle` (Groovy, versions plus anciennes). Applique le bloc
correspondant.

---

## 1. `android/app/build.gradle.kts` (Kotlin DSL)

```kotlin
android {
    namespace = "com.adsblocker.app"

    defaultConfig {
        applicationId = "com.adsblocker.app"
        minSdk = 24
        targetSdk = 34
        versionCode = 3
        versionName = "0.3.0"
    }

    // Pour un APK signé de distribution, voir SETUP.md §5.
}

dependencies {
    implementation("androidx.work:work-runtime-ktx:2.9.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")
}
```

## 1bis. `android/app/build.gradle` (Groovy)

```groovy
android {
    namespace "com.adsblocker.app"

    defaultConfig {
        applicationId "com.adsblocker.app"
        minSdkVersion 24
        targetSdkVersion 34
        versionCode 3
        versionName "0.3.0"
    }
}

dependencies {
    implementation "androidx.work:work-runtime-ktx:2.9.1"
    implementation "org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1"
}
```

---

## 2. Supprimer le code Kotlin généré en doublon

`flutter create` crée `android/app/src/main/kotlin/com/adsblocker/adsblocker/MainActivity.kt`.
Notre code est sous `com/adsblocker/app/`. Supprime le dossier généré :

```powershell
Remove-Item -Recurse -Force android/app/src/main/kotlin/com/adsblocker/adsblocker
```

## 3. Restaurer nos fichiers écrasés

```powershell
git checkout -- android/app/src/main/AndroidManifest.xml android/app/src/main/kotlin
```

## 4. (facultatif) Empêcher WorkManager de s'auto-initialiser deux fois

Rien à faire : WorkManager s'initialise via `androidx.startup`. Si un jour tu
ajoutes un `Configuration.Provider` custom, pense à retirer l'initializer par
défaut dans le manifest.
