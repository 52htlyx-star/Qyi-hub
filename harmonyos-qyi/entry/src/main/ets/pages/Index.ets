/*
 * Qyi 主页面（HarmonyOS ArkTS 移植版）
 *
 * 与 Android 原版 MainActivity 的对应关系：
 *   WebView                      -> Web (ArkWeb)
 *   addJavascriptInterface      -> javaScriptProxy (对象名 QyiApp)
 *   loadDataWithBaseURL          -> controller.loadData({... baseUrl: 'https://local.qyi.app/'})
 *   currentWebOriginTrusted      -> trustedOrigin
 *   SharedPreferences            -> common/Store.ets (dataPreferences)
 *   showWarmSplash               -> loadData(splashHtml)
 *   showNativeOfflineCard        -> loadData(offlineHtml)
 *   WorkManager 周期检查          -> 前台定时轮询（只检查更新，不重载页面）
 *   handleOnBackPressed          -> onBackPress + window.handleAndroidBack
 *   onResume                     -> onPageShow + window.onAppReturnFromBackground
 */
import webview from '@ohos.web.webview';
import common from '@ohos.app.ability.common';
import window from '@ohos.window';
import { BusinessError } from '@kit.BasicServicesKit';
import { picker } from '@kit.CoreFileKit';
import { connection } from '@kit.NetworkKit';
import { QyiJsBridge } from '../common/JsBridge';
import { StatusPayload, fetchStatus, isChatUrlAlive } from '../common/StatusService';
import { Updater } from '../common/Updater';
import { Store } from '../common/Store';
import { splashHtml, offlineHtml, palette, ThemePalette } from '../common/Theme';
import {
  HUB_BASE_URL, LOCAL_BASE_URL, PREFS_HOT, PREFS_STATUS,
  HARMONY_PORT_NOTICE, isTrustedWebOrigin, isTrustedApkUri, isUnderBase
} from '../common/Config';

const BACK_EXIT_INTERVAL_MS: number = 2000;
const RESUME_OFFLINE_REFETCH_SEC: number = 10;
const RESUME_BACKGROUND_HOOK_SEC: number = 10;

/** prompt 弹窗的输入参数（用 @Observed 保证打开时读取到最新值） */
@Observed
class PromptModel {
  message: string = '';
  defaultValue: string = '';
  dark: boolean = false;
}

/** H5 window.prompt() 的输入弹窗（ArkWeb 无默认实现） */
@CustomDialog
struct PromptDialog {
  controller?: CustomDialogController;
  @ObjectLink model: PromptModel;
  confirm: (value: string) => void = () => {
  };
  cancel: () => void = () => {
  };
  @State inputValue: string = '';
  @State private p: ThemePalette = new ThemePalette();

  aboutToAppear(): void {
    this.p = palette(this.model.dark);
    this.inputValue = this.model.defaultValue;
  }

  build() {
    Column({ space: 14 }) {
      Text(this.model.message.length > 0 ? this.model.message : '请输入内容')
        .fontSize(15)
        .fontColor(this.p.ink)
        .width('100%')
      TextInput({ text: this.inputValue, placeholder: '请输入内容' })
        .onAppear(() => {
          // 弹窗复用时也确保填入本次 prompt 的默认值
          this.inputValue = this.model.defaultValue;
        })
        .onChange((value: string) => {
          this.inputValue = value;
        })
        .defaultFocus(true)
        .backgroundColor(this.p.bg)
        .fontColor(this.p.ink)
        .placeholderColor(this.p.muted)
        .borderRadius(10)
        .width('100%')
      Row({ space: 10 }) {
        Button('取消')
          .layoutWeight(1)
          .backgroundColor(this.p.line)
          .fontColor(this.p.ink)
          .onClick(() => {
            this.cancel();
            try {
              this.controller?.close();
            } catch (err) {
              // 页面已销毁时忽略
            }
          })
        Button('确定')
          .layoutWeight(1)
          .backgroundColor(this.p.accent)
          .fontColor('#FFFFFF')
          .onClick(() => {
            const value: string = this.inputValue;
            this.confirm(value);
            try {
              this.controller?.close();
            } catch (err) {
              // 页面已销毁时忽略
            }
          })
      }
      .width('100%')
    }
    .padding(22)
    .backgroundColor(this.p.surf)
    .borderRadius(18)
    .width('90%')
    .constraintSize({ maxWidth: 420 })
    .onAppear(() => {
      this.p = palette(this.model.dark);
      this.inputValue = this.model.defaultValue;
    })
  }
}

