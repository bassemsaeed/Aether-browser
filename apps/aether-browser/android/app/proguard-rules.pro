# Keep explicit Android manifest & Flutter embedding entrypoints
-keep class com.aether.aether_browser.MainActivity { *; }
-keep class com.aether.aether_browser.MediaPlaybackService { *; }

# Keep JNI/annotation-marked entrypoints (supplements GeckoView & Flutter AAR consumer rules)
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod
-keep @interface org.mozilla.gecko.annotation.WrapForJNI
-keep @org.mozilla.gecko.annotation.WrapForJNI class * { *; }
-keepclassmembers class * {
    @org.mozilla.gecko.annotation.WrapForJNI *;
}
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
