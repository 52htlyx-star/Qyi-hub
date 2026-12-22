# Keep JavascriptInterface bridge methods intact
-keepattributes JavascriptInterface, *Annotation*, Signature, SourceFile, LineNumberTable

-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}

-keep class com.qyi.app.** { *; }
-dontwarn org.slf4j.**