@Entry
@Component
struct Index {
  @StorageLink('qyi_is_dark') @Watch('onSystemThemeChanged') private systemDark: boolean = false;
  @State private darkTheme: boolean = false;
  @State private trustedOrigin: boolean = true;
  @State private uiRev: number = 0;
  @State private uiVersion: string = '';
  @State private remoteConfig: string = '{}';
  @State private notice: string = '';
  @State private openHours: string = '';
  @State private promptModel: PromptModel = new PromptModel();

  private controller: webview.WebviewController = new webview.WebviewController();
  private bridge: QyiJsBridge = new QyiJsBridge();
  private ctx: common.UIAbilityContext | undefined = undefined;
  private netConn: connection.NetConnection | undefined = undefined;
  private watchTimer: number = -1;
  private lastStatus: StatusPayload = new StatusPayload();
  private controllerReady: boolean = false;
  private statusApplied: boolean = false;
  private loadFailed: boolean = false;
  private statusLoading: boolean = false;
  private checkingUpdate: boolean = false;
  private prevUiRev: number = 0;
  private currentUrl: string = '';
  private shouldClearWebCache: boolean = false;
  private showingOfflineFallback: boolean = false;
  private pausedAtMs: number = 0;
  private lastBackPressMs: number = 0;
  private resetHistoryOnEnd: boolean = false;
  private promptOpen: boolean = false;
  private promptConfirmAction: (value: string) => void = () => {
  };
  private promptCancelAction: () => void = () => {
  };
  private promptDialog: CustomDialogController = new CustomDialogController({
    builder: PromptDialog({
      model: this.promptModel,
      confirm: (value: string) => {
        this.finishPrompt(true, value);
      },
      cancel: () => {
        this.finishPrompt(false, '');
      }
    }),
    autoCancel: false,
    customStyle: true,
    onWillDismiss: () => {
      this.finishPrompt(false, '');
    }
  });

  aboutToAppear(): void {
    this.ctx = getContext(this) as common.UIAbilityContext;
    // 首屏对齐系统深浅色（Android 创建时读取 uiMode）；后续网页 syncTheme 可覆盖
    this.darkTheme = this.systemDark;
    this.bridge.configure(
      () => this.trustedOrigin,
      () => {
        this.handleCheckUpdate();
      },
      () => {
        this.retryConnect();
      },
      (dark: boolean) => {
        this.applySystemBarTheme(dark);
      },
      () => this.remoteConfig,
      () => this.uiRev,
      () => this.uiVersion
    );
    this.startWatchTimer();
    this.registerNetWatcher();
    this.bootstrap();
    this.applySystemBarTheme(this.darkTheme);
  }

  /** 系统深浅色切换（对齐 Android 未声明 uiMode 时重建读取夜间模式） */
  onSystemThemeChanged(): void {
    this.applySystemBarTheme(this.systemDark);
  }

  onPageHide(): void {
    this.pausedAtMs = Date.now();
    this.stopWatchTimer();
    if (this.promptOpen) {
      this.finishPrompt(false, '');
      try {
        this.promptDialog.close();
      } catch (err) {
        // 忽略
      }
    }
    try {
      // 对齐原版 onPause 的 CookieManager.flush()
      webview.WebCookieManager.saveCookieAsync().catch((err: BusinessError) => {
      });
    } catch (err) {
      // 忽略落盘失败
    }
  }

