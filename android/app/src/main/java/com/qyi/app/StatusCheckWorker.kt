package com.qyi.app

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.work.Worker
import androidx.work.WorkerParameters
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

class StatusCheckWorker(appContext: Context, params: WorkerParameters) : Worker(appContext, params) {

    private fun openHttpsWithRedirects(initialUrl: String): HttpURLConnection {
        var currentUrl = initialUrl
        var redirects = 0
        while (redirects < 6) {
            val u = URL(currentUrl)
            if (!u.protocol.equals("https", ignoreCase = true)) {
                throw SecurityException("Non-HTTPS redirect blocked")
            }
            val conn = (u.openConnection() as HttpURLConnection).apply {
                connectTimeout = 6000
                readTimeout = 6000
                instanceFollowRedirects = false
                setRequestProperty("Cache-Control", "no-cache")
            }
            val code = conn.responseCode
            if (code in listOf(301, 302, 303, 307, 308)) {
                val loc = conn.getHeaderField("Location")
                conn.disconnect()
                if (loc.isNullOrBlank()) throw IllegalStateException("Empty Location")
                currentUrl = URL(u, loc).toString()
                redirects++
            } else {
                return conn
            }
        }
        throw IllegalStateException("Too many redirects")
    }

    override fun doWork(): Result {
        val hubBase = BuildConfig.HUB_BASE_URL.trimEnd('/')
        val statusUrl = "$hubBase/status.json?t=${System.currentTimeMillis()}"
        return try {
            val conn = openHttpsWithRedirects(statusUrl)
            if (conn.responseCode != 200) return Result.retry()
            val body = conn.inputStream.bufferedReader(Charsets.UTF_8).readText()
            val j = JSONObject(body)

            val isOpen = j.optBoolean("is_open", false)
            val openHours = j.optString("open_hours", "")
            val ver = j.optString("latest_version", "")
            val notice = j.optString("notice", "")

            val prefs = applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val wasOpen = prefs.getBoolean("was_open", false)
            val lastVer = prefs.getString("last_ver", "") ?: ""
            val lastNotice = prefs.getString("last_notice", "") ?: ""

            if (isOpen && !wasOpen) {
                notifyUser(
                    id = 1001,
                    title = "Qyi 已上线开放啦",
                    text = if (openHours.isNotEmpty()) "当前开放中（$openHours），点击立即进入对话。" else "主机已开启对话，点击立即进入。"
                )
            }
            if ((ver.isNotEmpty() && lastVer.isNotEmpty() && ver != lastVer) ||
                (notice.isNotEmpty() && lastNotice.isNotEmpty() && notice != lastNotice)
            ) {
                notifyUser(
                    id = 1002,
                    title = if (ver != lastVer && ver.isNotEmpty()) "Qyi 有新版本 v$ver" else "Qyi 新公告",
                    text = if (notice.isNotEmpty()) notice else "点击查看最新更新内容。"
                )
            }
            saveSnapshot(applicationContext, isOpen, ver, notice)
            Result.success()
        } catch (_: Exception) {
            Result.retry()
        }
    }

    private fun notifyUser(id: Int, title: String, text: String) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val ok = ContextCompat.checkSelfPermission(
                applicationContext, Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
            if (!ok) return
        }
        val nm = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel(CHANNEL_ID, "Qyi 开放与更新通知", NotificationManager.IMPORTANCE_DEFAULT)
            nm.createNotificationChannel(ch)
        }
        val intent = Intent(applicationContext, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pi = PendingIntent.getActivity(
            applicationContext, id, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notif = NotificationCompat.Builder(applicationContext, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_qyi_logo)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setContentIntent(pi)
            .setAutoCancel(true)
            .build()
        NotificationManagerCompat.from(applicationContext).notify(id, notif)
    }

    companion object {
        private const val PREFS = "qyi_status_prefs"
        private const val CHANNEL_ID = "qyi_updates"

        fun saveSnapshot(ctx: Context, isOpen: Boolean, ver: String, notice: String) {
            ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putBoolean("was_open", isOpen)
                .putString("last_ver", ver)
                .putString("last_notice", notice)
                .apply()
        }
    }
}
