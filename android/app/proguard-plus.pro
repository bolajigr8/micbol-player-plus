# MICBOL Player Plus only (D-40). youtubedl-android unpacks Python / ffmpeg with Apache Commons Compress (its zip
# "extra fields" are made by reflection) and reads JSON with Jackson. R8 must not rename or remove them, or the
# release app crashes with "class … is not a concrete class" when the downloader gets ready.
-keep class com.yausername.** { *; }
-keep class org.apache.commons.compress.archivers.zip.** { *; }
-keep class com.fasterxml.jackson.** { *; }
-keepattributes Signature, InnerClasses, EnclosingMethod, *Annotation*
-dontwarn com.fasterxml.jackson.databind.ext.**
-dontwarn org.apache.commons.compress.**