  onPageShow(): void {
    this.startWatchTimer();
    if (this.pausedAtMs <= 0) {
      return;
    }
    const awaySec: number = Math.floor((Date.now() - this.pausedAtMs) / 1000);
    this.pausedAtMs = 0;
    if (this.promptOpen) {
      return;
    }
    if (this.showingOfflineFallback && awaySec >= RESUME_OFFLINE_REFETCH_SEC) {
      this.fetchStatusAndLoad();
      return;
    }
    if (this.showingOfflineFallback || awaySec < RESUME_BACKGROUND_HOOK_SEC) {
      return;
    }
    this.callOnReturnFromBackground(awaySec);
  }

  aboutToDisappear(): void {
    this.stopWatchTimer();
    this.unregisterNetWatcher();
  }

  onBackPress(): boolean {
    if (!this.controllerReady) {
      return false;
    }
    if (this.promptOpen) {
      this.finishPrompt(false, '');
      try {
        this.promptDialog.close();
      } catch (err) {
        // 忽略
      }
      return true;
    }
    let handled: boolean = false;
    const timer: number = setTimeout(() => {
      if (handled) {
        return;
      }
      handled = true;
      this.fallbackBack();
    }, 300);
    try {
      this.controller.runJavaScript(
        '(function(){try{return window.handleAndroidBack ? !!window.handleAndroidBack() : false;}catch(e){return false;}})()',
        (err: BusinessError, value: string) => {
          if (handled) {
            return;
          }
          handled = true;
          clearTimeout(timer);
          if (value === 'true' || value === '"true"') {
            return;
          }
          this.fallbackBack();
        }
      );
    } catch (err) {
      if (!handled) {
        handled = true;
        clearTimeout(timer);
        this.fallbackBack();
      }
    }
    return true;
  }

  // ---------------- 业务逻辑 ----------------

  private async bootstrap(): Promise<void> {
    await this.loadCachedStatus();
    await this.fetchStatusAndLoad();
  }

  /** 读取上次持久化的状态，保证冷启动离线时离线页仍有内容 */
  private async loadCachedStatus(): Promise<void> {
    if (this.ctx === undefined) {
      return;
    }
    const ctx: common.UIAbilityContext = this.ctx;
    try {
      this.notice = await Store.getString(ctx, PREFS_HOT, 'last_notice', '');
      const hours: string = await Store.getString(ctx, PREFS_HOT, 'last_hours', '');
      this.openHours = hours.length > 0 ? hours : '不定期开放';
      this.remoteConfig = await Store.getString(ctx, PREFS_HOT, 'remote_config', '{}');
      this.uiRev = await Store.getInt(ctx, PREFS_HOT, 'ui_rev', 0);
      this.uiVersion = await Store.getString(ctx, PREFS_HOT, 'ui_version', '');
    } catch (err) {
      // 缓存读取失败不影响主流程
    }
  }

  /** 手动检查：必须现场拉取最新状态，不能用旧缓存糊弄用户 */
  private async handleCheckUpdate(): Promise<void> {
    if (this.ctx === undefined || this.checkingUpdate) {
      return;
    }
    const ctx: common.UIAbilityContext = this.ctx;
    const ui = this.getUIContext();
    this.checkingUpdate = true;
    try {
      const status: StatusPayload = await fetchStatus(6000);
      this.lastStatus = status;
      await Updater.checkManually(ui, ctx, status);
    } catch (err) {
      Updater.showNetworkError(ui);
    } finally {
      this.checkingUpdate = false;
    }
  }

  /** 首次进入：拉状态 + 决定落地页 */
  private async fetchStatusAndLoad(): Promise<void> {
    if (this.ctx === undefined || this.statusLoading) {
      return;
    }
    const ctx: common.UIAbilityContext = this.ctx;
    this.statusLoading = true;
    try {
      const status: StatusPayload = await fetchStatus(6000);
      this.lastStatus = status;
      this.statusApplied = true;
      this.loadFailed = false;
      try {
        await this.persistStatus(ctx, status, true);
      } catch (err) {
        // 持久化失败不应阻断页面加载
      }
      await this.navigateToStatus(status);
      try {
        await Updater.maybeProactive(this.getUIContext(), ctx, status);
      } catch (err) {
        // 主动提醒失败静默处理
      }
    } catch (err) {
      this.loadFailed = true;
      this.showingOfflineFallback = true;
      if (this.controllerReady) {
        this.showOfflineCard(this.notice);
      }
    } finally {
      this.statusLoading = false;
    }
  }

