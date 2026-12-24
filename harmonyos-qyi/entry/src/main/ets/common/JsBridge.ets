/*
 * JS 桥：向网页暴露 QyiApp 对象（与 Android 原版 addJavascriptInterface("QyiApp") 同名同方法）
 *
 * 安全：只有在「受信任来源」页面中，桥方法才会真正执行，
 * 与原版 currentWebOriginTrusted 的判定完全一致。
 *
 * 实现说明：ArkWeb 的 javaScriptProxy 通过反射查找对象自身属性上的方法，
 * 因此这里使用「箭头函数字段」而非原型方法，确保可被反射取到。
 */
import { currentVersionCode, currentVersionName } from './AppInfo';

export class QyiJsBridge {
  checkUpdate: () => void = () => {
  };
  getRemoteConfig: () => string = () => '{}';
  getUiRev: () => number = () => 0;
  getUiVersion: () => string = () => '';
  getVersionCode: () => number = () => 0;
  getVersionName: () => string = () => '';
  retryConnect: () => void = () => {
  };
  syncTheme: (dark: boolean) => void = () => {
  };

  private trusted: () => boolean = () => false;
  private onCheck: () => void = () => {
  };
  private onRetry: () => void = () => {
  };
  private onTheme: (dark: boolean) => void = () => {
  };
  private remoteConfig: () => string = () => '{}';
  private uiRev: () => number = () => 0;
  private uiVersion: () => string = () => '';

  configure(trusted: () => boolean,
            onCheck: () => void,
            onRetry: () => void,
            onTheme: (dark: boolean) => void,
            remoteConfig: () => string,
            uiRev: () => number,
            uiVersion: () => string): void {
    this.trusted = trusted;
    this.onCheck = onCheck;
    this.onRetry = onRetry;
    this.onTheme = onTheme;
    this.remoteConfig = remoteConfig;
    this.uiRev = uiRev;
    this.uiVersion = uiVersion;

    this.checkUpdate = () => {
      if (this.trusted()) {
        this.onCheck();
      }
    };
    this.getRemoteConfig = () => {
      if (!this.trusted()) {
        return '{}';
      }
      return this.remoteConfig();
    };
    this.getUiRev = () => {
      if (!this.trusted()) {
        return 0;
      }
      return this.uiRev();
    };
    this.getUiVersion = () => {
      if (!this.trusted()) {
        return '';
      }
      return this.uiVersion();
    };
    this.getVersionCode = () => {
      if (!this.trusted()) {
        return 0;
      }
      return currentVersionCode();
    };
    this.getVersionName = () => {
      if (!this.trusted()) {
        return '';
      }
      return currentVersionName();
    };
    this.retryConnect = () => {
      if (this.trusted()) {
        this.onRetry();
      }
    };
    this.syncTheme = (dark: boolean) => {
      if (this.trusted()) {
        this.onTheme(dark);
      }
    };
  }
}
