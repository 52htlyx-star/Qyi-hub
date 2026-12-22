import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { BusinessError } from '@kit.BasicServicesKit';

export default class EntryAbility extends UIAbility {
  onCreate(_want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    try {
      webview.WebviewController.initializeWebEngine();
    } catch (_) {
    }
    const isDark = this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppStorage.setOrCreate<boolean>('qyi_is_dark', isDark);
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    const isDark = newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppStorage.setOrCreate<boolean>('qyi_is_dark', isDark);
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err: BusinessError) => {
      if (err.code) {
        return;
      }
      try {
        const mainWin: window.Window = windowStage.getMainWindowSync();
        const isDark = AppStorage.get<boolean>('qyi_is_dark') ?? false;
        const bg = isDark ? '#121417' : '#F5F3EE';
        const fg = isDark ? '#E4E6EA' : '#2B2D31';
        mainWin.setWindowBackgroundColor(bg);
        mainWin.setWindowSystemBarProperties({
          statusBarColor: bg,
          navigationBarColor: bg,
          statusBarContentColor: fg,
          navigationBarContentColor: fg
        });
      } catch (_) {
      }
    });
  }
}