  /** 离线卡「重新检测」：先回到唤醒页再拉取状态（对齐 Android retryConnect 的 showWarmSplash） */
  private retryConnect(): void {
    if (this.controllerReady) {
      this.showingOfflineFallback = false;
      this.loadLocalHtml(splashHtml(this.darkTheme));
    }
    this.fetchStatusAndLoad();
  }

  /** 定时轮询：只检查更新并刷新快照，绝不重载当前页面（避免打断对话） */
  private async refreshStatus(): Promise<void> {
    if (this.ctx === undefined) {
      return;
    }
    const ctx: common.UIAbilityContext = this.ctx;
    try {
      const status: StatusPayload = await fetchStatus(6000);
      this.lastStatus = status;
      try {
        await this.persistStatus(ctx, status, false);
      } catch (err) {
        // 忽略持久化失败
      }
      if (!this.promptOpen && this.controllerReady && (this.loadFailed || this.isLocalPage())) {
        // 网络恢复后自动从离线卡/本地页回到正常页面
        this.statusApplied = true;
        this.loadFailed = false;
        await this.navigateToStatus(status);
      }
      if (!this.promptOpen) {
        try {
          await Updater.maybeProactive(this.getUIContext(), ctx, status);
        } catch (err) {
          // 忽略提醒失败
        }
      }
    } catch (err) {
      // 轮询失败静默处理
    }
  }

  /** 仅持久化状态，不触发页面跳转；轮询时不消耗 ui_rev 变化 */
  private async persistStatus(ctx: common.UIAbilityContext, status: StatusPayload,
                              updateUiRevision: boolean): Promise<void> {
    const prefs = await Store.get(ctx, PREFS_HOT);
    if (updateUiRevision) {
      this.prevUiRev = await Store.getInt(ctx, PREFS_HOT, 'ui_rev', 0);
      if (status.uiRev > this.prevUiRev) {
        // ui_rev 升级：静默清理静态缓存 + 附加 _r 参数刷页面（对齐 Android clearCache）
        this.shouldClearWebCache = true;
      }
      await prefs.put('ui_rev', status.uiRev);
      await prefs.put('ui_version', status.uiVersion);
      this.uiRev = status.uiRev;
      this.uiVersion = status.uiVersion;
    }
    await prefs.put('apk_sha256', status.apkSha256);
    await prefs.put('last_hours', status.openHours.length > 0 ? status.openHours : '不定期开放');
    await prefs.put('last_notice', status.notice);
    await prefs.put('remote_config', status.configJson);
    await prefs.flush();

    this.remoteConfig = status.configJson;
    this.notice = status.notice;
    this.openHours = status.openHours.length > 0 ? status.openHours : '不定期开放';

    const snap = await Store.get(ctx, PREFS_STATUS);
    await snap.put('was_open', status.isOpen);
    await snap.put('last_code', status.versionCode);
    await snap.put('last_notice', status.notice);
    await snap.flush();
  }

