# Qyi HarmonyOS NEXT（纯血鸿蒙 5.0 / API 12+）打包与内测分发指南

本目录（`d:\Qyi项目\qyi-hub\harmonyos`）是已完成全部代码适配的 **HarmonyOS NEXT Stage 模型原生工程**（ArkTS + `ArkWeb`），与 Android `v1.1.5-レイム (code 11)` 保持 **100% 功能同构**：

- **同构 `window.QyiApp` 桥接**：严格校验 `https://*.untitledcompany.studio` 可信源，无缝驱动两级弧形侧边栏；
- **原生状态栏 & 底部导航条日夜沉浸联动**：随系统深浅色与网页侧栏 `☾ / ☀` 按钮实时同步变色；
- **无感 `ui_rev` 增量热更新**：自动清理 `ArkWeb` 静态缓存并刷新，保留会话 Cookie，零打扰；
- **零白屏原生 ArkUI 守候卡**：断网或主机休息时自动切换纯原生暖色守候界面，切回前台满 10 秒自动静默重连，并支持 `onAppReturnFromBackground` 主动搭话感知；
- **共享书桌 `.md / .txt` 原生文件选择器**：对接鸿蒙 `@kit.CoreFileKit` `DocumentViewPicker`；
- **多级手势侧滑返回**：`onBackPress()` 逐级收起下拉框 → 二级磨砂面板 → 一级弧形快捷条 → 双击退出。

---

## 第一步：用 DevEco Studio 打开并一键自动签名（你自己真机秒装）

1. 在华为开发者联盟下载安装 **DevEco Studio NEXT / 5.0+**（Windows 版）：`https://developer.huawei.com/consumer/cn/deveco-studio/`
2. 打开 DevEco Studio → **Open** → 选择本目录：`d:\Qyi项目\qyi-hub\harmonyos`
3. 点击右上角头像登录你刚注册实名的**华为开发者账号**。
4. 菜单栏 **File → Project Structure → Project → Signing Configs**：
   - 勾选 **Support HarmonyOS** 与 **Automatically generate signature**；
   - 插上纯血鸿蒙手机（开启开发者选项与 USB 调试），点击 **OK**，DevEco 会自动向华为服务器申请调试证书与 Profile 并写进 `build-profile.json5`；
   - 点击顶部绿色三角形 **Run (`entry`)**，即可直接装进你的鸿蒙手机！

---

## 第二步：发给其他纯血鸿蒙用户（AGC 开放式测试 · 免备案 · 无需收 UDID）

纯血鸿蒙无法像安卓那样直接把未授权 `.hap` 微信发给别人双击安装，最省心的官方通道是 **AGC 开放式测试**：

1. 登录 **AppGallery Connect (AGC)**：`https://developer.huawei.com/consumer/cn/service/josp/agc/index.html`
2. 进入 **我的项目 → 新建项目 → 添加应用**：
   - 平台选 **HarmonyOS**，设备勾选 **手机 / 平板**；
   - 应用包名填：**`com.qyi.app`**（与 `AppScope/app.json5` 一致）。
3. 在 AGC 左侧 **证书、APP ID 和 Profile** 中生成 **发布证书（`.cer`）** 与 **发布 Profile（`.p7b`）**（在 DevEco Studio 菜单 **Build → Generate Key and CSR** 生成 `.p12` 密钥库与 `.csr` 上传即可）。
4. 在 DevEco Studio 的 **Project Structure → Signing Configs** 填入该发布证书与发布 Profile，然后点击菜单：
   - **Build → Build Hap(s)/APP(s) → Build APP(s)**
   - 产出路径：`harmonyos/build/outputs/default/harmonyos-default-signed.app`
5. 回到 AGC 后台 → **版本信息 → 开放式测试**：
   - 上传刚刚打出的 `.app` 包，设置测试有效期与测试人员名单（或生成**公开邀请链接 / 二维码**）；
   - 提交后通常几分钟至半小时内自动通过技术检测（无需算法备案与软著公审），把邀请链接发给纯血鸿蒙用户即可一键通过华为应用市场内测通道安装！

---

## 零门槛备用通道：PWA 全屏桌面轻应用（现已同步上线）

对于不想走测试链接的纯血鸿蒙（及 iOS）用户，现在用系统浏览器打开 `https://qyi.untitledcompany.studio`（或 `https://untitledcompany.studio`）点击浏览器菜单 **「添加到桌面」**，即可生成独立 **Qyi 桌面图标**，全屏无地址栏沉浸运行。
