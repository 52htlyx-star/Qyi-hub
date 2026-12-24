/*
 * Qyi —— 全局常量与纯逻辑工具
 * 由 Android 原版 com.qyi.app 逆向还原并对标开源版（v1.1.6 / versionCode 12）
 */

export const HUB_BASE_URL: string = 'https://untitledcompany.studio';
export const LOCAL_BASE_URL: string = 'https://local.qyi.app';
export const STATUS_PATH: string = '/status.json';
export const BOOTSTRAP_PATH: string = '/api/bootstrap';

export const PREFS_HOT: string = 'qyi_hot_prefs';
export const PREFS_STATUS: string = 'qyi_status_prefs';

export const JS_BRIDGE_NAME: string = 'QyiApp';
export const NOTIFY_CHANNEL_ID: string = 'qyi_updates';

export const VERSION_CODE: number = 12;
export const VERSION_NAME: string = '1.1.6';

/** HarmonyOS 非官方移植版说明（与 Android APK 版本互不兼容） */
export const HARMONY_PORT_NOTICE: string =
  '本客户端为非官方 HarmonyOS 自维护移植版，与 Android APK 版本互不兼容；版本号与更新请以本端为准。';

/**
 * HarmonyOS 本端更新地址（HAP 下载页 / GitHub Releases 等）。
 * 为空表示暂未提供 HarmonyOS 安装包：更新只提示，不再错误地引导下载 APK。
 * 也可由 status.json 的 config.harmony_url / hap_url 覆盖。
 */
export const HARMONY_UPDATE_URL: string = '';

/** 版本号解析结果：形如 1.1.5-レイム */
export class VersionInfo {
  major: number = 0;
  minor: number = 0;
  patch: number = 0;
  suffix: string = '';
  raw: string = '';
}

/** 解析 "1.1.5-レイム" / "v1.2.0" / "1.2" */
export function parseVersion(raw: string): VersionInfo {
  const info: VersionInfo = new VersionInfo();
  info.raw = raw;
  let body: string = raw.trim();
  if (body.length === 0) {
    return info;
  }
  if (body.startsWith('v') || body.startsWith('V')) {
    body = body.substring(1);
  }
  const dash: number = body.indexOf('-');
  if (dash >= 0) {
    info.suffix = body.substring(dash + 1);
    body = body.substring(0, dash);
  } else {
    const underscore: number = body.indexOf('_');
    if (underscore >= 0) {
      info.suffix = body.substring(underscore + 1);
      body = body.substring(0, underscore);
    }
  }
  const parts: string[] = body.split('.');
  if (parts.length > 0) {
    info.major = toInt(parts[0]);
  }
  if (parts.length > 1) {
    info.minor = toInt(parts[1]);
  }
  if (parts.length > 2) {
    info.patch = toInt(parts[2]);
  }
  return info;
}

function toInt(text: string): number {
  if (text.length === 0) {
    return 0;
  }
  let digits: string = '';
  for (let i = 0; i < text.length; i++) {
    const ch: string = text.charAt(i);
    if (ch >= '0' && ch <= '9') {
      digits += ch;
    } else {
      break;
    }
  }
  if (digits.length === 0) {
    return 0;
  }
  return Number.parseInt(digits, 10);
}

/** latest 是否比 current 新（逐段数值比较，最后比较后缀） */
export function isNewer(current: VersionInfo, latest: VersionInfo): boolean {
  if (latest.raw.length === 0) {
    return false;
  }
  if (latest.major !== current.major) {
    return latest.major > current.major;
  }
  if (latest.minor !== current.minor) {
    return latest.minor > current.minor;
  }
  if (latest.patch !== current.patch) {
    return latest.patch > current.patch;
  }
  // 版本号三段完全一致：后缀（如 _平假名 / -レイム）不同视为新的小更新
  return latest.suffix.length > 0 && latest.suffix !== current.suffix;
}

/**
 * 更新判定：
 *  · 前两位（major.minor）相同  -> 普通小更新（末位补丁号 / _平假名后缀变化），不主动提醒
 *  · 前两位（major.minor）变大  -> 适配更新，主动提醒
 *  · 版本不高于当前（含降级）    -> 不算更新
 */
export function isAdaptiveUpdate(current: VersionInfo, latest: VersionInfo): boolean {
  if (!isNewer(current, latest)) {
    return false;
  }
  return latest.major > current.major || latest.minor > current.minor;
}