  /** 按服务端状态决定落地页 */
  private async navigateToStatus(status: StatusPayload): Promise<void> {
    if (!this.controllerReady) {
      return;
    }
    let target: string = HUB_BASE_URL + '/?app=1';
    const chatReady: boolean = status.isOpen
      && status.chatUrl.toLowerCase().startsWith('https://')
      && await isChatUrlAlive(status.chatUrl);
    if (chatReady) {
      this.showingOfflineFallback = false;
      target = status.chatUrl;
      if (status.uiRev > this.prevUiRev) {
        target = this.appendUiRevParam(target, status.uiRev);
      }
    } else {
      // 对齐 Android：非聊天直连均为「休息/离线」态，回到前台需重新拉取
      this.showingOfflineFallback = true;
      if (status.isOpen) {
        target = HUB_BASE_URL + '/?app=1&offline=1&r=' + status.uiRev.toString();
      } else {
        target = HUB_BASE_URL + '/?app=1&r=' + status.uiRev.toString();
      }
    }
    try {
      this.resetHistoryOnEnd = true;
      if (this.shouldClearWebCache) {
        this.shouldClearWebCache = false;
        try {
          this.controller.removeCache(true);
        } catch (err) {
          // 清理缓存失败不影响加载
        }
      }
      this.controller.loadUrl(target);
    } catch (err) {
      this.showOfflineCard(this.notice);
    }
  }

  /** 与原版一致：参数名为 _r */
  private appendUiRevParam(url: string, rev: number): string {
    if (rev <= 0) {
      return url;
    }
    const sep: string = url.indexOf('?') >= 0 ? '&' : '?';
    return url + sep + '_r=' + rev.toString();
  }

  private loadLocalHtml(html: string): void {
    if (!this.controllerReady) {
      return;
    }
    // 本地页（唤醒/离线卡片）由应用自己生成，允许 JS 桥（离线卡重连按钮依赖它）
    this.trustedOrigin = true;
    try {
      this.resetHistoryOnEnd = true;
      this.controller.loadData(html, 'text/html', 'UTF-8', LOCAL_BASE_URL + '/');
    } catch (err) {
      // 忽略本地页加载失败
    }
  }

  private showOfflineCard(notice: string): void {
    this.showingOfflineFallback = true;
    this.loadLocalHtml(offlineHtml(this.darkTheme, notice, this.openHours, this.uiVersion));
  }

  private isLocalPage(): boolean {
    return this.currentUrl.startsWith('about:')
      || this.currentUrl.startsWith('data:')
      || isUnderBase(this.currentUrl, LOCAL_BASE_URL);
  }

  /** 主框架加载失败：官网/本地页用离线卡片，聊天域名失败则回官网离线页 */
  private handleMainFrameError(url: string): void {
    if (!this.controllerReady || url.length === 0
      || url.startsWith('about:') || url.startsWith('data:')) {
      return;
    }
    if (isUnderBase(url, LOCAL_BASE_URL)) {
      // 本地生成页自身报错时不再递归加载，避免循环
      return;
    }
    if (isUnderBase(url, HUB_BASE_URL)) {
      this.showOfflineCard(this.notice);
      return;
    }
    this.showingOfflineFallback = true;
    try {
      this.resetHistoryOnEnd = true;
      this.controller.loadUrl(HUB_BASE_URL + '/?app=1&offline=1&r=' + this.uiRev.toString());
    } catch (err) {
      this.showOfflineCard(this.notice);
    }
  }

  /** 在官网内置页追加 HarmonyOS 移植版说明（服务端公告由 status.json 下发，不能直接改） */
  private injectHarmonyNotice(): void {
    if (!this.controllerReady || !isUnderBase(this.currentUrl, HUB_BASE_URL)) {
      return;
    }
    const script: string = '(function(){try{' +
      'var old=document.getElementById("qyiHarmonyNotice");if(old){return;}' +
      'var card=document.querySelector("#appShell .app-card");if(!card){return;}' +
      'var info=document.querySelector("#appShell .app-info");' +
      'var notice=document.querySelector("#appShell #appNoticeText");' +
      'var el=document.createElement("div");el.id="qyiHarmonyNotice";' +
      'el.style.cssText="margin-top:6px;padding-top:6px;border-top:1px dashed var(--line);font-size:11.5px;line-height:1.6;color:var(--warm);text-align:left;";' +
      'el.textContent=' + JSON.stringify(HARMONY_PORT_NOTICE) + ';' +
      'if(notice&&notice.parentNode){notice.parentNode.insertBefore(el,notice.nextSibling);}' +
      'else if(info){info.appendChild(el);}' +
      'else{el.style.marginBottom="16px";card.appendChild(el);}' +
      'var foot=document.querySelector("#appShell #appFootInfo");' +
      'if(foot){try{var v=window.QyiApp&&window.QyiApp.getVersionName?window.QyiApp.getVersionName():"";' +
      'foot.textContent="HarmonyOS 非官方自维护版"+(v?" · v"+v:"")+" · 仅前台同步主机状态";}catch(e2){}}' +
      'try{if(!window.onAppReturnFromBackground){' +
      'window.onAppReturnFromBackground=function(){try{var b=document.getElementById("appBtnRefresh");if(b){b.click();}}catch(e3){}};' +
      '}}catch(e3){}' +
      'var retry=document.getElementById("appBtnRetry");' +
      'if(retry){retry.onclick=function(){try{if(window.QyiApp&&window.QyiApp.retryConnect){window.QyiApp.retryConnect();return;}}catch(e4){}' +
      'try{if(typeof loadStatus==="function"){loadStatus();}}catch(e5){}};}' +
      '}catch(e){}})();';
    try {
      this.controller.runJavaScript(script);
    } catch (err) {
      // 非官网内置页时忽略
    }
  }

  private callOnReturnFromBackground(awaySec: number): void {
    if (!this.controllerReady) {
      return;
    }
    try {
      this.controller.runJavaScript(
        'window.onAppReturnFromBackground && window.onAppReturnFromBackground(' + awaySec.toString() + ', "");'
      );
    } catch (err) {
      // 页面没有该钩子时忽略
    }
  }

  /** 与原版 applySystemBarTheme 一致：同步状态栏 / 导航栏 / 窗口底色 */
  private applySystemBarTheme(dark: boolean): void {
    this.darkTheme = dark;
    if (this.ctx === undefined) {
      return;
    }
    const bg: string = palette(dark).bg;
    const content: string = dark ? '#FFFFFF' : '#000000';
    try {
      const ctx: common.UIAbilityContext = this.ctx;
      window.getLastWindow(ctx).then((win: window.Window) => {
        try {
          win.setWindowBackgroundColor(bg);
          win.setWindowSystemBarProperties({
            statusBarColor: bg,
            navigationBarColor: bg,
            statusBarContentColor: content,
            navigationBarContentColor: content
          }).catch((err: BusinessError) => {
          });
        } catch (err) {
          // 忽略系统栏设置失败
        }
      }).catch((err: BusinessError) => {
      });
    } catch (err) {
      // 忽略系统栏设置失败
    }
  }

  /** 与 Android 原版 handleOnBackPressed 的兜底逻辑一致 */
  private fallbackBack(): void {
    let canBack: boolean = false;
    try {
      canBack = this.controller.accessBackward();
    } catch (err) {
      canBack = false;
    }
    const isLocal: boolean = this.isLocalPage();
    if (canBack && !isLocal) {
      try {
        this.controller.backward();
        return;
      } catch (err) {
        // 后退失败时走退出逻辑
      }
    }
    const now: number = Date.now();
    if (now - this.lastBackPressMs < BACK_EXIT_INTERVAL_MS) {
      if (this.ctx !== undefined) {
        this.ctx.terminateSelf().catch((err: BusinessError) => {
        });
      }
      return;
    }
    this.lastBackPressMs = now;
    try {
      this.getUIContext().getPromptAction().showToast({ message: '再按一次退出 Qyi' });
    } catch (err) {
      // 忽略提示失败
    }
  }

  /** 结束 prompt：确保只回传一次结果 */
  private finishPrompt(confirmed: boolean, value: string): void {
    if (!this.promptOpen) {
      return;
    }
    this.promptOpen = false;
    try {
      if (confirmed) {
        this.promptConfirmAction(value);
      } else {
        this.promptCancelAction();
      }
    } catch (err) {
      // 页面已销毁时回传结果可能失败
    }
    this.promptConfirmAction = () => {
    };
    this.promptCancelAction = () => {
    };
  }

