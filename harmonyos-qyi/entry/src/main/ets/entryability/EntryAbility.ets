import UIAbility from '@ohos.app.ability.UIAbility';
// 静态引入页面模块：使页面与 Ability 编译进同一 bundle，便于生成单一 modules.abc
import '../pages/Index';
import '../BuildProfile';
import window from '@ohos.window';
import hilog from '@ohos.hilog';
import webview from '@ohos.web.webview';
import { Configuration, ConfigurationConstant } from '@kit.AbilityKit';
import { KeyboardAvoidMode } from '@kit.ArkUI';

const DOMAIN: number = 0x0001;
const TAG: string = 'Qyi';
const DARK_KEY: string = 'qyi_is_dark';

export default class EntryAbility extends UIAbility {
  onCreate(): void {
    // 提前初始化 Web 内核，缩短首次页面加载耗时（对齐开源版 initializeWebEngine）
    try {
      webview.WebviewController.initializeWebEngine();
    } catch (err) {
      // 内核已在别处初始化时忽略
    }
    // 读取系统深浅色并写入 AppStorage，供页面首屏对齐系统主题（对齐 Android 创建时读 uiMode）
    AppStorage.setOrCreate<boolean>(DARK_KEY, this.isSystemDark());
    hilog.info(DOMAIN, TAG, 'Qyi EntryAbility onCreate');
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    // 系统深浅色切换时同步（Android 因未声明 uiMode configChanges 会重建 Activity）
    AppStorage.setOrCreate<boolean>(DARK_KEY, newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'loadContent failed: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, TAG, 'loadContent success');
      // 压缩模式：键盘弹起时压缩页面高度，聊天输入框不被遮挡（对齐 Android ADJUST_RESIZE）
      try {
        windowStage.getMainWindowSync().getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
      } catch (err) {
        // 设置失败时沿用默认避让
      }
      this.applyInitialBarTheme(windowStage);
    });
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'Qyi EntryAbility onDestroy');
  }

  private isSystemDark(): boolean {
    return this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
  }

  private applyInitialBarTheme(windowStage: window.WindowStage): void {
    try {
      const isDark: boolean = AppStorage.get<boolean>(DARK_KEY) ?? false;
      const bg: string = isDark ? '#121417' : '#F5F3EE';
      const fg: string = isDark ? '#E4E6EA' : '#2B2D31';
      const win: window.Window = windowStage.getMainWindowSync();
      win.setWindowBackgroundColor(bg);
      win.setWindowSystemBarProperties({
        statusBarColor: bg,
        navigationBarColor: bg,
        statusBarContentColor: fg,
        navigationBarContentColor: fg
      });
    } catch (err) {
      // 系统栏设置失败不影响主流程
    }
  }
}