/** 是否存在任何可用更新（手动检查用：包含普通小更新） */
export function hasAnyUpdate(current: VersionInfo, latest: VersionInfo): boolean {
  return isNewer(current, latest);
}

export function joinUrl(base: string, path: string): string {
  let b: string = base;
  while (b.endsWith('/')) {
    b = b.substring(0, b.length - 1);
  }
  let p: string = path;
  if (!p.startsWith('/')) {
    p = '/' + p;
  }
  return b + p;
}

export function hostOf(url: string): string {
  const schemeIdx: number = url.indexOf('://');
  if (schemeIdx < 0) {
    return '';
  }
  let rest: string = url.substring(schemeIdx + 3);
  const slash: number = rest.indexOf('/');
  if (slash >= 0) {
    rest = rest.substring(0, slash);
  }
  const at: number = rest.lastIndexOf('@');
  if (at >= 0) {
    rest = rest.substring(at + 1);
  }
  const colon: number = rest.indexOf(':');
  if (colon >= 0) {
    rest = rest.substring(0, colon);
  }
  return rest.toLowerCase();
}

/** 原版 isTrustedWebOrigin：允许 JS 桥通信的站点 */
export function isTrustedWebOrigin(url: string): boolean {
  if (url.length === 0) {
    return false;
  }
  const normalized: string = stripTrailingSlash(url.trim());
  if (normalized === 'about:blank' || normalized === stripTrailingSlash(LOCAL_BASE_URL)
    || normalized.toLowerCase().startsWith('data:') || normalized.toLowerCase().startsWith('about:')) {
    return true;
  }
  if (!normalized.toLowerCase().startsWith('https://')) {
    return false;
  }
  const host: string = hostOf(normalized);
  return host === 'untitledcompany.studio' || host.endsWith('.untitledcompany.studio')
    || host === 'qyi-hub.pages.dev' || host === hostOf(LOCAL_BASE_URL);
}

function stripTrailingSlash(text: string): string {
  let value: string = text;
  while (value.length > 1 && value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  return value;
}

/** url 是否属于 base（避免 studio.evil.com 这类前缀误判） */
export function isUnderBase(url: string, base: string): boolean {
  const u: string = url.trim().toLowerCase();
  const b: string = stripTrailingSlash(base).toLowerCase();
  if (u === b) {
    return true;
  }
  if (!u.startsWith(b)) {
    return false;
  }
  const next: string = u.charAt(b.length);
  return next === '/' || next === '?' || next === '#';
}

/** 原版 isTrustedApkUri：允许下载安装包的主机白名单 */
export function isTrustedApkUri(url: string): boolean {
  if (!url.toLowerCase().startsWith('https://')) {
    return false;
  }
  const path: string = pathOf(url).toLowerCase();
  if (!path.endsWith('.apk')) {
    return false;
  }
  const host: string = hostOf(url);
  if (host === 'untitledcompany.studio' || host.endsWith('.untitledcompany.studio')) {
    return true;
  }
  if (host === 'qyi-hub.pages.dev') {
    return true;
  }
  if (host === 'github.com') {
    return path.startsWith('/52htlyx-star/qyi-hub/');
  }
  return host.endsWith('.githubusercontent.com');
}

/** 任意受信任的 HTTPS 更新地址（HAP / Releases 页面，不要求 .apk 后缀） */
export function isTrustedUpdateUri(url: string): boolean {
  if (!url.toLowerCase().startsWith('https://')) {
    return false;
  }
  const host: string = hostOf(url);
  return host === 'untitledcompany.studio' || host.endsWith('.untitledcompany.studio')
    || host === 'qyi-hub.pages.dev'
    || host === 'github.com' || host.endsWith('.githubusercontent.com')
    || host === 'gitee.com' || host.endsWith('.gitee.com')
    || host === 'appgallery.huawei.com' || host.endsWith('.appgallery.huawei.com');
}

function pathOf(url: string): string {
  const schemeIdx: number = url.indexOf('://');
  if (schemeIdx < 0) {
    return '';
  }
  const rest: string = url.substring(schemeIdx + 3);
  const slash: number = rest.indexOf('/');
  if (slash < 0) {
    return '/';
  }
  let path: string = rest.substring(slash);
  const query: number = path.indexOf('?');
  if (query >= 0) {
    path = path.substring(0, query);
  }
  const fragment: number = path.indexOf('#');
  if (fragment >= 0) {
    path = path.substring(0, fragment);
  }
  return path;
}
