# Flutter standard ProGuard rules
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class com.google.firebase.** { *; }
-dontwarn io.flutter.embedding.**

# Remove Log outputs for security (Release builds)
-assumenosideeffects class android.util.Log {
    public static *** d(...);
    public static *** v(...);
    public static *** i(...);
    public static *** w(...);
    public static *** e(...);
}

# General Android rules
-keepattributes Signature, Exceptions, *Annotation*
-dontwarn android.support.**
-dontwarn androidx.**

# Alarm, Workmanager & Notifications
-keep class com.gdelataillade.alarm.** { *; }
-keep class dev.fluttercommunity.workmanager.** { *; }
-keep class androidx.work.** { *; }

# Sqflite & SQLCipher (Database)
-keep class net.sqlcipher.** { *; }
-keep class net.sqlcipher.database.** { *; }
-keep class com.davidmartos96.sqflite_sqlcipher.** { *; }
-keep class com.tekartik.sqflite.** { *; }

# Flutter Secure Storage
-keep class com.it_nomads.fluttersecurestorage.** { *; }

# Permission Handler
-keep class com.baseflow.permissionhandler.** { *; }

# UI & Neumorphic
-keep class com.tuancao.flutter_neumorphic_plus.** { *; }

# Home Widget - CRITICAL: Keep widget classes to prevent R8 from obfuscating/moving them
# Without these rules, the AndroidManifest references will break in release builds
-keep class es.antonborri.home_widget.** { *; }
-keep class com.notecaller.app.MainActivity { *; }
-keep class com.notecaller.app.NativeCallNotificationManager { *; }
-keep class com.notecaller.app.HomeNoteWidgetProvider { *; }
-keep class com.notecaller.app.HomeNoteWidgetProvider$** { *; }
-keep class com.notecaller.app.NaturalNoteWidgetProvider { *; }
-keep class com.notecaller.app.NaturalNoteWidgetProvider$** { *; }
-keep class com.notecaller.app.TextCaptureActivity { *; }
-keep class com.notecaller.app.WidgetRemoteViewsService { *; }
-keep class com.notecaller.app.WidgetRemoteViewsFactory { *; }
-keep class com.notecaller.app.WidgetRemoteViewsFactory$** { *; }
-keep class com.notecaller.app.WidgetItemRenderer { *; }
-keep class com.notecaller.app.WidgetItemRenderer$** { *; }

# Security & System
-keep class com.krrishna.safe_device.** { *; }

# Audio & Media
-keep class com.tundralabs.fluttertts.** { *; }
-keep class com.llfbandit.record.** { *; }
-keep class xyz.luan.audioplayers.** { *; }
-keep class com.mr.flutter.plugin.filepicker.** { *; }
-keep class io.flutter.plugins.videoplayer.** { *; }

# Kotlin & Coroutines (Essential for plugin stability)
-keep class kotlinx.coroutines.** { *; }
-dontwarn kotlinx.coroutines.**
-dontwarn kotlin.**

# Prevent aggressive removal of standard Android components
-keepnames class * extends android.app.Activity
-keepnames class * extends android.app.Application
-keepnames class * extends android.app.Service
-keepnames class * extends android.content.BroadcastReceiver
-keepnames class * extends android.content.ContentProvider

# Suppress warnings for common missing optional dependencies
-dontwarn java.lang.invoke.**
-dontwarn javax.annotation.**
-dontwarn sun.misc.**
-dontwarn org.bouncycastle.**
-dontwarn org.junit.**
-dontwarn org.mockito.**
-dontwarn android.test.**
-dontwarn com.squareup.okhttp.**
-dontwarn okio.**
-dontwarn retrofit2.**
-dontwarn com.google.errorprone.annotations.**
-dontwarn com.google.j2objc.annotations.**
-dontwarn org.codehaus.mojo.animal_sniffer.IgnoreJRERequirement

# Fix for Apache Tika / javax.xml stream error (likely from file_picker or similar)
-dontwarn javax.xml.stream.**
-dontwarn org.apache.tika.**

# ========================================
# ANTI-REVERSING ADDITIONAL RULES
# ========================================

# Rename source file attribute to hide original file names
-renamesourcefileattribute SourceFile

# Keep minimal stack trace line info for crash reporting while renaming sources
-keepattributes LineNumberTable

# Repackage obfuscated classes into a neutral package to hide structure
-repackageclasses 'com.notecaller.app.o'
-allowaccessmodification

# Remove local variable debug info
-keepattributes !LocalVariableTable,!LocalVariableTypeTable

# Optimize aggressively
-optimizations !code/simplification/arithmetic,!code/simplification/cast,!field/*,!class/merging/*
-optimizationpasses 5

# Obfuscate native method names where possible
-keepclasseswithmembernames class * {
    native <methods>;
}

# Keep parcelable implementations
-keepclassmembers class * implements android.os.Parcelable {
    public static final android.os.Parcelable$Creator CREATOR;
}
