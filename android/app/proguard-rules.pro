# ==========================================
# FLUTTER ENGINE & PLUGINS
# ==========================================
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.embedding.**

# ==========================================
# FIREBASE, LOCAL NOTIFICATIONS & RINGTONE PLAYER
# ==========================================
-keep class com.dexterous.** { *; }
-keep class com.google.firebase.** { *; }
-keep class io.inway.ringtone.player.** { *; }
-keepattributes *Annotation*, Signature, InnerClasses, EnclosingMethod
-keep,allowobfuscation,allowshrinking class com.google.gson.reflect.TypeToken
-keep,allowobfuscation,allowshrinking class * extends com.google.gson.reflect.TypeToken
-keepclassmembers,allowobfuscation class * {
    @com.google.gson.annotations.SerializedName <fields>;
}

# ==========================================
# OKHTTP / SOCKET.IO / COROUTINES
# ==========================================
-dontwarn okhttp3.**
-dontwarn okio.**
-dontwarn javax.annotation.**
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**

# ==========================================
# STRIP ANDROID DEBUG LOGS IN RELEASE
# ==========================================
-assumenosideeffects class android.util.Log {
    public static boolean isLoggable(java.lang.String, int);
    public static int v(...);
    public static int d(...);
    public static int i(...);
    public static int w(...);
}

# Keep line numbers for Google Play Console ReTrace mapping.txt
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile