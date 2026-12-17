# youtubedl-android reads yt-dlp's JSON output into these classes with Jackson
# (reflection), and loads its native Python libraries by name.
-keep class com.yausername.** { *; }
# Commons Compress (unpacks the bundled Python) creates zip "extra field"
# classes by name at runtime; stripping them crashes the app on startup.
-keep class org.apache.commons.compress.** { *; }
-keep class org.apache.commons.io.** { *; }
-keep class com.fasterxml.jackson.** { *; }
-keepattributes *Annotation*, Signature, InnerClasses, EnclosingMethod
-dontwarn com.fasterxml.jackson.databind.**
-dontwarn org.apache.commons.**
-dontwarn java.beans.**
