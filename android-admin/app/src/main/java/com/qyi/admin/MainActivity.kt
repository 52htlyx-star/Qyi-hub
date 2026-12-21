package com.qyi.admin

import android.app.AlertDialog
import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.text.InputType
import android.util.TypedValue
import android.view.Gravity
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

class MainActivity : AppCompatActivity() {

    private val prefs by lazy { getSharedPreferences("qyi_admin_prefs", Context.MODE_PRIVATE) }

    private lateinit var statusBadge: TextView
    private lateinit var statusDetail: TextView
    private lateinit var gpuDetail: TextView
    private lateinit var urlInput: EditText
    private lateinit var tokenInput: EditText
    private lateinit var hoursInput: EditText
    private lateinit var noticeInput: EditText
    private lateinit var logView: TextView

    private val bgDark = Color.parseColor("#121417")
    private val cardDark = Color.parseColor("#1B1E23")
    private val lineDark = Color.parseColor("#2A2E35")
    private val inkLight = Color.parseColor("#E6E8EC")
    private val muted = Color.parseColor("#8B919B")
    private val accent = Color.parseColor("#82B5AC")
    private val accentSoft = Color.parseColor("#1D2D2A")
    private val warm = Color.parseColor("#D1A27A")
    private val warmSoft = Color.parseColor("#2E231A")
    private val danger = Color.parseColor("#D97A7A")

