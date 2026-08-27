# W-Shield — règles R8/ProGuard

# Code natif de l'app (services VPN, workers, tuile) — référencés par le manifest
# mais on garde tout par sécurité (petit volume).
-keep class digital.worldkonnekt.wshield.** { *; }

# Flutter embedding
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.**

# WorkManager : les Workers sont instanciés par réflexion
-keep class * extends androidx.work.ListenableWorker {
    <init>(android.content.Context, androidx.work.WorkerParameters);
}

# Coroutines
-keepclassmembers class kotlinx.coroutines.** { volatile <fields>; }
-dontwarn kotlinx.coroutines.**

# WebView (flutter_inappwebview) — garde les interfaces JS
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
-keep class com.pichillilorenzo.flutter_inappwebview_android.** { *; }
-dontwarn com.pichillilorenzo.flutter_inappwebview_android.**
