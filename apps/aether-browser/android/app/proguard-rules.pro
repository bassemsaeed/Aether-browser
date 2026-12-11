# Keep explicit Android manifest & Flutter embedding entrypoints
-keep class com.aether.aether_browser.MainActivity { *; }
-keep class com.aether.aether_browser.MediaPlaybackService { *; }
-keep class io.flutter.** { *; }

# Keep Mozilla GeckoView & internal Gecko gfx/JNI/Binder classes intact
# (GeckoView's AAR consumer rules do not cover all org.mozilla.gecko.gfx.* native lookups)
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod
-keep class org.mozilla.** { *; }
-keep interface org.mozilla.** { *; }
-keep @androidx.annotation.Keep class * { *; }
-keepclassmembers class * {
    @androidx.annotation.Keep *;
}

# Strip verbose/debug/info logging in release builds
-assumenosideeffects class android.util.Log {
    public static int v(...);
    public static int d(...);
    public static int i(...);
}

-dontwarn org.mozilla.**
-dontwarn javax.annotation.**
-dontwarn com.google.errorprone.**
-dontwarn com.google.android.play.core.**
