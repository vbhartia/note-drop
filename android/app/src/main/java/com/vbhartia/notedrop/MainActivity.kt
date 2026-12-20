package com.vbhartia.notedrop

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.print.PrintAttributes
import android.print.PrintManager
import android.view.View
import android.view.WindowManager
import android.webkit.JavascriptInterface
import android.webkit.PermissionRequest
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.webkit.WebViewAssetLoader
import androidx.webkit.WebViewClientCompat

/**
 * Note Drop for Android: the same game as the website, bundled in the app so it
 * works offline. The page is served from https://appassets.androidplatform.net,
 * a secure origin, so the microphone (getUserMedia) and saved progress
 * (localStorage) work just like in a browser.
 */
class MainActivity : ComponentActivity() {

    private lateinit var webView: WebView
    private var pendingMicRequest: PermissionRequest? = null

    private val micPermission =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            val request = pendingMicRequest ?: return@registerForActivityResult
            pendingMicRequest = null
            if (granted) {
                request.grant(arrayOf(PermissionRequest.RESOURCE_AUDIO_CAPTURE))
            } else {
                request.deny() // the page then explains how to allow the mic in Settings
            }
        }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(Color.TRANSPARENT)
        )
        super.onCreate(savedInstanceState)

        // Kids play with the tablet on the music stand: don't let the screen sleep mid-song.
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        webView = WebView(this).apply {
            setBackgroundColor(BRAND_RED)
            overScrollMode = View.OVER_SCROLL_NEVER
        }
        setContentView(webView)

        // Keep the game clear of the status bar, navigation bar and camera cutout.
        val root = window.decorView
        root.setBackgroundColor(BRAND_RED)
        ViewCompat.setOnApplyWindowInsetsListener(webView) { v, insets ->
            val bars = insets.getInsets(
                WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout()
            )
            v.setPadding(bars.left, bars.top, bars.right, bars.bottom)
            WindowInsetsCompat.CONSUMED
        }

        val assetLoader = WebViewAssetLoader.Builder()
            .addPathHandler("/assets/", WebViewAssetLoader.AssetsPathHandler(this))
            .build()

        webView.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true          // saved progress and settings
            mediaPlaybackRequiresUserGesture = false
            allowFileAccess = false
            allowContentAccess = false
            textZoom = 100                    // the game sizes its own text
            userAgentString = "$userAgentString NoteDropAndroid"
        }

        webView.addJavascriptInterface(PageBridge(this), "NDAndroid")

        webView.webViewClient = object : WebViewClientCompat() {
            override fun shouldInterceptRequest(
                view: WebView, request: WebResourceRequest
            ): WebResourceResponse? = assetLoader.shouldInterceptRequest(request.url)

            // Kids app: never leave the app. Only the bundled pages load; outside
            // links (web, email, other apps) are blocked.
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
                !isBundled(request.url)
        }

        webView.webChromeClient = object : WebChromeClient() {
            override fun onPermissionRequest(request: PermissionRequest) {
                runOnUiThread {
                    val wantsMic = PermissionRequest.RESOURCE_AUDIO_CAPTURE in request.resources
                    if (!wantsMic || !isBundled(request.origin)) {
                        request.deny()
                        return@runOnUiThread
                    }
                    val has = ContextCompat.checkSelfPermission(
                        this@MainActivity, Manifest.permission.RECORD_AUDIO
                    ) == PackageManager.PERMISSION_GRANTED
                    if (has) {
                        request.grant(arrayOf(PermissionRequest.RESOURCE_AUDIO_CAPTURE))
                    } else {
                        pendingMicRequest?.deny()
                        pendingMicRequest = request
                        micPermission.launch(Manifest.permission.RECORD_AUDIO)
                    }
                }
            }
        }

        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                if (webView.canGoBack()) {
                    webView.goBack()
                } else {
                    isEnabled = false
                    onBackPressedDispatcher.onBackPressed()
                }
            }
        })

        if (savedInstanceState != null) {
            webView.restoreState(savedInstanceState)
        } else {
            webView.loadUrl(START_URL)
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        webView.saveState(outState)
    }

    override fun onResume() {
        super.onResume()
        webView.onResume()
    }

    override fun onPause() {
        webView.onPause()
        super.onPause()
    }

    override fun onDestroy() {
        webView.destroy()
        super.onDestroy()
    }

    /** Opens the system print screen for the page that's showing (the key stickers). */
    fun printPage() {
        runOnUiThread {
            val printManager = getSystemService(Context.PRINT_SERVICE) as PrintManager
            val adapter = webView.createPrintDocumentAdapter("Note Drop key stickers")
            printManager.print(
                "Note Drop key stickers", adapter,
                PrintAttributes.Builder().setMediaSize(PrintAttributes.MediaSize.NA_LETTER).build()
            )
        }
    }

    private fun isBundled(uri: Uri?): Boolean =
        uri != null && uri.scheme == "https" && uri.host == WebViewAssetLoader.DEFAULT_DOMAIN

    companion object {
        private const val START_URL = "https://${WebViewAssetLoader.DEFAULT_DOMAIN}/assets/web/index.html"
        private val BRAND_RED = Color.parseColor("#E63B2E")
    }
}

/** Page -> app messages. Only the bundled pages are ever loaded, so only they can call these. */
class PageBridge(private val activity: MainActivity) {
    @JavascriptInterface
    fun print() = activity.printPage()
}
