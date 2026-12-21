package com.qyi.app

import android.Manifest
import android.annotation.SuppressLint
import android.app.AlertDialog
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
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
    private var fileCallback: ValueCallback<Array<Uri>>? = null
    private var pausedAtMs: Long = 0L

    private val filePickerLauncher = registerForActivityResult(
        ActivityResultContracts.GetContent()
    ) { uri: Uri? ->
        fileCallback?.onReceiveValue(if (uri != null) arrayOf(uri) else null)
        fileCallback = null
    }

    private val notifPermissionLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { /* 静默处理，不影响正常使用 */ }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        @Suppress("DEPRECATION")
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)

        webView = WebView(this)
        setContentView(webView)

        val settings = webView.settings
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.databaseEnabled = true
        settings.allowFileAccess = true
        settings.cacheMode = WebSettings.LOAD_DEFAULT
        settings.mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE

        val cm = CookieManager.getInstance()
        cm.setAcceptCookie(true)
        cm.setAcceptThirdPartyCookies(webView, true)

        webView.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
                val url = request?.url?.toString() ?: return false
                if (url.endsWith(".apk")) {
                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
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
                if (webView.canGoBack()) webView.goBack() else finish()
            }
        })

        requestNotifIfNeeded()
        scheduleBackgroundWatcher()
        fetchStatusAndLoad()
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

    private fun isChatUrlAlive(chatUrl: String): Boolean {
        return try {
            val probe = chatUrl.trimEnd('/') + "/api/bootstrap"
            val c = (URL(probe).openConnection() as HttpURLConnection).apply {
                connectTimeout = 3500
                readTimeout = 3500
                instanceFollowRedirects = true
            }
            val code = c.responseCode
            c.disconnect()
            code in 200..399
        } catch (_: Exception) {
            false
        }
    }

    private fun fetchStatusAndLoad() {
        val hubBase = BuildConfig.HUB_BASE_URL.trimEnd('/')
        val statusUrl = "$hubBase/status.json?t=${System.currentTimeMillis()}"
        thread {
            var targetUrl = "$hubBase/?app=1"
            var updateVer = ""
            var updateApk = ""
            var updateNotice = ""
            try {
                val conn = (URL(statusUrl).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 6000
                    readTimeout = 6000
                    setRequestProperty("Cache-Control", "no-cache")
                }
                if (conn.responseCode == 200) {
                    val body = conn.inputStream.bufferedReader(Charsets.UTF_8).readText()
                    val j = JSONObject(body)
                    val isOpen = j.optBoolean("is_open", false)
                    val chatUrl = j.optString("chat_url", "").trim()
                    if (isOpen && chatUrl.startsWith("http") && isChatUrlAlive(chatUrl)) {
                        targetUrl = chatUrl
                    } else if (isOpen) {
                        targetUrl = "$hubBase/?app=1&offline=1"
                    }
                    val remoteCode = j.optInt("version_code", 1)
                    if (remoteCode > BuildConfig.VERSION_CODE) {
                        updateVer = j.optString("latest_version", "")
                        updateApk = j.optString("apk_url", "")
                        updateNotice = j.optString("notice", "")
                    }
                    // 同步状态快照，避免重复弹旧通知
                    StatusCheckWorker.saveSnapshot(this, isOpen, j.optString("latest_version", ""), j.optString("notice", ""))
                }
            } catch (_: Exception) {
                targetUrl = "$hubBase/"
            }
            runOnUiThread {
                webView.loadUrl(targetUrl)
                if (updateVer.isNotEmpty() && updateApk.startsWith("http")) {
                    AlertDialog.Builder(this)
                        .setTitle("发现 Qyi 新版本 v$updateVer")
                        .setMessage(if (updateNotice.isNotEmpty()) updateNotice else "已有新版客户端可供下载更新。")
                        .setPositiveButton("立即下载更新") { _, _ ->
                            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(updateApk)))
                        }
                        .setNegativeButton("稍后", null)
                        .show()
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
