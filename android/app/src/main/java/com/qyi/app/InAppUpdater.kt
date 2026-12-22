package com.qyi.app

import android.app.AlertDialog
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.Toast
import androidx.activity.result.ActivityResultLauncher
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.FileProvider
import java.io.BufferedInputStream
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.Locale
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread

/**
 * 原生应用内自更新器（增强版）：
 * - 应用内流式下载 APK，实时展示进度条、已下载体积与网速
 * - 流式计算并校验 SHA-256 完整性（若服务端提供 apk_sha256），杜绝残包与篡改包
 * - 安装前预检新旧包签名一致性：若遇旧泄露证书过渡期签名变更，提前给出友好中文指引
 * - Android 8.0+ 自动引导开启安装权限并在返回后无缝续装
 */
class InAppUpdater(
    private val activity: AppCompatActivity,
    private val unknownSourceLauncher: ActivityResultLauncher<Intent>
) {
    private val isDownloading = AtomicBoolean(false)
    private val isCancelled = AtomicBoolean(false)
    private var pendingApkFile: File? = null
    private var progressDialog: AlertDialog? = null

    fun cleanupOldApks() {
        thread {
            try {
                val dir = File(activity.cacheDir, "updates")
                if (dir.exists() && dir.isDirectory) {
                    dir.listFiles()?.forEach { it.delete() }
                }
            } catch (_: Exception) {
            }
        }
    }

    fun showUpdatePrompt(version: String, apkUrl: String, notice: String, expectedSha256: String = "") {
        if (activity.isFinishing || activity.isDestroyed) return
        val verLabel = if (version.startsWith("v", ignoreCase = true)) version else "v$version"
        val msg = buildString {
            append(if (notice.isNotBlank()) notice.trim() else "已有新版 Qyi 客户端可供更新。")
            append("\n\n当前客户端：v${BuildConfig.VERSION_NAME}")
            append("\n最新客户端：$verLabel")
        }
        AlertDialog.Builder(activity)
            .setTitle("发现 Qyi 客户端更新 $verLabel")
            .setMessage(msg)
            .setPositiveButton("应用内立即更新") { _, _ ->
                startDownloadAndInstall(version, apkUrl, notice, expectedSha256)
            }
            .setNegativeButton("稍后", null)
            .show()
    }

    fun startDownloadAndInstall(
        version: String,
        apkUrl: String,
        notice: String = "",
        expectedSha256: String = ""
    ) {
        if (!isDownloading.compareAndSet(false, true)) {
            Toast.makeText(activity, "正在下载更新包，请稍候…", Toast.LENGTH_SHORT).show()
            return
        }
        isCancelled.set(false)

        val dp = { v: Int ->
            TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP,
                v.toFloat(),
                activity.resources.displayMetrics
            ).toInt()
        }

        val container = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(24), dp(16), dp(24), dp(8))
        }

        val statusTv = TextView(activity).apply {
            text = "正在连接更新服务器…"
            textSize = 14f
            setPadding(0, 0, 0, dp(12))
        }

        val progressBar = ProgressBar(
            activity,
            null,
            android.R.attr.progressBarStyleHorizontal
        ).apply {
            isIndeterminate = true
            max = 100
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }

        val detailTv = TextView(activity).apply {
            text = "准备下载"
            textSize = 12f
            gravity = Gravity.END
            setPadding(0, dp(8), 0, 0)
        }

        container.addView(statusTv)
        container.addView(progressBar)
        container.addView(detailTv)

        val verLabel = if (version.isNotBlank()) {
            if (version.startsWith("v", ignoreCase = true)) version else "v$version"
        } else {
            "最新版"
        }

        progressDialog?.dismiss()
        val dialog = AlertDialog.Builder(activity)
            .setTitle("正在更新 Qyi $verLabel")
            .setView(container)
            .setCancelable(false)
            .setNegativeButton("取消下载") { _, _ ->
                isCancelled.set(true)
            }
            .create()
        progressDialog = dialog
        dialog.show()

        thread {
            val updatesDir = File(activity.cacheDir, "updates").apply { mkdirs() }
            val tmpFile = File(updatesDir, "Qyi-update.apk.tmp")
            val finalFile = File(updatesDir, "Qyi-update.apk")
            try {
                if (tmpFile.exists()) tmpFile.delete()
                if (finalFile.exists()) finalFile.delete()

                val conn = openConnectionWithRedirects(apkUrl)
                val code = conn.responseCode
                if (code !in 200..299) {
                    conn.disconnect()
                    throw IllegalStateException("服务器返回状态码 HTTP $code")
                }

                val totalBytes = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    conn.contentLengthLong
                } else {
                    conn.contentLength.toLong()
                }

                val digest = MessageDigest.getInstance("SHA-256")
                val startTime = System.currentTimeMillis()
                var downloaded = 0L
                var lastUiUpdate = 0L

                BufferedInputStream(conn.inputStream, 16 * 1024).use { input ->
                    FileOutputStream(tmpFile).use { output ->
                        val buffer = ByteArray(16 * 1024)
                        while (true) {
                            if (isCancelled.get()) {
                                conn.disconnect()
                                throw InterruptedException("CANCELLED")
                            }
                            val read = input.read(buffer)
                            if (read == -1) break
                            output.write(buffer, 0, read)
                            digest.update(buffer, 0, read)
                            downloaded += read

                            val now = System.currentTimeMillis()
                            if (now - lastUiUpdate >= 120L || (totalBytes > 0 && downloaded >= totalBytes)) {
                                lastUiUpdate = now
                                val elapsedSec = ((now - startTime).coerceAtLeast(1L)) / 1000.0
                                val speedKb = (downloaded / 1024.0) / elapsedSec
                                val speedStr = if (speedKb >= 1024.0) {
                                    String.format(Locale.US, "%.1f MB/s", speedKb / 1024.0)
                                } else {
                                    String.format(Locale.US, "%.0f KB/s", speedKb)
                                }
                                val dlMb = downloaded / (1024.0 * 1024.0)
                                activity.runOnUiThread {
                                    if (totalBytes > 0L) {
                                        val pct = ((downloaded * 100L) / totalBytes).toInt().coerceIn(0, 100)
                                        val totMb = totalBytes / (1024.0 * 1024.0)
                                        progressBar.isIndeterminate = false
                                        progressBar.progress = pct
                                        statusTv.text = "正在下载安装包… $pct%"
                                        detailTv.text = String.format(
                                            Locale.US,
                                            "%.2f MB / %.2f MB  ·  %s",
                                            dlMb, totMb, speedStr
                                        )
                                    } else {
                                        progressBar.isIndeterminate = true
                                        statusTv.text = "正在下载安装包…"
                                        detailTv.text = String.format(
                                            Locale.US,
                                            "已下载 %.2f MB  ·  %s",
                                            dlMb, speedStr
                                        )
                                    }
                                }
                            }
                        }
                        output.flush()
                    }
                }
                conn.disconnect()

                if (tmpFile.length() < 100 * 1024L) {
                    throw IllegalStateException("安装包体积异常（仅 ${tmpFile.length()} 字节）")
                }

                val cleanExpected = expectedSha256.trim().lowercase(Locale.US)
                if (cleanExpected.length == 64) {
                    val actualHex = digest.digest().joinToString("") { "%02x".format(it) }
                    if (actualHex != cleanExpected) {
                        throw SecurityException("安装包 SHA-256 校验未通过，可能网络缓存未刷新，请稍后重试")
                    }
                }

                if (!tmpFile.renameTo(finalFile)) {
                    tmpFile.copyTo(finalFile, overwrite = true)
                    tmpFile.delete()
                }

                val sigConflict = hasSignatureConflict(finalFile)
                isDownloading.set(false)
                activity.runOnUiThread {
                    dialog.dismiss()
                    if (sigConflict) {
                        showSignatureMigrationDialog(apkUrl)
                    } else {
                        installApkOrRequestPermission(finalFile)
                    }
                }
            } catch (e: InterruptedException) {
                tmpFile.delete()
                isDownloading.set(false)
                activity.runOnUiThread {
                    dialog.dismiss()
                    Toast.makeText(activity, "已取消更新下载", Toast.LENGTH_SHORT).show()
                }
            } catch (e: Exception) {
                tmpFile.delete()
                isDownloading.set(false)
                val reason = e.message ?: "网络连接中断"
                activity.runOnUiThread {
                    dialog.dismiss()
                    if (!activity.isFinishing && !activity.isDestroyed) {
                        AlertDialog.Builder(activity)
                            .setTitle("更新下载失败")
                            .setMessage("原因：$reason\n\n你可以点击重试，或改用系统浏览器下载。")
                            .setPositiveButton("重试下载") { _, _ ->
                                startDownloadAndInstall(version, apkUrl, notice, expectedSha256)
                            }
                            .setNeutralButton("浏览器下载") { _, _ ->
                                try {
                                    activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(apkUrl)))
                                } catch (_: Exception) {
                                }
                            }
                            .setNegativeButton("取消", null)
                            .show()
                    }
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun hasSignatureConflict(apkFile: File): Boolean {
        return try {
            val pm = activity.packageManager
            val curHashes: Set<String>
            val archiveHashes: Set<String>
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val curInfo = pm.getPackageInfo(activity.packageName, PackageManager.GET_SIGNING_CERTIFICATES)
                val archInfo = pm.getPackageArchiveInfo(apkFile.absolutePath, PackageManager.GET_SIGNING_CERTIFICATES)
                    ?: return false
                val curSigners = curInfo.signingInfo?.apkContentsSigners ?: return false
                val archSigners = archInfo.signingInfo?.apkContentsSigners ?: return false
                curHashes = curSigners.map { sha256Hex(it.toByteArray()) }.toSet()
                archiveHashes = archSigners.map { sha256Hex(it.toByteArray()) }.toSet()
            } else {
                val curInfo = pm.getPackageInfo(activity.packageName, PackageManager.GET_SIGNATURES)
                val archInfo = pm.getPackageArchiveInfo(apkFile.absolutePath, PackageManager.GET_SIGNATURES)
                    ?: return false
                val curSigs = curInfo.signatures ?: return false
                val archSigs = archInfo.signatures ?: return false
                curHashes = curSigs.map { sha256Hex(it.toByteArray()) }.toSet()
                archiveHashes = archSigs.map { sha256Hex(it.toByteArray()) }.toSet()
            }
            curHashes.isNotEmpty() && archiveHashes.isNotEmpty() && curHashes != archiveHashes
        } catch (_: Exception) {
            false
        }
    }

    private fun sha256Hex(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }

    private fun showSignatureMigrationDialog(apkUrl: String) {
        if (activity.isFinishing || activity.isDestroyed) return
        AlertDialog.Builder(activity)
            .setTitle("需先卸载旧版完成安全证书升级")
            .setMessage(
                "检测到当前安装的是旧证书版本，而新版本已启用全新的私有隔离安全签名。\n\n" +
                "受 Android 系统安全限制，请先用浏览器下载新版安装包、卸载桌面旧版 Qyi 后再安装（仅此一次，云端账号存档完全保留，此后均可应用内直接覆盖更新）。"
            )
            .setPositiveButton("去官网下载新版") { _, _ ->
                try {
                    activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(apkUrl)))
                } catch (_: Exception) {
                }
            }
            .setNegativeButton("知道了", null)
            .show()
    }

    private fun openConnectionWithRedirects(initialUrl: String): HttpURLConnection {
        var currentUrl = initialUrl
        var redirects = 0
        while (redirects < 8) {
            val u = URL(currentUrl)
            if (!u.protocol.equals("https", ignoreCase = true)) {
                throw SecurityException("拒绝非 HTTPS 明文下载连接")
            }
            val conn = (u.openConnection() as HttpURLConnection).apply {
                connectTimeout = 12000
                readTimeout = 20000
                instanceFollowRedirects = false
                setRequestProperty("User-Agent", "QyiAndroid/${BuildConfig.VERSION_NAME}")
                setRequestProperty("Accept", "*/*")
            }
            val code = conn.responseCode
            if (code in listOf(
                    HttpURLConnection.HTTP_MOVED_PERM,
                    HttpURLConnection.HTTP_MOVED_TEMP,
                    HttpURLConnection.HTTP_SEE_OTHER,
                    307,
                    308
                )
            ) {
                val loc = conn.getHeaderField("Location")
                conn.disconnect()
                if (loc.isNullOrBlank()) {
                    throw IllegalStateException("重定向地址为空")
                }
                currentUrl = URL(u, loc).toString()
                redirects++
            } else {
                return conn
            }
        }
        throw IllegalStateException("重定向次数过多")
    }

    private fun installApkOrRequestPermission(apkFile: File) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !activity.packageManager.canRequestPackageInstalls()
        ) {
            pendingApkFile = apkFile
            AlertDialog.Builder(activity)
                .setTitle("需要开启应用内安装权限")
                .setMessage("新版本安装包已下载并校验完成！\n\n请在接下来的系统页面中开启「允许来自此来源的应用」，开启后返回 Qyi 即可自动继续安装。")
                .setCancelable(false)
                .setPositiveButton("前往开启") { _, _ ->
                    val intent = Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:${activity.packageName}")
                    )
                    unknownSourceLauncher.launch(intent)
                }
                .setNegativeButton("取消") { _, _ ->
                    pendingApkFile = null
                }
                .show()
            return
        }
        launchSystemInstaller(apkFile)
    }

    fun onUnknownSourcePermissionResult() {
        val file = pendingApkFile ?: return
        if (!file.exists()) {
            pendingApkFile = null
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            activity.packageManager.canRequestPackageInstalls()
        ) {
            pendingApkFile = null
            launchSystemInstaller(file)
        } else {
            Toast.makeText(activity, "未开启安装权限，无法自动安装更新", Toast.LENGTH_LONG).show()
        }
    }

    private fun launchSystemInstaller(apkFile: File) {
        try {
            val contentUri = FileProvider.getUriForFile(
                activity,
                "${activity.packageName}.fileprovider",
                apkFile
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(contentUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            activity.startActivity(intent)
        } catch (e: Exception) {
            Toast.makeText(activity, "无法拉起系统安装器：${e.message}", Toast.LENGTH_LONG).show()
        }
    }
}