  /** 订阅系统网络变化：联网恢复后立即重连，无需等待 15 分钟轮询或前后台切换 */
  private registerNetWatcher(): void {
    if (this.netConn !== undefined) {
      return;
    }
    try {
      const conn: connection.NetConnection = connection.createNetConnection();
      conn.register((err: BusinessError) => {
        if (err) {
          return;
        }
      });
      conn.on('netAvailable', (_data: connection.NetHandle) => {
        if (this.showingOfflineFallback || this.loadFailed) {
          this.fetchStatusAndLoad();
        }
      });
      this.netConn = conn;
    } catch (err) {
      this.netConn = undefined;
    }
  }

  private unregisterNetWatcher(): void {
    if (this.netConn === undefined) {
      return;
    }
    try {
      this.netConn.unregister((err: BusinessError) => {
      });
    } catch (err) {
      // 忽略注销失败
    }
    this.netConn = undefined;
  }

  private startWatchTimer(): void {
    this.stopWatchTimer();
    // 原版 WorkManager 周期 15 分钟；前台用定时器对齐（仅轮询更新）
    this.watchTimer = setInterval(() => {
      this.refreshStatus();
    }, 15 * 60 * 1000);
  }

  private stopWatchTimer(): void {
    if (this.watchTimer >= 0) {
      clearInterval(this.watchTimer);
      this.watchTimer = -1;
    }
  }

