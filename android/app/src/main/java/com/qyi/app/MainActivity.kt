package com.qyi.app

import android.Manifest
import android.annotation.SuppressLint
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Toast
import androidx.activity.OnBackPressedCallback
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.ContextCompat
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

class MainActivity : AppCompatActivity() {

    private lateinit var webView: WebView
    private lateinit var updater: InAppUpdater
    private var fileCallback: ValueCallback<Array<Uri>>? = null
    private var pausedAtMs: Long = 0L
    private var lastBackPressMs: Long = 0L

    private val filePickerLauncher = registerForActivityResult(
        ActivityResultContracts.GetContent()
    ) { uri: Uri? ->
        fileCallback?.onReceiveValue(if (uri != null) arrayOf(uri) else null)
        fileCallback = null
    }

    private val notifPermissionLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { /* 静默处理，不影响正常使用 */ }

    private val unknownSourceLauncher = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) {
        if (::updater.isInitialized) {
            updater.onUnknownSourcePermissionResult()
        }
    }

    @Volatile
    private var currentWebOriginTrusted: Boolean = true

    private fun isTrustedWebOrigin(rawUrl: String?): Boolean {
        if (rawUrl.isNullOrBlank()) return false
        if (rawUrl.startsWith("about:blank")) return true
        return try {
            val u = Uri.parse(rawUrl)
            val scheme = (u.scheme ?: "").lowercase()
            val host = (u.host ?: "").lowercase()
            scheme == "https" && (
                host == "untitledcompany.studio" ||
                host.endsWith(".untitledcompany.studio") ||
                host == "qyi-hub.pages.dev"
            )
        } catch (_: Exception) {
            false
        }
    }

    private fun isTrustedApkUri(uri: Uri?): Boolean {
        if (uri == null) return false
        val scheme = (uri.scheme ?: "").lowercase()
        val host = (uri.host ?: "").lowercase()
        val path = (uri.path ?: "").lowercase()
        if (scheme != "https" || !path.endsWith(".apk")) return false
        return host == "untitledcompany.studio" ||
            host.endsWith(".untitledcompany.studio") ||
            host == "qyi-hub.pages.dev" ||
            (host == "github.com" && path.startsWith("/52htlyx-star/qyi-hub/")) ||
            host.endsWith(".githubusercontent.com")
    }

    inner class QyiJsBridge {
        @JavascriptInterface
        fun getVersionName(): String = if (currentWebOriginTrusted) BuildConfig.VERSION_NAME else ""

        @JavascriptInterface
        fun getVersionCode(): Int = if (currentWebOriginTrusted) BuildConfig.VERSION_CODE else 0

        @JavascriptInterface
        fun getUiRev(): Int =
            if (!currentWebOriginTrusted) 0
            else getSharedPreferences("qyi_hot_prefs", MODE_PRIVATE).getInt("ui_rev", 0)

        @JavascriptInterface
        fun getRemoteConfig(): String =
            if (!currentWebOriginTrusted) "{}"
            else (getSharedPreferences("qyi_hot_prefs", MODE_PRIVATE).getString("remote_config", "{}") ?: "{}")

        @JavascriptInterface
        fun checkUpdate() {
            if (!currentWebOriginTrusted) return
            runOnUiThread { checkUpdateManually() }
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        @Suppress("DEPRECATION")
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)

        updater = InAppUpdater(this, unknownSourceLauncher)
        updater.cleanupOldApks()

        val isNight = (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES
        val bgHex = if (isNight) "#121417" else "#F5F3EE"
        val inkHex = if (isNight) "#E4E6EA" else "#2B2D31"
        val mutedHex = if (isNight) "#8B919B" else "#8A8F98"
        val accentHex = if (isNight) "#82B5AC" else "#5B8C85"
        window.decorView.setBackgroundColor(Color.parseColor(bgHex))

        webView = WebView(this).apply {
            setBackgroundColor(Color.parseColor(bgHex))
        }
        setContentView(webView)
        showWarmSplash(bgHex, inkHex, mutedHex, accentHex)

        val settings = webView.settings
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.databaseEnabled = true
        settings.allowFileAccess = false
        settings.allowContentAccess = true
        settings.cacheMode = WebSettings.LOAD_DEFAULT
        settings.mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW

        webView.addJavascriptInterface(QyiJsBridge(), "QyiApp")

        val cm = CookieManager.getInstance()
        cm.setAcceptCookie(true)
        cm.setAcceptThirdPartyCookies(webView, true)

        webView.webViewClient = object : WebViewClient() {
            override fun onPageStarted(view: WebView?, url: String?, favicon: android.graphics.Bitmap?) {
                currentWebOriginTrusted = isTrustedWebOrigin(url)
                super.onPageStarted(view, url, favicon)
            }

            override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
                val uri = request?.url ?: return false
                val path = (uri.path ?: "").lowercase()
                if (path.endsWith(".apk")) {
                    if (isTrustedApkUri(uri)) {
                        updater.startDownloadAndInstall("", uri.toString())
                    } else {
                        Toast.makeText(this@MainActivity, "已拦截非官方来源安装包链接", Toast.LENGTH_LONG).show()
                    }
                    return true
                }
                return false
            }

            override fun onReceivedError(
                view: WebView?,
                request: WebResourceRequest?,
                error: WebResourceError?
            ) {
                if (request?.isForMainFrame == true) {
                    val url = request.url?.toString() ?: ""
                    val hubBase = BuildConfig.HUB_BASE_URL.trimEnd('/')
                    if (!url.startsWith(hubBase)) {
                        // 隧道失效或主机断线时，优雅回退至 Qyi 休息页，杜绝原生白屏报错
                        view?.loadUrl("$hubBase/?app=1&offline=1")
                    }
                }
            }
        }
        webView.webChromeClient = object : WebChromeClient() {
            override fun onShowFileChooser(
                vw: WebView?,
                filePathCallback: ValueCallback<Array<Uri>>?,
                fileChooserParams: FileChooserParams?
            ): Boolean {
                fileCallback?.onReceiveValue(null)
                fileCallback = filePathCallback
                filePickerLauncher.launch("*/*")
                return true
            }
        }

        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                webView.evaluateJavascript(
                    "(function(){return window.handleAndroidBack ? !!window.handleAndroidBack() : false;})()"
                ) { res ->
                    if (res == "true") return@evaluateJavascript
                    val curUrl = webView.url ?: ""
                    if (webView.canGoBack() && !curUrl.startsWith("about:blank")) {
                        webView.goBack()
                    } else {
                        val now = System.currentTimeMillis()
                        if (now - lastBackPressMs < 2000L) {
                            finish()
                        } else {
                            lastBackPressMs = now
                            Toast.makeText(this@MainActivity, "再按一次退出 Qyi", Toast.LENGTH_SHORT).show()
                        }
                    }
                }
            }
        })

        requestNotifIfNeeded()
        scheduleBackgroundWatcher()
        fetchStatusAndLoad()
    }

    private fun showWarmSplash(bgHex: String, inkHex: String, mutedHex: String, accentHex: String) {
        val html = """
            <!DOCTYPE html>
            <html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
            <style>
              html,body{margin:0;height:100%;background:$bgHex;color:$inkHex;display:flex;align-items:center;justify-content:center;
                font-family:system-ui,-apple-system,sans-serif;user-select:none}
              .wrap{text-align:center;animation:fade .35s ease}
              .dot{width:14px;height:14px;border-radius:50%;background:$accentHex;margin:0 auto 18px;
                box-shadow:0 0 0 0 $accentHex;animation:pulse 2.2s ease-in-out infinite}
              .t{font-size:20px;font-weight:600;letter-spacing:1.2px}
              .s{font-size:12px;color:$mutedHex;margin-top:8px;letter-spacing:.4px}
              @keyframes pulse{0%,100%{transform:scale(1);opacity:.75}50%{transform:scale(1.35);opacity:1}}
              @keyframes fade{from{opacity:0;transform:translateY(6px)}to{opacity:1;transform:none}}
            </style></head><body>
              <div class="wrap"><div class="dot"></div><div class="t">Qyi</div><div class="s">正在唤醒连接…</div></div>
            </body></html>
        """.trimIndent()
        webView.loadDataWithBaseURL(null, html, "text/html", "UTF-8", null)
    }

    private fun requestNotifIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                this, Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) {
                notifPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
            }
        }
    }

    private fun scheduleBackgroundWatcher() {
        val constraints = Constraints.Builder()
            .setRequiredNetworkType(NetworkType.CONNECTED)
            .build()
        val req = PeriodicWorkRequestBuilder<StatusCheckWorker>(15, TimeUnit.MINUTES)
            .setConstraints(constraints)
            .build()
        WorkManager.getInstance(this).enqueueUniquePeriodicWork(
            "qyi_status_watcher",
            ExistingPeriodicWorkPolicy.KEEP,
            req
        )
    }

    private fun openHttpsWithRedirects(initialUrl: String, timeoutMs: Int = 6000): HttpURLConnection {
        var currentUrl = initialUrl
        var redirects = 0
        while (redirects < 6) {
            val u = URL(currentUrl)
            if (!u.protocol.equals("https", ignoreCase = true)) {
                throw SecurityException("拒绝非 HTTPS 明文连接: $currentUrl")
            }
            val conn = (u.openConnection() as HttpURLConnection).apply {
                connectTimeout = timeoutMs
                readTimeout = timeoutMs
                instanceFollowRedirects = false
                setRequestProperty("Cache-Control", "no-cache")
                setRequestProperty("User-Agent", "QyiAndroid/${BuildConfig.VERSION_NAME}")
            }
            val code = conn.responseCode
            if (code in listOf(301, 302, 303, 307, 308)) {
                val loc = conn.getHeaderField("Location")
                conn.disconnect()
                if (loc.isNullOrBlank()) throw IllegalStateException("重定向目标为空")
                currentUrl = URL(u, loc).toString()
                redirects++
            } else {
                return conn
            }
        }
        throw IllegalStateException("重定向次数超限")
    }

    private fun isChatUrlAlive(chatUrl: String): Boolean {
        return try {
            val probe = chatUrl.trimEnd('/') + "/api/bootstrap"
            val c = openHttpsWithRedirects(probe, timeoutMs = 3500)
            val code = c.responseCode
            c.disconnect()
            code in 200..399
        } catch (_: Exception) {
            false
        }
    }

    private fun checkUpdateManually() {
        val hubBase = BuildConfig.HUB_BASE_URL.trimEnd('/')
        val statusUrl = "$hubBase/status.json?t=${System.currentTimeMillis()}"
        Toast.makeText(this, "正在检查新版本…", Toast.LENGTH_SHORT).show()
        thread {
            try {
                val conn = openHttpsWithRedirects(statusUrl, timeoutMs = 6000)
                if (conn.responseCode == 200) {
                    val body = conn.inputStream.bufferedReader(Charsets.UTF_8).readText()
                    val j = JSONObject(body)
                    val remoteCode = j.optInt("version_code", 1)
                    val updateVer = j.optString("latest_version", "")
                    val rawApk = j.optString("apk_url", "")
                    val updateApk = appendCacheBust(rawApk, remoteCode)
                    val updateNotice = j.optString("notice", "")
                    runOnUiThread {
                        if (remoteCode > BuildConfig.VERSION_CODE && isTrustedApkUri(Uri.parse(updateApk))) {
                            updater.showUpdatePrompt(updateVer, updateApk, updateNotice)
                        } else {
                            Toast.makeText(
                                this,
                                "当前已是最新版本 v${BuildConfig.VERSION_NAME}",
                                Toast.LENGTH_SHORT
                            ).show()
                        }
                    }
                } else {
                    runOnUiThread {
                        Toast.makeText(this, "检查更新失败，请稍后再试", Toast.LENGTH_SHORT).show()
                    }
                }
                conn.disconnect()
            } catch (_: Exception) {
                runOnUiThread {
                    Toast.makeText(this, "网络连接异常，无法检查更新", Toast.LENGTH_SHORT).show()
                }
            }
        }
    }

    private fun appendCacheBust(apkUrl: String, versionCode: Int): String {
        if (apkUrl.isBlank() || apkUrl.contains("?v=") || apkUrl.contains("&v=")) return apkUrl
        val sep = if (apkUrl.contains("?")) "&" else "?"
        return "$apkUrl${sep}v=$versionCode"
    }

    private fun fetchStatusAndLoad() {
        val hubBase = BuildConfig.HUB_BASE_URL.trimEnd('/')
        val statusUrl = "$hubBase/status.json?t=${System.currentTimeMillis()}"
        thread {
            var targetUrl = "$hubBase/?app=1"
            var updateVer = ""
            var updateApk = ""
            var updateNotice = ""
            var shouldClearCache = false
            try {
                val conn = openHttpsWithRedirects(statusUrl, timeoutMs = 6000)
                if (conn.responseCode == 200) {
                    val body = conn.inputStream.bufferedReader(Charsets.UTF_8).readText()
                    val j = JSONObject(body)

                    // 增量无感热更新：ui_rev 变化时自动清理 WebView 静态缓存（保留登录 Cookie），
                    // 同时下发 remote_config，让 90% 小更新无需重新安装 APK 即可秒生效
                    val hotPrefs = getSharedPreferences("qyi_hot_prefs", MODE_PRIVATE)
                    val remoteUiRev = j.optInt("ui_rev", 0)
                    val localUiRev = hotPrefs.getInt("ui_rev", 0)
                    if (remoteUiRev > localUiRev) {
                        shouldClearCache = true
                    }
                    val cfgJson = j.optJSONObject("config")?.toString() ?: "{}"
                    hotPrefs.edit()
                        .putInt("ui_rev", remoteUiRev)
                        .putString("remote_config", cfgJson)
                        .apply()

                    val isOpen = j.optBoolean("is_open", false)
                    val chatUrl = j.optString("chat_url", "").trim()
                    if (isOpen && chatUrl.startsWith("http") && isChatUrlAlive(chatUrl)) {
                        targetUrl = chatUrl
                    } else if (isOpen) {
                        targetUrl = "$hubBase/?app=1&offline=1&r=$remoteUiRev"
                    } else {
                        targetUrl = "$hubBase/?app=1&r=$remoteUiRev"
                    }
                    val remoteCode = j.optInt("version_code", 1)
                    if (remoteCode > BuildConfig.VERSION_CODE) {
                        updateVer = j.optString("latest_version", "")
                        updateApk = appendCacheBust(j.optString("apk_url", ""), remoteCode)
                        updateNotice = j.optString("notice", "")
                    }
                    // 同步状态快照，避免重复弹旧通知
                    StatusCheckWorker.saveSnapshot(
                        this,
                        isOpen,
                        j.optString("latest_version", ""),
                        j.optString("notice", "")
                    )
                }
                conn.disconnect()
            } catch (_: Exception) {
                targetUrl = "$hubBase/?app=1"
            }
            runOnUiThread {
                if (shouldClearCache) {
                    webView.clearCache(true)
                }
                webView.loadUrl(targetUrl)
                if (updateVer.isNotEmpty() && isTrustedApkUri(Uri.parse(updateApk))) {
                    updater.showUpdatePrompt(updateVer, updateApk, updateNotice)
                }
            }
        }
    }

    override fun onPause() {
        super.onPause()
        pausedAtMs = System.currentTimeMillis()
        CookieManager.getInstance().flush()
    }

    override fun onResume() {
        super.onResume()
        if (pausedAtMs > 0L) {
            val awaySec = (System.currentTimeMillis() - pausedAtMs) / 1000L
            pausedAtMs = 0L
            if (awaySec >= 20L) {
                webView.evaluateJavascript(
                    "window.onAppReturnFromBackground && window.onAppReturnFromBackground($awaySec);",
                    null
                )
            }
        }
    }
}
