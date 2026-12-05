# Keep ML Kit & Barcode Scanning classes (prevents R8 NPE in release builds)
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_barcode.** { *; }
-keep class com.google.android.gms.internal.mlkit_** { *; }
-keep class com.google.android.gms.vision.** { *; }
-keep class * implements com.google.firebase.components.ComponentRegistrar { *; }
-keep class com.google.android.libraries.barhopper.** { *; }

# Keep mobile_scanner plugin and CameraX classes
-keep class dev.steenbakker.mobile_scanner.** { *; }
-keep class androidx.camera.** { *; }
-keepclassmembers class * extends androidx.camera.core.impl.CameraConfig { *; }

# Keep local notifications & workmanager classes
-keep class com.dexterous.** { *; }
-keep class dev.fluttercommunity.workmanager.** { *; }
