# Flutter wrapper
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.**  { *; }
-keep class io.flutter.util.**  { *; }
-keep class io.flutter.view.**  { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.**  { *; }
-dontwarn io.flutter.**

# Play Core (deferred components referenced by Flutter engine)
-dontwarn com.google.android.play.core.**

# AndroidX WorkManager & Room (used by Google Mobile Ads SDK)
-keep class androidx.work.** { *; }
-keepclassmembers class androidx.work.** { *; }
-keep class androidx.work.impl.** { *; }
-keepclassmembers class androidx.work.impl.** { *; }
-keep class androidx.work.impl.WorkDatabase_Impl { *; }
-keepclassmembers class androidx.work.impl.WorkDatabase_Impl { *; }
-keep class * extends androidx.work.Worker { *; }
-keep class * extends androidx.work.ListenableWorker { *; }
-keep class * extends androidx.room.RoomDatabase { *; }
-keep class androidx.room.MultiInstanceInvalidationService { *; }
-dontwarn androidx.work.**
-dontwarn androidx.room.**

# Google Play Services & AdMob
-keep class com.google.android.gms.ads.** { *; }
-dontwarn com.google.android.gms.ads.**

# Purchases / RevenueCat
-keep class com.revenuecat.purchases.** { *; }
-dontwarn com.revenuecat.purchases.**

# Flutter Secure Storage & Security Crypto (Keystore auth token persistence in release builds)
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keep class androidx.security.crypto.** { *; }
-dontwarn androidx.security.crypto.**

# Firebase
-keep class com.google.firebase.** { *; }
-dontwarn com.google.firebase.**

# Google Sign-In & Auth
-keep class com.google.android.gms.auth.api.** { *; }
-dontwarn com.google.android.gms.auth.api.**

# ML Kit / Mobile Scanner
-keep class com.google.mlkit.** { *; }
-dontwarn com.google.mlkit.**

# Preserve AndroidX EdgeToEdge so R8 does not strip/obfuscate enableEdgeToEdge()
-keep class androidx.activity.EdgeToEdge { *; }
-keep class androidx.activity.SystemBarStyle { *; }