  build() {
    Stack() {
      Web({
        src: 'about:blank',
        controller: this.controller
      })
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .databaseAccess(true)
        .fileAccess(false)
        .mixedMode(MixedMode.None)
        .textZoomRatio(100)
        .verticalScrollBarAccess(false)
        .horizontalScrollBarAccess(false)
        .javaScriptProxy({
          object: this.bridge,
          name: 'QyiApp',
          controller: this.controller,
          methodList: [
            'checkUpdate',
            'getRemoteConfig',
            'getUiRev',
            'getUiVersion',
            'getVersionCode',
            'getVersionName',
            'retryConnect',
            'syncTheme'
          ]
        })
        .cacheMode(CacheMode.Default)
        .onControllerAttached(() => {
          this.controllerReady = true;
          try {
            // 对齐 Android：接受 Cookie 与第三方 Cookie（聊天域名会话依赖）
            webview.WebCookieManager.putAcceptCookieEnabled(true);
            webview.WebCookieManager.putAcceptThirdPartyCookieEnabled(true);
          } catch (err) {
            // Cookie 权限设置失败时沿用默认
          }
          try {
            // 对齐 Android WebView 的 "; wv" 标记，让网页能识别「应用内打开」
            const ua: string = webview.WebviewController.getDefaultUserAgent();
            if (ua.length > 0 && ua.indexOf('; wv') < 0) {
              this.controller.setCustomUserAgent(ua + '; wv)');
            }
          } catch (err) {
            // 保留默认 UA
          }
          if (this.statusApplied) {
            this.navigateToStatus(this.lastStatus);
          } else if (this.loadFailed) {
            this.showOfflineCard(this.notice);
          } else {
            this.loadLocalHtml(splashHtml(this.darkTheme));
          }
        })
        .onLoadIntercept((event) => {
          if (event === undefined || event.data === undefined) {
            return false;
          }
          const url: string = event.data.getRequestUrl();
          const lower: string = url.toLowerCase();
          if (lower.endsWith('.apk') || lower.indexOf('.apk?') >= 0) {
            // HarmonyOS 不能直接安装 APK：可信来源提示去官方渠道更新，其余一律拦截
            try {
              this.getUIContext().getPromptAction().showToast({
                message: isTrustedApkUri(url)
                  ? 'HarmonyOS 版请通过官方渠道更新，不支持直接安装 APK'
                  : '已拦截非官方来源安装包链接'
              });
            } catch (err) {
              // 提示失败忽略
            }
            return true;
          }
          return false;
        })
        .onPageBegin((event) => {
          if (event !== undefined && event.url !== undefined) {
            const url: string = event.url;
            this.currentUrl = url;
            this.trustedOrigin = isTrustedWebOrigin(url);
            if (url.length > 0
              && !isUnderBase(url, LOCAL_BASE_URL)
              && !url.startsWith('about:')
              && !url.startsWith('data:')) {
              this.showingOfflineFallback = url.indexOf('offline=1') >= 0;
            }
          }
        })
        .onPageEnd((event) => {
          if (event !== undefined && event.url !== undefined) {
            const url: string = event.url;
            this.currentUrl = url;
            this.trustedOrigin = isTrustedWebOrigin(url);
            if (this.resetHistoryOnEnd) {
              this.resetHistoryOnEnd = false;
              try {
                // 清掉启动时 about:blank / 本地唤醒页，避免返回键退到空白页
                this.controller.clearHistory();
              } catch (err) {
                // 忽略
              }
            }
            this.injectHarmonyNotice();
            try {
              // 对齐 Android onPageFinished 的 CookieManager.flush()
              webview.WebCookieManager.saveCookieAsync().catch((err: BusinessError) => {
              });
            } catch (err) {
              // 落盘失败忽略
            }
          }
        })
        .onErrorReceive((event) => {
          if (event !== undefined && event.request !== undefined && event.request.isMainFrame()) {
            this.handleMainFrameError(event.request.getRequestUrl());
          }
        })
        .onShowFileSelector((event) => {
          // 对齐 Android onShowFileChooser：网页选择文件时拉起系统文件选择器
          if (event === undefined) {
            return false;
          }
          const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker();
          const opts: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
          opts.maxSelectNumber = 1;
          docPicker.select(opts).then((uris: Array<string>) => {
            event.result.handleFileList(uris ?? []);
          }).catch((err: BusinessError) => {
            event.result.handleFileList([]);
          });
          return true;
        })
        .onAlert((event) => {
          if (event !== undefined) {
            try {
              this.getUIContext().showAlertDialog({
                title: '提示',
                message: event.message,
                confirm: {
                  value: '确定',
                  action: () => {
                    try {
                      event.result.handleConfirm();
                    } catch (err) {
                      // 页面已销毁时忽略
                    }
                  }
                },
                cancel: () => {
                  try {
                    event.result.handleCancel();
                  } catch (err) {
                    // 页面已销毁时忽略
                  }
                }
              });
            } catch (err) {
              event.result.handleConfirm();
            }
          }
          return true;
        })
        .onConfirm((event) => {
          if (event !== undefined) {
            try {
              this.getUIContext().showAlertDialog({
                title: '请确认',
                message: event.message,
                primaryButton: {
                  value: '取消',
                  action: () => {
                    try {
                      event.result.handleCancel();
                    } catch (err) {
                      // 页面已销毁时忽略
                    }
                  }
                },
                secondaryButton: {
                  value: '确定',
                  action: () => {
                    try {
                      event.result.handleConfirm();
                    } catch (err) {
                      // 页面已销毁时忽略
                    }
                  }
                },
                cancel: () => {
                  try {
                    event.result.handleCancel();
                  } catch (err) {
                    // 页面已销毁时忽略
                  }
                }
              });
            } catch (err) {
              event.result.handleCancel();
            }
          }
          return true;
        })
        .onPrompt((event) => {
          if (event !== undefined) {
            if (this.promptOpen) {
              event.result.handleCancel();
              return true;
            }
            const result = event.result;
            this.promptOpen = true;
            this.promptModel.message = typeof event.message === 'string' ? event.message : '';
            this.promptModel.defaultValue = typeof event.value === 'string' ? event.value : '';
            this.promptModel.dark = this.darkTheme;
            this.promptConfirmAction = (value: string) => {
              result.handlePromptConfirm(value);
            };
            this.promptCancelAction = () => {
              result.handleCancel();
            };
            try {
              this.promptDialog.open();
            } catch (err) {
              this.promptOpen = false;
              result.handleCancel();
            }
          }
          return true;
        })
        .width('100%')
        .height('100%')
        .backgroundColor(palette(this.darkTheme).bg)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(palette(this.darkTheme).bg)
  }
}