    private fun dp(v: Int): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP, v.toFloat(), resources.displayMetrics
    ).toInt()

    private fun roundBg(fill: Int, stroke: Int = Color.TRANSPARENT, radiusDp: Int = 16): GradientDrawable {
        return GradientDrawable().apply {
            setColor(fill)
            cornerRadius = dp(radiusDp).toFloat()
            if (stroke != Color.TRANSPARENT) setStroke(dp(1), stroke)
        }
    }

    private fun makeCard(): LinearLayout = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        background = roundBg(cardDark, lineDark, 18)
        setPadding(dp(16), dp(14), dp(16), dp(14))
        layoutParams = LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply {
            bottomMargin = dp(12)
        }
    }

    private fun makeLabel(txt: String): TextView = TextView(this).apply {
        text = txt
        setTextColor(muted)
        textSize = 11.5f
        setPadding(0, 0, 0, dp(6))
    }

    private fun makeInput(hintTxt: String, password: Boolean = false, multiline: Boolean = false): EditText =
        EditText(this).apply {
            hint = hintTxt
            setHintTextColor(Color.parseColor("#585E68"))
            setTextColor(inkLight)
            textSize = 13.5f
            background = roundBg(bgDark, lineDark, 12)
            setPadding(dp(12), dp(10), dp(12), dp(10))
            inputType = when {
                password -> InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
                multiline -> InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE
                else -> InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
            }
            if (multiline) minLines = 2
            layoutParams = LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply {
                bottomMargin = dp(10)
            }
        }

    private fun makeBtn(txt: String, bg: Int, fg: Int, weight: Float = 1f): Button = Button(this).apply {
        text = txt
        isAllCaps = false
        setTextColor(fg)
        textSize = 14f
        typeface = Typeface.DEFAULT_BOLD
        background = roundBg(bg, if (bg == cardDark) lineDark else Color.TRANSPARENT, 14)
        setPadding(dp(10), dp(12), dp(10), dp(12))
        layoutParams = LinearLayout.LayoutParams(0, WRAP_CONTENT, weight).apply {
            marginStart = dp(4)
            marginEnd = dp(4)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val rootScroll = ScrollView(this).apply {
            setBackgroundColor(bgDark)
            isFillViewport = true
        }
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(20), dp(16), dp(30))
        }
        rootScroll.addView(root)

        // Header
        val title = TextView(this).apply {
            text = "Qyi Admin"
            setTextColor(inkLight)
            textSize = 22f
            typeface = Typeface.DEFAULT_BOLD
        }
        val sub = TextView(this).apply {
            text = "户外远程启停 · 显存监控 · 官网公告同步"
            setTextColor(muted)
            textSize = 12.5f
            setPadding(0, dp(2), 0, dp(16))
        }
        root.addView(title)
        root.addView(sub)

        // Live Status Card
        val statusCard = makeCard()
        statusBadge = TextView(this).apply {
            text = "● 未连接（请填写令牌并刷新）"
            setTextColor(warm)
            textSize = 13f
            typeface = Typeface.DEFAULT_BOLD
            background = roundBg(warmSoft, Color.TRANSPARENT, 999)
            setPadding(dp(12), dp(5), dp(12), dp(5))
            gravity = Gravity.START
            layoutParams = LinearLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT).apply {
                bottomMargin = dp(10)
            }
        }
        statusDetail = TextView(this).apply {
            text = "服务状态：—\n保险箱状态：—\n运行时间：—"
            setTextColor(inkLight)
            textSize = 13.5f
            setLineSpacing(dp(4).toFloat(), 1f)
        }
        gpuDetail = TextView(this).apply {
            text = "GPU：—"
            setTextColor(muted)
            textSize = 12f
            setPadding(0, dp(8), 0, 0)
        }
        statusCard.addView(statusBadge)
        statusCard.addView(statusDetail)
        statusCard.addView(gpuDetail)
        root.addView(statusCard)

        // Action Buttons Row 1
        val row1 = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply {
                bottomMargin = dp(8)
            }
        }
        val btnStart = makeBtn("启动 Qyi", accent, Color.parseColor("#0D1B18"))
        val btnStop = makeBtn("停止 Qyi", danger, Color.WHITE)
        row1.addView(btnStart)
        row1.addView(btnStop)
        root.addView(row1)

        // Action Buttons Row 2
        val row2 = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply {
                bottomMargin = dp(14)
            }
        }
        val btnRestart = makeBtn("重启 Qyi", cardDark, inkLight)
        val btnRefresh = makeBtn("刷新状态", cardDark, accent)
        row2.addView(btnRestart)
        row2.addView(btnRefresh)
        root.addView(row2)

        // Connection Card
        val connCard = makeCard()
        connCard.addView(makeLabel("控制服务地址（户外 5G 默认 admin 固定域 / 也可改 Tailscale）"))
        urlInput = makeInput("https://admin.untitledcompany.studio").apply {
            setText(prefs.getString("base_url", "https://admin.untitledcompany.studio"))
        }
        connCard.addView(urlInput)
        connCard.addView(makeLabel("管理令牌（由主机 qyi_control_daemon.py 首次生成）"))
        tokenInput = makeInput("qyi-adm-...", password = true).apply {
            setText(prefs.getString("token", ""))
        }
        connCard.addView(tokenInput)
        val btnSave = Button(this).apply {
            text = "保存连接配置"
            isAllCaps = false
            setTextColor(accent)
            textSize = 13f
            background = roundBg(accentSoft, Color.TRANSPARENT, 12)
            setPadding(dp(12), dp(8), dp(12), dp(8))
        }
        connCard.addView(btnSave)
        root.addView(connCard)

        // Hub Notice Card
        val hubCard = makeCard()
        hubCard.addView(makeLabel("官网开放时间（untitledcompany.studio）"))
        hoursInput = makeInput("例如：23:30 -- 次日 08:00")
        hubCard.addView(hoursInput)
        hubCard.addView(makeLabel("官网动态公告"))
        noticeInput = makeInput("输入最新公告内容…", multiline = true)
        hubCard.addView(noticeInput)
        val btnPushHub = Button(this).apply {
            text = "同步更新到官网公告"
            isAllCaps = false
            setTextColor(inkLight)
            textSize = 13f
            background = roundBg(lineDark, Color.TRANSPARENT, 12)
            setPadding(dp(12), dp(10), dp(12), dp(10))
        }
        hubCard.addView(btnPushHub)
        root.addView(hubCard)

        // Log Card
        val logCard = makeCard()
        logCard.addView(makeLabel("主机实时日志（最近 60 行）"))
        logView = TextView(this).apply {
            text = "点击「刷新状态」拉取日志…"
            setTextColor(Color.parseColor("#B5BCC6"))
            textSize = 11f
            typeface = Typeface.MONOSPACE
            background = roundBg(bgDark, lineDark, 10)
            setPadding(dp(10), dp(10), dp(10), dp(10))
            setTextIsSelectable(true)
        }
        logCard.addView(logView)
        root.addView(logCard)

        setContentView(rootScroll)

        btnSave.setOnClickListener {
            savePrefs()
            toast("已保存连接配置")
            refreshAll()
        }
        btnRefresh.setOnClickListener { savePrefs(); refreshAll() }
        btnStart.setOnClickListener { promptVaultAndRun("/api/qyi/start", "启动 Qyi") }
        btnRestart.setOnClickListener { promptVaultAndRun("/api/qyi/restart", "重启 Qyi") }
        btnStop.setOnClickListener {
            AlertDialog.Builder(this)
                .setTitle("确认停止 Qyi？")
                .setMessage("停止后将立即释放显存，并将官网同步为「主机休息中」。")
                .setPositiveButton("停止") { _, _ -> postAction("/api/qyi/stop", JSONObject(), "已发送停止指令") }
                .setNegativeButton("取消", null)
                .show()
        }
        btnPushHub.setOnClickListener {
            savePrefs()
            val body = JSONObject().apply {
                put("open_hours", hoursInput.text.toString().trim())
                put("notice", noticeInput.text.toString().trim())
            }
            postAction("/api/hub/update", body, "公告已同步推送至官网")
        }

        if (tokenInput.text.toString().isNotBlank()) {
            refreshAll()
        }
    }

    private fun savePrefs() {
        prefs.edit()
            .putString("base_url", urlInput.text.toString().trim().trimEnd('/'))
            .putString("token", tokenInput.text.toString().trim())
            .apply()
    }

    private fun promptVaultAndRun(path: String, label: String) {
        savePrefs()
        val pwInput = EditText(this).apply {
            hint = "留空则使用主机环境变量，仅内存传递"
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
        }
        val wrap = LinearLayout(this).apply {
            setPadding(dp(20), dp(10), dp(20), 0)
            addView(pwInput)
        }
        AlertDialog.Builder(this)
            .setTitle("$label（可选解锁保险箱）")
            .setMessage("如需顺便解锁加密账户保险箱，请输入主密码；不需要可留空直接启动。")
            .setView(wrap)
            .setPositiveButton("确认$label") { _, _ ->
                val body = JSONObject().apply {
                    val pw = pwInput.text.toString().trim()
                    if (pw.isNotEmpty()) put("vault_password", pw)
                }
                postAction(path, body, "已发送${label}指令，权重加载约需 25 秒")
            }
            .setNegativeButton("取消", null)
            .show()
    }

    private fun baseUrl(): String = urlInput.text.toString().trim().trimEnd('/')
    private fun token(): String = tokenInput.text.toString().trim()

    private fun request(method: String, path: String, body: JSONObject? = null): JSONObject {
        val url = URL(baseUrl() + path)
        val conn = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = 8000
            readTimeout = 15000
            setRequestProperty("Authorization", "Bearer ${token()}")
            setRequestProperty("Accept", "application/json")
            if (body != null) {
                doOutput = true
                setRequestProperty("Content-Type", "application/json; charset=utf-8")
                outputStream.use { it.write(body.toString().toByteArray(Charsets.UTF_8)) }
            }
        }
        val code = conn.responseCode
        val stream = if (code in 200..299) conn.inputStream else conn.errorStream
        val text = stream?.bufferedReader(Charsets.UTF_8)?.readText() ?: "{}"
        conn.disconnect()
        val json = JSONObject(text)
        if (code !in 200..299) {
            throw IllegalStateException(json.optString("error", "HTTP $code"))
        }
        return json
    }

    private fun postAction(path: String, body: JSONObject, okMsg: String) {
        if (token().isEmpty()) {
            toast("请先填写管理令牌")
            return
        }
        thread {
            try {
                request("POST", path, body)
                runOnUiThread {
                    toast(okMsg)
                    refreshAll()
                }
            } catch (e: Exception) {
                runOnUiThread { toast("操作失败：${e.message}") }
            }
        }
    }

    private fun refreshAll() {
        if (token().isEmpty()) return
        thread {
            try {
                val st = request("GET", "/api/status")
                val logs = request("GET", "/api/logs?lines=60")
                runOnUiThread {
                    val running = st.optBoolean("managed_running", false)
                    val ready = st.optBoolean("http_ready", false)
                    val vault = st.optBoolean("vault_unlocked", false)
                    val up = st.optInt("uptime_sec", 0)
                    val upStr = if (up > 0) "${up / 60} 分 ${up % 60} 秒" else "—"

                    if (ready) {
                        statusBadge.text = "● Qyi 在线 · 已就绪"
                        statusBadge.setTextColor(accent)
                        statusBadge.background = roundBg(accentSoft, Color.TRANSPARENT, 999)
                    } else if (running) {
                        statusBadge.text = "● 正在加载 9B 权重…"
                        statusBadge.setTextColor(warm)
                        statusBadge.background = roundBg(warmSoft, Color.TRANSPARENT, 999)
                    } else {
                        statusBadge.text = "● Qyi 已停止 · 显存空闲"
                        statusBadge.setTextColor(muted)
                        statusBadge.background = roundBg(bgDark, lineDark, 999)
                    }

                    val pidStr = if (st.isNull("pid")) "—" else st.optInt("pid").toString()
                    statusDetail.text =
                        "托管进程：${if (running) "运行中 (PID $pidStr)" else "已停止"}\n" +
                        "对话接口：${if (ready) "可访问" else "未就绪"}  ·  保险箱：${if (vault) "已解锁" else "锁定"}\n" +
                        "运行时长：$upStr  ·  ${st.optString("server_time", "")}"

                    val gpu = st.optJSONObject("gpu")
                    gpuDetail.text = if (gpu != null && gpu.length() > 0) {
                        "GPU：${gpu.optString("name")}  ·  显存 ${gpu.optInt("mem_used_mb")}/${gpu.optInt("mem_total_mb")} MB  ·  ${gpu.optInt("temp_c")}°C  ·  ${gpu.optInt("util_pct")}%"
                    } else {
                        "GPU：暂未读取到 nvidia-smi 信息"
                    }

                    val hub = st.optJSONObject("hub")
                    if (hub != null) {
                        if (hoursInput.text.isNullOrBlank()) hoursInput.setText(hub.optString("open_hours", ""))
                        if (noticeInput.text.isNullOrBlank()) noticeInput.setText(hub.optString("notice", ""))
                    }

                    val arr = logs.optJSONArray("lines")
                    val sb = StringBuilder()
                    if (arr != null) {
                        for (i in 0 until arr.length()) {
                            sb.append(arr.optString(i)).append('\n')
                        }
                    }
                    logView.text = if (sb.isNotEmpty()) sb.toString().trimEnd() else "暂无日志"
                }
            } catch (e: Exception) {
                runOnUiThread {
                    statusBadge.text = "● 连接失败：${e.message}"
                    statusBadge.setTextColor(danger)
                    statusBadge.background = roundBg(Color.parseColor("#2E1D1D"), Color.TRANSPARENT, 999)
                }
            }
        }
    }

    private fun toast(msg: String) = Toast.makeText(this, msg, Toast.LENGTH_SHORT).show()
}
