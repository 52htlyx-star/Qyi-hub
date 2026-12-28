import { webview } from '@kit.ArkWeb';
import { http } from '@kit.NetworkKit';
import { preferences } from '@kit.ArkData';
import { picker } from '@kit.CoreFileKit';
import { window } from '@kit.ArkUI';
import { common, Want } from '@kit.AbilityKit';

const HUB_BASE_URL: string = 'https://untitledcompany.studio';
const APP_VERSION_NAME: string = '1.1.7';
const APP_VERSION_CODE: number = 13;
const PREFS_NAME: string = 'qyi_hot_prefs';

interface StatusPayload {
  is_open?: boolean;
  chat_url?: string;
  open_hours?: string;
  notice?: string;
  latest_version?: string;
  ui_version?: string;
  version_code?: number;
  ui_rev?: number;
  config?: Record<string, Object>;
}

/**
 * 与 Android 客户端 100% 同构的 window.QyiApp 桥接对象：
 * 前端两级弧形侧栏、日夜状态栏沉浸切换、热更新读取无需改一行 JS 代码即可在纯血鸿蒙无缝运行。
 */
class QyiJsBridge {
  private host: HostCallbacks;

  constructor(host: HostCallbacks) {
    this.host = host;
  }

  getVersionName(): string {
    return this.host.isOriginTrusted() ? APP_VERSION_NAME : '';
  }

  getVersionCode(): number {
    return this.host.isOriginTrusted() ? APP_VERSION_CODE : 0;
  }

  getUiRev(): number {
    return this.host.isOriginTrusted() ? this.host.getCachedUiRev() : 0;
  }

  getUiVersion(): string {
    return this.host.isOriginTrusted() ? this.host.getCachedUiVersion() : '';
  }

  getRemoteConfig(): string {
    return this.host.isOriginTrusted() ? this.host.getCachedRemoteConfig() : '{}';
  }

  syncTheme(isDark: boolean): void {
    if (!this.host.isOriginTrusted()) {
      return;
    }
    this.host.applyThemeFromWeb(Boolean(isDark));
  }

  checkUpdate(): void {
    if (!this.host.isOriginTrusted()) {
      return;
    }
    this.host.checkUpdateManually();
  }

  retryConnect(): void {
    if (!this.host.isOriginTrusted()) {
      return;
    }
    this.host.reconnectNow();
  }
}

class HostCallbacks {
  isOriginTrusted: () => boolean;
  getCachedUiRev: () => number;
  getCachedUiVersion: () => string;
  getCachedRemoteConfig: () => string;
  applyThemeFromWeb: (isDark: boolean) => void;
  checkUpdateManually: () => void;
  reconnectNow: () => void;

  constructor(
    isOriginTrusted: () => boolean,
    getCachedUiRev: () => number,
    getCachedUiVersion: () => string,
    getCachedRemoteConfig: () => string,
    applyThemeFromWeb: (isDark: boolean) => void,
    checkUpdateManually: () => void,
    reconnectNow: () => void
  ) {
    this.isOriginTrusted = isOriginTrusted;
    this.getCachedUiRev = getCachedUiRev;
    this.getCachedUiVersion = getCachedUiVersion;
    this.getCachedRemoteConfig = getCachedRemoteConfig;
    this.applyThemeFromWeb = applyThemeFromWeb;
    this.checkUpdateManually = checkUpdateManually;
    this.reconnectNow = reconnectNow;
  }
}

@Entry
@Component
struct Index {
  @StorageLink('qyi_is_dark') @Watch('onSystemThemeChanged') isDark: boolean = false;
  @State viewState: 'splash' | 'web' | 'offline' = 'splash';
  @State currentUrl: string = `${HUB_BASE_URL}/?app=1`;
  @State cachedHours: string = '不定期开放';
  @State cachedNotice: string = '主机正在安静休息中，或当前网络暂未连通。';
  @State cachedUiRev: number = 0;
  @State cachedUiVersion: string = '';
  @State cachedRemoteConfig: string = '{}';

  private controller: webview.WebviewController = new webview.WebviewController();
  private jsBridge: QyiJsBridge = new QyiJsBridge(new HostCallbacks(
    (): boolean => this.trustedOrigin,
    (): number => this.cachedUiRev,
    (): string => this.cachedUiVersion,
    (): string => this.cachedRemoteConfig,
    (dark: boolean): void => this.applyThemeFromWeb(dark),
    (): void => { this.checkUpdateManually(); },
    (): void => this.reconnectNow()
  ));
  private trustedOrigin: boolean = true;
  private shouldClearWebCache: boolean = false;
  private shouldClearHistoryOnEnd: boolean = true;
  private webMounted: boolean = false;
  private pausedAtMs: number = 0;
  private lastBackMs: number = 0;
  private prefs: preferences.Preferences | null = null;

  aboutToAppear(): void {
    this.initPrefsAndConnect();
  }

  onSystemThemeChanged(): void {
    this.updateSystemBarColors(this.isDark);
  }

  onPageHide(): void {
    this.pausedAtMs = Date.now();
    try {
      webview.WebCookieManager.saveCookieAsync();
    } catch (_) {
    }
  }

  onPageShow(): void {
    if (this.pausedAtMs > 0) {
      const awaySec = Math.floor((Date.now() - this.pausedAtMs) / 1000);
      this.pausedAtMs = 0;
      if (this.viewState === 'offline' && awaySec >= 10) {
        this.reconnectNow();
      } else if (this.viewState === 'web' && awaySec >= 20 && this.webMounted) {
        try {
          this.controller.runJavaScript(
            `window.onAppReturnFromBackground && window.onAppReturnFromBackground(${awaySec});`
          );
        } catch (_) {
        }
      }
    }
  }

  isOriginTrusted(): boolean {
    return this.trustedOrigin;
  }

  getCachedUiRev(): number {
    return this.cachedUiRev;
  }

  getCachedUiVersion(): string {
    return this.cachedUiVersion;
  }

  getCachedRemoteConfig(): string {
    return this.cachedRemoteConfig;
  }

  applyThemeFromWeb(dark: boolean): void {
    this.isDark = dark;
    this.updateSystemBarColors(dark);
  }

  private checkTrustedUrl(rawUrl: string): boolean {
    if (!rawUrl || rawUrl.startsWith('about:blank')) {
      return true;
    }
    const lower = rawUrl.toLowerCase();
    if (!lower.startsWith('https://')) {
      return false;
    }
    const withoutScheme = lower.slice('https://'.length);
    const host = withoutScheme.split('/')[0].split(':')[0];
    return host === 'untitledcompany.studio' ||
      host.endsWith('.untitledcompany.studio') ||
      host === 'qyi-hub.pages.dev';
  }

