# Keep the page-to-app bridge methods (called from JavaScript).
-keepclassmembers class com.vbhartia.notedrop.PageBridge {
    @android.webkit.JavascriptInterface <methods>;
}
