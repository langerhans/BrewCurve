# kotlinx.serialization ships its own R8 rules; nothing app-specific needed.
# Keep line numbers for readable crash stack traces.
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile

# Tesseract / Leptonica are called from native code (JNI).
-keep class com.googlecode.tesseract.android.** { *; }
-keep class com.googlecode.leptonica.android.** { *; }

# The Anthropic SDK reads and writes its models with Jackson (reflection).
-keep class com.anthropic.** { *; }
-keep class com.fasterxml.jackson.** { *; }
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod
-dontwarn com.fasterxml.jackson.**
-dontwarn org.slf4j.**
-dontwarn java.beans.**
-dontwarn java.lang.reflect.AnnotatedParameterizedType
-dontwarn java.lang.reflect.AnnotatedType
-dontwarn com.github.victools.**

# WorkManager (used by the widgets) creates its database, workers and input mergers by name, through their constructors.
# R8 removes those: the app then crashes at launch, or the widgets stay empty.
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class * extends androidx.work.InputMerger { <init>(); }
-keep class * extends androidx.work.ListenableWorker { <init>(android.content.Context, androidx.work.WorkerParameters); }

# Glance finds the widgets on the home screen by class name. R8 would merge ours into one class, so each update would
# reach all of them, and a widget could show another one's content.
-keep class * extends androidx.glance.appwidget.GlanceAppWidget