  private hostCtx(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private toast(msg: string, dur: number = 1800): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: dur });
    } catch (_) {
    }
  }

  private updateSystemBarColors(dark: boolean): void {
    const ctx = this.hostCtx();
    const bg = dark ? '#121417' : '#F5F3EE';
    const fg = dark ? '#E4E6EA' : '#2B2D31';
    window.getLastWindow(ctx).then((win) => {
      win.setWindowBackgroundColor(bg);
      win.setWindowSystemBarProperties({
        statusBarColor: bg,
        navigationBarColor: bg,
        statusBarContentColor: fg,
        navigationBarContentColor: fg
      });
    }).catch(() => {});
  }

  private async initPrefsAndConnect(): Promise<void> {
    try {
      const ctx = this.hostCtx();
      this.prefs = await preferences.getPreferences(ctx, PREFS_NAME);
      this.cachedUiRev = Number(await this.prefs.get('ui_rev', 0));
      this.cachedUiVersion = String(await this.prefs.get('ui_version', ''));
      this.cachedHours = String(await this.prefs.get('last_hours', '不定期开放'));
      this.cachedNotice = String(await this.prefs.get('last_notice', this.cachedNotice));
      this.cachedRemoteConfig = String(await this.prefs.get('remote_config', '{}'));
    } catch (_) {
    }
    this.updateSystemBarColors(this.isDark);
    await this.fetchStatusAndRoute();
  }

  private async httpGetString(url: string, timeoutMs: number = 5500): Promise<string | null> {
    if (!url.toLowerCase().startsWith('https://')) {
      return null;
    }
    const req = http.createHttp();
    try {
      const resp = await req.request(url, {
        method: http.RequestMethod.GET,
        connectTimeout: timeoutMs,
        readTimeout: timeoutMs,
        header: {
          'Cache-Control': 'no-cache',
          'User-Agent': `QyiHarmonyNext/${APP_VERSION_NAME}`
        }
      });
      if (resp.responseCode >= 200 && resp.responseCode < 300 && typeof resp.result === 'string') {
        return resp.result;
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      req.destroy();
    }
  }

  private async probeChatAlive(chatUrl: string): Promise<boolean> {
    const clean = chatUrl.replace(/\/+$/, '');
    const res = await this.httpGetString(`${clean}/api/bootstrap?t=${Date.now()}`, 3500);
    return res !== null;
  }

  private async fetchStatusAndRoute(): Promise<void> {
    const raw = await this.httpGetString(`${HUB_BASE_URL}/status.json?t=${Date.now()}`, 6000);
    if (!raw) {
      this.viewState = 'offline';
      return;
    }
    try {
      const st = JSON.parse(raw) as StatusPayload;
      const remoteUiRev = Number(st.ui_rev ?? 0);
      if (remoteUiRev > this.cachedUiRev) {
        this.shouldClearWebCache = true;
      }
      this.cachedUiRev = remoteUiRev;
      this.cachedUiVersion = String(st.ui_version ?? '');
      this.cachedHours = String(st.open_hours ?? '不定期开放');
      this.cachedNotice = String(st.notice ?? '');
      this.cachedRemoteConfig = st.config ? JSON.stringify(st.config) : '{}';

      if (this.prefs) {
        await this.prefs.put('ui_rev', this.cachedUiRev);
        await this.prefs.put('ui_version', this.cachedUiVersion);
        await this.prefs.put('last_hours', this.cachedHours);
        await this.prefs.put('last_notice', this.cachedNotice);
        await this.prefs.put('remote_config', this.cachedRemoteConfig);
        await this.prefs.flush();
      }

      const isOpen = Boolean(st.is_open);
      const chatUrl = String(st.chat_url ?? '').trim();
      let nextUrl = `${HUB_BASE_URL}/?app=1&r=${remoteUiRev}`;
      if (isOpen && chatUrl.startsWith('https://') && await this.probeChatAlive(chatUrl)) {
        const sep = chatUrl.includes('?') ? '&' : '?';
        nextUrl = this.shouldClearWebCache ? `${chatUrl}${sep}_r=${remoteUiRev}` : chatUrl;
      } else if (isOpen) {
        nextUrl = `${HUB_BASE_URL}/?app=1&offline=1&r=${remoteUiRev}`;
      }

      this.currentUrl = nextUrl;
      this.shouldClearHistoryOnEnd = true;
      this.viewState = 'web';
      if (this.webMounted) {
        if (this.shouldClearWebCache) {
          this.shouldClearWebCache = false;
          this.controller.removeCache(true);
        }
        this.controller.loadUrl(nextUrl);
      }
    } catch (_) {
      this.viewState = 'offline';
    }
  }

  reconnectNow(): void {
    this.viewState = 'splash';
    this.fetchStatusAndRoute();
  }

  async checkUpdateManually(): Promise<void> {
    this.toast('正在检查版本状态…', 1500);
    const raw = await this.httpGetString(`${HUB_BASE_URL}/status.json?t=${Date.now()}`, 5500);
    if (!raw) {
      this.toast('网络连接异常，请稍后再试', 2000);
      return;
    }
    try {
      const st = JSON.parse(raw) as StatusPayload;
      const remoteCode = Number(st.version_code ?? APP_VERSION_CODE);
      const latestVer = String(st.latest_version ?? APP_VERSION_NAME);
      if (remoteCode > APP_VERSION_CODE) {
        this.getUIContext().showAlertDialog({
          title: `发现 Qyi 新版本 v${latestVer}`,
          message: `${st.notice ?? '已有新版客户端发布。'}\n\n纯血鸿蒙端请通过华为应用市场开放式测试链接或官网更新通道升级。`,
          primaryButton: {
            value: '稍后',
            action: () => {}
          },
          secondaryButton: {
            value: '打开官网',
            action: () => {
              const ctx = this.hostCtx();
              const want: Want = { action: 'ohos.want.action.viewData', uri: HUB_BASE_URL };
              ctx.startAbility(want).catch(() => {});
            }
          }
        });
      } else {
        const uiExtra = this.cachedUiVersion ? `（热更新 UI：${this.cachedUiVersion}）` : '';
        this.toast(`当前已是最新鸿蒙客户端 v${APP_VERSION_NAME}${uiExtra}`, 2200);
      }
    } catch (_) {
      this.toast('版本信息解析失败', 1800);
    }
  }

  private canSafelyGoBack(): boolean {
    try {
      if (!this.controller.accessBackward()) {
        return false;
      }
      const hist = this.controller.getBackForwardEntries();
      const prevIdx = hist.currentIndex - 1;
      if (prevIdx < 0) {
        return false;
      }
      const prevItem = hist.getItemAtIndex(prevIdx);
      const prevUrl = String(prevItem?.historyUrl ?? prevItem?.historyRawUrl ?? '');
      if (!prevUrl ||
        prevUrl.startsWith('about:blank') ||
        prevUrl.includes('offline=1') ||
        prevUrl.includes('?app=1')) {
        return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  onBackPress(): boolean {
    if (this.viewState === 'web' && this.webMounted) {
      try {
        this.controller.runJavaScript(
          '(function(){return window.handleAndroidBack ? !!window.handleAndroidBack() : false;})()',
          (err, result) => {
            if (!err && result === 'true') {
              return;
            }
            try {
              if (this.canSafelyGoBack()) {
                this.controller.backward();
                return;
              }
            } catch (_) {
            }
            this.confirmDoubleBackExit();
          }
        );
        return true;
      } catch (_) {
      }
    }
    return this.confirmDoubleBackExit();
  }

  private confirmDoubleBackExit(): boolean {
    const now = Date.now();
    if (now - this.lastBackMs < 2000) {
      const ctx = this.hostCtx();
      ctx.terminateSelf().catch(() => {});
      return true;
    }
    this.lastBackMs = now;
    this.toast('再按一次退出 Qyi', 1600);
    return true;
  }

  @Builder
  SplashView() {
    Column() {
      Row()
        .width(14)
        .height(14)
        .borderRadius(7)
        .backgroundColor(this.isDark ? '#82B5AC' : '#5B8C85')
        .margin({ bottom: 18 })
      Text('Qyi')
        .fontSize(21)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.isDark ? '#E4E6EA' : '#2B2D31')
        .letterSpacing(1.2)
      Text('Core v0.6.1 · 正在唤醒连接…')
        .fontSize(12)
        .fontColor(this.isDark ? '#8B919B' : '#8A8F98')
        .margin({ top: 8 })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(this.isDark ? '#121417' : '#F5F3EE')
  }

  @Builder
  OfflineRestingCard() {
    Column() {
      Column() {
        Text('● 主机休息或网络暂未连通')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.isDark ? '#D1A27A' : '#B07A4F')
          .backgroundColor(this.isDark ? '#2B221A' : '#F6EADF')
          .padding({ left: 13, right: 13, top: 6, bottom: 6 })
          .borderRadius(99)
          .margin({ bottom: 14 })

        Text('Qyi')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.isDark ? '#E4E6EA' : '#2B2D31')

        Text('HarmonyOS NEXT 原生守护 · Core v0.6.1')
          .fontSize(12)
          .fontColor(this.isDark ? '#8B919B' : '#8A8F98')
          .margin({ top: 5, bottom: 18 })

        Column({ space: 8 }) {
          Row() {
            Text('开放时段').fontSize(12).fontColor(this.isDark ? '#8B919B' : '#8A8F98')
            Blank()
            Text(this.cachedHours).fontSize(12).fontWeight(FontWeight.Medium)
              .fontColor(this.isDark ? '#E4E6EA' : '#2B2D31')
          }.width('100%')

          Row() {
            Text('当前客户端').fontSize(12).fontColor(this.isDark ? '#8B919B' : '#8A8F98')
            Blank()
            Text(this.cachedUiVersion ? `v${APP_VERSION_NAME} · UI ${this.cachedUiVersion}` : `v${APP_VERSION_NAME}`)
              .fontSize(12).fontWeight(FontWeight.Medium)
              .fontColor(this.isDark ? '#E4E6EA' : '#2B2D31')
          }.width('100%')

          Divider().color(this.isDark ? '#2A2E35' : '#E8E4DB').margin({ top: 4, bottom: 4 })

          Text(this.cachedNotice)
            .fontSize(12.5)
            .lineHeight(20)
            .fontColor(this.isDark ? '#8B919B' : '#6E737B')
            .width('100%')
        }
        .width('100%')
        .padding(15)
        .borderRadius(16)
        .backgroundColor(this.isDark ? '#121417' : '#F5F3EE')
        .border({ width: 1, color: this.isDark ? '#2A2E35' : '#E8E4DB' })
        .margin({ bottom: 18 })

        Button('重新检测主机连接')
          .width('100%')
          .height(44)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
          .backgroundColor(this.isDark ? '#82B5AC' : '#5B8C85')
          .borderRadius(14)
          .onClick(() => this.reconnectNow())

        Text('Never hardcoded. Always becoming.\n—— Qyi by Untitled-company')
          .fontSize(11)
          .lineHeight(18)
          .textAlign(TextAlign.Center)
          .fontColor(this.isDark ? '#666C76' : '#9CA1AA')
          .margin({ top: 16 })
      }
      .width('100%')
      .constraintSize({ maxWidth: 390 })
      .padding({ left: 22, right: 22, top: 26, bottom: 24 })
      .borderRadius(24)
      .backgroundColor(this.isDark ? '#1B1E23' : '#FFFFFF')
      .border({ width: 1, color: this.isDark ? '#2A2E35' : '#E8E4DB' })
    }
    .width('100%')
    .height('100%')
    .padding(20)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(this.isDark ? '#121417' : '#F5F3EE')
  }

  build() {
    Stack() {
      if (this.viewState === 'web') {
        Web({ src: this.currentUrl, controller: this.controller })
          .width('100%')
          .height('100%')
          .backgroundColor(this.isDark ? '#121417' : '#F5F3EE')
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .databaseAccess(true)
          .fileAccess(false)
          .mixedMode(MixedMode.None)
          .textZoomRatio(100)
          .verticalScrollBarAccess(false)
          .horizontalScrollBarAccess(false)
          .javaScriptProxy({
            object: this.jsBridge,
            name: 'QyiApp',
            methodList: [
              'getVersionName',
              'getVersionCode',
              'getUiRev',
              'getUiVersion',
              'getRemoteConfig',
              'syncTheme',
              'checkUpdate',
              'retryConnect'
            ],
            controller: this.controller
          })
          .onControllerAttached(() => {
            this.webMounted = true;
            if (this.shouldClearWebCache) {
              this.shouldClearWebCache = false;
              try {
                this.controller.removeCache(true);
              } catch (_) {
              }
            }
          })
          .onPageBegin((event) => {
            if (event && event.url) {
              this.trustedOrigin = this.checkTrustedUrl(event.url);
            }
          })
          .onPageEnd((event) => {
            try {
              webview.WebCookieManager.saveCookieAsync();
              const endUrl = String(event?.url ?? '');
              if (this.shouldClearHistoryOnEnd && endUrl && !endUrl.startsWith('about:blank')) {
                this.shouldClearHistoryOnEnd = false;
                this.controller.clearHistory();
              }
            } catch (_) {
            }
          })
          .onErrorReceive((event) => {
            if (event && event.request && event.request.isMainFrame()) {
              this.viewState = 'offline';
            }
          })
          .onShowFileSelector((event) => {
            if (!event) {
              return false;
            }
            const docPicker = new picker.DocumentViewPicker();
            const opts = new picker.DocumentSelectOptions();
            opts.maxSelectNumber = 1;
            opts.fileSuffixFilters = ['.md', '.txt'];
            docPicker.select(opts).then((uris: Array<string>) => {
              event.result.handleFileList(uris || []);
            }).catch(() => {
              event.result.handleFileList([]);
            });
            return true;
          })
      } else if (this.viewState === 'offline') {
        this.OfflineRestingCard()
      } else {
        this.SplashView()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.isDark ? '#121417' : '#F5F3EE')
  }
}
