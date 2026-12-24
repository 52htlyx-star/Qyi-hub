/*
 * 更新器
 *
 * 判定规则（与需求一致）：
 *   · 最新版本与当前版本的「前两位数」(major.minor) 相同 -> 普通小更新
 *       （后一位补丁号或「_平假名」后缀变化都归入此类）：不主动提醒，
 *       但手动检查时如实告知「是否存在可用更新」。
 *   · 「前两位数」变大 -> 适配更新：主动弹窗提醒一次。
 *   · 手动检查（JS 桥 checkUpdate）始终显示版本是否一致、是否存在可用更新。
 *
 * 平台说明：本端是非官方 HarmonyOS 移植版，不能用 Android APK 更新。
 * 更新地址优先取 status.json 的 config.harmony_url / hap_url，
 * 其次取 Config.HARMONY_UPDATE_URL；都没有时只提示，不误导下载 APK。
 */
import Want from '@ohos.app.ability.Want';
import common from '@ohos.app.ability.common';
import { UIContext } from '@kit.ArkUI';
import { StatusPayload } from './StatusService';
import { Store } from './Store';
import { currentVersionCode, currentVersionName } from './AppInfo';
import {
  VersionInfo, PREFS_HOT,
  HARMONY_UPDATE_URL, HARMONY_PORT_NOTICE,
  isAdaptiveUpdate, hasAnyUpdate, parseVersion, isTrustedUpdateUri
} from './Config';

const KEY_REMINDED_VERSION: string = 'reminded_ver';

interface HarmonyConfigJson {
  harmony_url?: string;
  harmony_update_url?: string;
  hap_url?: string;
}

export class Updater {
  /** 启动/后台轮询时调用：只有「适配更新」才主动提醒，且同一版本只提醒一次 */
  static async maybeProactive(ui: UIContext, context: common.UIAbilityContext,
                             status: StatusPayload): Promise<void> {
    if (status.latestVersion.length === 0) {
      return;
    }
    const current: VersionInfo = parseVersion(currentVersionName());
    const latest: VersionInfo = parseVersion(status.latestVersion);
    if (!isAdaptiveUpdate(current, latest)) {
      // 普通小更新 / 无更新：静默，不打扰用户
      return;
    }
    const reminded: string = await Store.getString(context, PREFS_HOT, KEY_REMINDED_VERSION, '');
    if (reminded === latest.raw) {
      return;
    }
    await Store.putString(context, PREFS_HOT, KEY_REMINDED_VERSION, latest.raw);
    await Updater.showUpdateDialog(ui, context, status, latest.raw);
  }

  /** 手动检查：始终如实展示版本一致性与可用更新 */
  static async checkManually(ui: UIContext, context: common.UIAbilityContext,
                             status: StatusPayload): Promise<void> {
    const currentName: string = currentVersionName();
    const current: VersionInfo = parseVersion(currentName);
    if (status.latestVersion.length === 0) {
      Updater.toast(ui, '当前已是最新客户端 v' + currentName);
      return;
    }
    const latest: VersionInfo = parseVersion(status.latestVersion);
    if (!hasAnyUpdate(current, latest)) {
      Updater.toast(ui, '当前已是最新客户端 v' + currentName + '（服务端最新 v' + latest.raw + '）');
      return;
    }
    if (!isAdaptiveUpdate(current, latest)) {
      // 普通小更新：如实告知存在可用更新，但不弹强提醒窗
      Updater.toast(ui, '当前客户端 v' + currentName + '，存在可用更新 v' + latest.raw + '（普通小更新）');
      return;
    }
    await Updater.showUpdateDialog(ui, context, status, latest.raw);
  }

  /** 手动检查时的网络异常提示 */
  static showNetworkError(ui: UIContext): void {
    Updater.toast(ui, '网络连接异常，无法检查更新');
  }

  private static toast(ui: UIContext, message: string): void {
    try {
      ui.getPromptAction().showToast({ message: message });
    } catch (err) {
      // 忽略提示失败
    }
  }

  /** 解析本端 HarmonyOS 更新地址（config 覆盖 > 代码常量），无有效地址返回空串 */
  private static harmonyUrl(status: StatusPayload): string {
    let candidate: string = '';
    if (status.configJson.length > 0) {
      try {
        const cfg = JSON.parse(status.configJson) as HarmonyConfigJson;
        if (typeof cfg.harmony_url === 'string' && cfg.harmony_url.length > 0) {
          candidate = cfg.harmony_url;
        } else if (typeof cfg.harmony_update_url === 'string' && cfg.harmony_update_url.length > 0) {
          candidate = cfg.harmony_update_url;
        } else if (typeof cfg.hap_url === 'string' && cfg.hap_url.length > 0) {
          candidate = cfg.hap_url;
        }
      } catch (err) {
        candidate = '';
      }
    }
    if (candidate.length > 0 && isTrustedUpdateUri(candidate.trim())) {
      return candidate.trim();
    }
    if (HARMONY_UPDATE_URL.length > 0 && isTrustedUpdateUri(HARMONY_UPDATE_URL.trim())) {
      return HARMONY_UPDATE_URL.trim();
    }
    return '';
  }

  private static async showUpdateDialog(ui: UIContext, context: common.UIAbilityContext,
                                       status: StatusPayload, latest: string): Promise<void> {
    const notice: string = status.notice.length > 0 ? status.notice : '已有新版 Qyi 客户端可供更新。';
    let message: string = notice + '\n\n当前客户端：v' + currentVersionName() + '\n最新客户端：v' + latest;
    const target: string = Updater.harmonyUrl(status);
    if (target.length === 0) {
      message += '\n\n' + HARMONY_PORT_NOTICE + '\n服务端 Android APK 与本端不兼容，请通过维护者提供的 HarmonyOS 安装包更新。';
    }
    const title: string = '发现 Qyi 客户端更新 v' + latest;
    try {
      if (target.length > 0) {
        const result = await ui.getPromptAction().showDialog({
          title: title,
          message: message,
          buttons: [
            { text: '前往下载', color: '#5B8C85' },
            { text: '稍后', color: '#8A8F98' }
          ]
        });
        if (result.index === 0) {
          await Updater.openUpdateUrl(ui, context, target);
        }
      } else {
        await ui.getPromptAction().showDialog({
          title: title,
          message: message,
          buttons: [
            { text: '知道了', color: '#5B8C85' }
          ]
        });
      }
    } catch (err) {
      // 用户取消或弹窗失败
    }
  }

  /**
   * 打开本端更新地址。
   * HarmonyOS 不允许应用静默安装自身，交给系统浏览器 / 应用市场处理。
   */
  private static async openUpdateUrl(ui: UIContext, context: common.UIAbilityContext,
                                     url: string): Promise<void> {
    if (url.length === 0 || !isTrustedUpdateUri(url)) {
      Updater.toast(ui, '更新地址不合法，已阻止打开');
      return;
    }
    try {
      const w: Want = new Want();
      w.action = 'ohos.want.action.viewData';
      w.entities = ['ohos.want.entity.browsable'];
      w.uri = url;
      await context.startAbility(w);
    } catch (err) {
      Updater.toast(ui, '无法打开更新链接');
    }
  }

  static currentVersionLabel(): string {
    return 'v' + currentVersionName() + ' (' + currentVersionCode().toString() + ')';
  }
}
