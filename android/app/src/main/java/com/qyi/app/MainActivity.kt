package com.qyi.app

import android.Manifest
import android.annotation.SuppressLint
import android.app.AppOpsManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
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
import androidx.core.view.WindowCompat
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

    @Volatile
    private var currentWebOriginTrusted: Boolean = true

    @Volatile
    private var showingOfflineFallback: Boolean = false

    @Volatile
    private var clearHistoryOnNextFinish: Boolean = false

    @Volatile
    private var isDarkThemeActive: Boolean = false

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

    private fun isTrustedWebOrigin(rawUrl: String?): Boolean {
        if (rawUrl.isNullOrBlank()) return false
        if (rawUrl.startsWith("about:blank") || rawUrl.startsWith("https://local.qyi.app")) return true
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

    private fun applySystemBarTheme(isDark: Boolean) {
        isDarkThemeActive = isDark
        val bgColor = Color.parseColor(if (isDark) "#121417" else "#F5F3EE")
        window.statusBarColor = bgColor
        window.navigationBarColor = bgColor
        window.decorView.setBackgroundColor(bgColor)
        if (::webView.isInitialized) {
            webView.setBackgroundColor(bgColor)
        }
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        controller.isAppearanceLightStatusBars = !isDark
        controller.isAppearanceLightNavigationBars = !isDark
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
        fun getUiVersion(): String =
            if (!currentWebOriginTrusted) ""
            else (getSharedPreferences("qyi_hot_prefs", MODE_PRIVATE).getString("ui_version", "") ?: "")

        @JavascriptInterface
        fun getRemoteConfig(): String =
            if (!currentWebOriginTrusted) "{}"
            else (getSharedPreferences("qyi_hot_prefs", MODE_PRIVATE).getString("remote_config", "{}") ?: "{}")

        @JavascriptInterface
        fun syncTheme(isDark: Boolean) {
            if (!currentWebOriginTrusted) return
            runOnUiThread { applySystemBarTheme(isDark) }
        }

        @JavascriptInterface
        fun checkUpdate() {
            if (!currentWebOriginTrusted) return
            runOnUiThread { checkUpdateManually() }
        }

        @JavascriptInterface
        fun retryConnect() {
            if (!currentWebOriginTrusted) return
            runOnUiThread {
                showWarmSplash(isDarkThemeActive)
                fetchStatusAndLoad()
            }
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
        webView = WebView(this)
        setContentView(webView)
        applySystemBarTheme(isNight)
        showWarmSplash(isNight)

        val settings = webView.settings
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.databaseEnabled = true
        settings.allowFileAccess = false
        settings.allowContentAccess = true
        settings.cacheMode = WebSettings.LOAD_DEFAULT
        settings.mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
        settings.textZoom = 100

        webView.isVerticalScrollBarEnabled = false
        webView.isHorizontalScrollBarEnabled = false
        webView.overScrollMode = WebView.OVER_SCROLL_NEVER
        webView.addJavascriptInterface(QyiJsBridge(), "QyiApp")

        val cm = CookieManager.getInstance()
        cm.setAcceptCookie(true)
        cm.setAcceptThirdPartyCookies(webView, true)

        webView.webViewClient = object : WebViewClient() {
            override fun onPageStarted(view: WebView?, url: String?, favicon: android.graphics.Bitmap?) {
                currentWebOriginTrusted = isTrustedWebOrigin(url)
                if (!url.isNullOrBlank() && !url.startsWith("https://local.qyi.app")) {
                    showingOfflineFallback = url.contains("offline=1")
                }
                super.onPageStarted(view, url, favicon)
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                super.onPageFinished(view, url)
                CookieManager.getInstance().flush()
                if (clearHistoryOnNextFinish && !url.isNullOrBlank() && !url.startsWith("https://local.qyi.app") && !url.startsWith("about:blank")) {
                    clearHistoryOnNextFinish = false
                    view?.clearHistory()
                }
            }

            override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
                val uri = request?.url ?: return false
                val path = (uri.path ?: "").lowercase()
                if (path.endsWith(".apk")) {
                    if (isTrustedApkUri(uri)) {
                        val sha = getSharedPreferences("qyi_hot_prefs", MODE_PRIVATE)
                            .getString("apk_sha256", "") ?: ""
                        updater.startDownloadAndInstall("", uri.toString(), "", sha)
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
                    if (!url.startsWith(hubBase) && !url.startsWith("https://local.qyi.app")) {
                        // 主机断线时优先回退官网休息页；若连官网也断网，则进入内置零白屏原生休息卡
                        showingOfflineFallback = true
                        view?.loadUrl("$hubBase/?app=1&offline=1")
                    } else {
                        showNativeOfflineCard(isDarkThemeActive)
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
                    val canSafeBack = run {
                        val curUrl = webView.url ?: ""
                        if (!webView.canGoBack() ||
                            curUrl.startsWith("about:blank") ||
                            curUrl.startsWith("https://local.qyi.app")
                        ) {
                            false
                        } else {
                            val bf = webView.copyBackForwardList()
                            val prevIdx = bf.currentIndex - 1
                            val prevUrl = if (prevIdx >= 0) (bf.getItemAtIndex(prevIdx)?.url ?: "") else ""
                            prevUrl.isNotBlank() &&
                                !prevUrl.startsWith("about:blank") &&
                                !prevUrl.startsWith("https://local.qyi.app") &&
                                !prevUrl.contains("offline=1") &&
                                !prevUrl.contains("?app=1")
                        }
                    }
                    if (canSafeBack) {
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

    private data class ThemePalette(
        val bg: String,
        val surf: String,
        val ink: String,
        val muted: String,
        val line: String,
        val accent: String,
        val warm: String
    )

    private fun palette(isDark: Boolean): ThemePalette =
        if (isDark) ThemePalette("#121417", "#1B1E23", "#E4E6EA", "#8B919B", "#2A2E35", "#82B5AC", "#D1A27A")
        else ThemePalette("#F5F3EE", "#FFFFFF", "#2B2D31", "#8A8F98", "#E8E4DB", "#5B8C85", "#B07A4F")

    private fun showWarmSplash(isDark: Boolean) {
        val (bgHex, _, inkHex, mutedHex, _, accentHex, _) = palette(isDark)
        val html = """
            <!DOCTYPE html>
            <html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
            <style>
              html,body{margin:0;height:100%;background:$bgHex;color:$inkHex;display:flex;align-items:center;justify-content:center;
                font-family:"PingFang SC","Noto Sans SC",system-ui,sans-serif;user-select:none}
              .wrap{text-align:center;animation:fade .32s ease}
              .dot{width:13px;height:13px;border-radius:50%;background:$accentHex;margin:0 auto 18px;
                animation:pulse 2.2s ease-in-out infinite}
              .t{font-size:20px;font-weight:600;letter-spacing:1.2px}
              .s{font-size:12px;color:$mutedHex;margin-top:8px;letter-spacing:.4px}
              @keyframes pulse{0%,100%{transform:scale(1);opacity:.72}50%{transform:scale(1.38);opacity:1}}
              @keyframes fade{from{opacity:0;transform:translateY(5px)}to{opacity:1;transform:none}}
            </style></head><body>
              <div class="wrap"><div class="dot"></div><div class="t">Qyi</div><div class="s">Core v0.6.1 · 正在唤醒连接…</div></div>
            </body></html>
        """.trimIndent()
        webView.loadDataWithBaseURL("https://local.qyi.app/", html, "text/html", "UTF-8", null)
    }

    private fun showNativeOfflineCard(isDark: Boolean) {
        showingOfflineFallback = true
        currentWebOriginTrusted = true
        val (bgHex, surfHex, inkHex, mutedHex, lineHex, accentHex, warmHex) = palette(isDark)
        val prefs = getSharedPreferences("qyi_hot_prefs", MODE_PRIVATE)
        val hours = (prefs.getString("last_hours", "不定期开放") ?: "不定期开放")
            .replace("<", "").replace(">", "")
        val notice = (prefs.getString("last_notice", "网络暂时未连通，或主机正在安静休息中。") ?: "")
            .replace("<", "").replace(">", "").replace("\n", "<br>")
        val uiVer = (prefs.getString("ui_version", "") ?: "").replace("<", "").replace(">", "")
        val verDisplay = if (uiVer.isNotBlank()) "${BuildConfig.VERSION_NAME} · UI $uiVer" else BuildConfig.VERSION_NAME

        val html = """
            <!DOCTYPE html>
            <html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
            <style>
              *{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
              html,body{margin:0;min-height:100%;background:$bgHex;color:$inkHex;display:flex;align-items:center;justify-content:center;
                padding:20px;font-family:"PingFang SC","Noto Sans SC",system-ui,sans-serif;user-select:none}
              .card{width:100%;max-width:390px;background:$surfHex;border:1px solid $lineHex;border-radius:24px;padding:26px 22px;
                box-shadow:0 8px 30px rgba(0,0,0,.08);text-align:center;animation:rise .28s ease}
              .pill{display:inline-flex;align-items:center;gap:6px;padding:5px 13px;border-radius:999px;font-size:12px;font-weight:600;
                color:$warmHex;background:rgba(176,122,79,.12);margin-bottom:14px}
              .dot{width:7px;height:7px;border-radius:50%;background:$warmHex}
              h2{margin:0;font-size:21px;font-weight:600;letter-spacing:.5px}
              .sub{font-size:12px;color:$mutedHex;margin-top:5px}
              .box{margin:18px 0;padding:14px 15px;border-radius:16px;background:$bgHex;border:1px solid $lineHex;text-align:left;font-size:12.5px;line-height:1.75;color:$mutedHex}
              .row{display:flex;justify-content:space-between;margin-bottom:6px;font-size:12px}
              .row b{color:$inkHex;font-weight:500}
              .btn{width:100%;padding:12px;border:none;border-radius:14px;background:$accentHex;color:#fff;font-size:14px;font-weight:600;cursor:pointer}
              .btn:active{transform:scale(.97);opacity:.9}
              .foot{margin-top:14px;font-size:11px;color:$mutedHex;line-height:1.7}
              @keyframes rise{from{opacity:0;transform:translateY(8px)}to{opacity:1;transform:none}}
            </style></head><body>
              <div class="card">
                <div class="pill"><span class="dot"></span>主机休息或网络未连通</div>
                <h2>Qyi</h2>
                <div class="sub">安静守候 · Core v0.6.1 · 随时重连</div>
                <div class="box">
                  <div class="row"><span>开放时段</span><b>$hours</b></div>
                  <div class="row"><span>当前客户端</span><b>v$verDisplay</b></div>
                  <div style="margin-top:8px;padding-top:8px;border-top:1px dashed $lineHex">$notice</div>
                </div>
                <button class="btn" onclick="window.QyiApp && window.QyiApp.retryConnect()">重新检测主机连接</button>
                <div class="foot"><em>Never hardcoded. Always becoming.</em><br>—— Qyi by Untitled-company</div>
              </div>
            </body></html>
        """.trimIndent()
        webView.loadDataWithBaseURL("https://local.qyi.app/", html, "text/html", "UTF-8", null)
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
        Toast.makeText(this, "正在检查客户端更新…", Toast.LENGTH_SHORT).show()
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
                    val updateSha = j.optString("apk_sha256", "")
                    runOnUiThread {
                        if (remoteCode > BuildConfig.VERSION_CODE && isTrustedApkUri(Uri.parse(updateApk))) {
                            updater.showUpdatePrompt(updateVer, updateApk, updateNotice, updateSha)
                        } else {
                            val uiVer = j.optString("ui_version", "")
                            val extra = if (uiVer.isNotBlank()) "（热更新 UI：$uiVer）" else ""
                            Toast.makeText(
                                this,
                                "当前已是最新客户端 v${BuildConfig.VERSION_NAME}$extra",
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

    private fun appendUiRevParam(chatUrl: String, uiRev: Int): String {
        if (uiRev <= 0) return chatUrl
        val sep = if (chatUrl.contains("?")) "&" else "?"
        return "$chatUrl${sep}_r=$uiRev"
    }

    private fun fetchStatusAndLoad() {
        val hubBase = BuildConfig.HUB_BASE_URL.trimEnd('/')
        val statusUrl = "$hubBase/status.json?t=${System.currentTimeMillis()}"
        thread {
            var targetUrl: String? = "$hubBase/?app=1"
            var updateVer = ""
            var updateApk = ""
            var updateNotice = ""
            var updateSha = ""
            var shouldClearCache = false
            try {
                val conn = openHttpsWithRedirects(statusUrl, timeoutMs = 6000)
                if (conn.responseCode == 200) {
                    val body = conn.inputStream.bufferedReader(Charsets.UTF_8).readText()
                    val j = JSONObject(body)

                    // 纯无感增量热更新：ui_rev 升级时仅静默清理静态缓存并附带 _r 参数刷页面，绝不弹 APK 安装框！
                    val hotPrefs = getSharedPreferences("qyi_hot_prefs", MODE_PRIVATE)
                    val remoteUiRev = j.optInt("ui_rev", 0)
                    val localUiRev = hotPrefs.getInt("ui_rev", 0)
                    if (remoteUiRev > localUiRev) {
                        shouldClearCache = true
                    }
                    val cfgJson = j.optJSONObject("config")?.toString() ?: "{}"
                    val uiVer = j.optString("ui_version", "")
                    val apkSha = j.optString("apk_sha256", "")
                    hotPrefs.edit()
                        .putInt("ui_rev", remoteUiRev)
                        .putString("ui_version", uiVer)
                        .putString("apk_sha256", apkSha)
                        .putString("last_hours", j.optString("open_hours", "不定期开放"))
                        .putString("last_notice", j.optString("notice", ""))
                        .putString("remote_config", cfgJson)
                        .apply()

                    val isOpen = j.optBoolean("is_open", false)
                    val chatUrl = j.optString("chat_url", "").trim()
                    if (isOpen && chatUrl.startsWith("https://") && isChatUrlAlive(chatUrl)) {
                        showingOfflineFallback = false
                        targetUrl = if (shouldClearCache) appendUiRevParam(chatUrl, remoteUiRev) else chatUrl
                    } else if (isOpen) {
                        showingOfflineFallback = true
                        targetUrl = "$hubBase/?app=1&offline=1&r=$remoteUiRev"
                    } else {
                        showingOfflineFallback = true
                        targetUrl = "$hubBase/?app=1&r=$remoteUiRev"
                    }

                    // 严格仅在原生 APK version_code 真正升级时才提示安装，彻底与 UI 热更新解耦
                    val remoteCode = j.optInt("version_code", 1)
                    if (remoteCode > BuildConfig.VERSION_CODE) {
                        updateVer = j.optString("latest_version", "")
                        updateApk = appendCacheBust(j.optString("apk_url", ""), remoteCode)
                        updateNotice = j.optString("notice", "")
                        updateSha = apkSha
                    }

                    StatusCheckWorker.saveSnapshot(
                        this,
                        isOpen,
                        remoteCode,
                        j.optString("notice", "")
                    )
                }
                conn.disconnect()
            } catch (_: Exception) {
                targetUrl = null
            }
            runOnUiThread {
                if (shouldClearCache) {
                    webView.clearCache(true)
                }
                if (targetUrl != null) {
                    clearHistoryOnNextFinish = true
                    webView.loadUrl(targetUrl!!)
                } else {
                    showNativeOfflineCard(isDarkThemeActive)
                }
                if (updateVer.isNotEmpty() && isTrustedApkUri(Uri.parse(updateApk))) {
                    updater.showUpdatePrompt(updateVer, updateApk, updateNotice, updateSha)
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
            if (showingOfflineFallback && awaySec >= 10L) {
                fetchStatusAndLoad()
            } else if (!showingOfflineFallback && awaySec >= 10L) {
                val appLabel = queryLastForegroundAppName(pausedAtMsCopy = System.currentTimeMillis() - awaySec * 1000L)
                val safeJson = JSONObject.quote(appLabel)
                webView.evaluateJavascript(
                    "window.onAppReturnFromBackground && window.onAppReturnFromBackground($awaySec, $safeJson);",
                    null
                )
            }
        }
    }

    /** 仅在用户自愿开启系统「使用情况访问权限」时读取最近切出的纯应用名称，严格屏蔽金融/密码/系统设置。 */
    private fun queryLastForegroundAppName(pausedAtMsCopy: Long): String {
        return try {
            val appOps = getSystemService(Context.APP_OPS_SERVICE) as? AppOpsManager ?: return ""
            val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                appOps.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, android.os.Process.myUid(), packageName)
            } else {
                @Suppress("DEPRECATION")
                appOps.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, android.os.Process.myUid(), packageName)
            }
            if (mode != AppOpsManager.MODE_ALLOWED) return ""
            val usm = getSystemService(Context.USAGE_STATS_SERVICE) as? UsageStatsManager ?: return ""
            val now = System.currentTimeMillis()
            val start = maxOf(pausedAtMsCopy - 2000L, now - 600_000L)
            val events = usm.queryEvents(start, now)
            val ev = UsageEvents.Event()
            var lastPkg = ""
            while (events.hasNextEvent()) {
                events.getNextEvent(ev)
                if (ev.eventType == UsageEvents.Event.ACTIVITY_RESUMED && !ev.packageName.isNullOrBlank()) {
                    val p = ev.packageName
                    if (p != packageName && !isIgnoredOrSensitivePackage(p)) {
                        lastPkg = p
                    }
                }
            }
            if (lastPkg.isBlank()) return ""
            val ai = packageManager.getApplicationInfo(lastPkg, 0)
            val label = packageManager.getApplicationLabel(ai)?.toString()?.trim().orEmpty()
            if (label.isBlank() || isSensitiveLabel(label)) "" else label.take(18)
        } catch (_: Exception) {
            ""
        }
    }

    private fun isIgnoredOrSensitivePackage(pkg: String): Boolean {
        val p = pkg.lowercase()
        val blocked = listOf(
            "launcher", "systemui", "permissioncontroller", "settings", "packageinstaller",
            "bank", "alipay", "eg.android.alipaygphone", "unionpay", "wallet", "pay",
            "keepass", "bitwarden", "1password", "authenticator", "incognito"
        )
        return blocked.any { p.contains(it) }
    }

    private fun isSensitiveLabel(label: String): Boolean {
        val l = label.lowercase()
        return listOf("银行", "支付", "钱包", "密码", "验证", "设置", "网银", "bank", "pay", "wallet", "password").any { l.contains(it) }
    }
}
