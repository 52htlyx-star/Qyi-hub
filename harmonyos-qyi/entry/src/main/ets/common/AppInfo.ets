/*
 * 应用版本信息：优先读取 HAP 打包时的真实版本，避免与 app.json5 漂移。
 */
import bundleManager from '@ohos.bundle.bundleManager';
import { VERSION_CODE, VERSION_NAME } from './Config';

let cachedName: string = '';
let cachedCode: number = -1;

export function currentVersionName(): string {
  if (cachedName.length > 0) {
    return cachedName;
  }
  try {
    const info: bundleManager.BundleInfo =
      bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
    cachedName = info.versionName;
  } catch (err) {
    cachedName = VERSION_NAME;
  }
  if (cachedName.length === 0) {
    cachedName = VERSION_NAME;
  }
  return cachedName;
}

export function currentVersionCode(): number {
  if (cachedCode >= 0) {
    return cachedCode;
  }
  try {
    const info: bundleManager.BundleInfo =
      bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
    cachedCode = info.versionCode;
  } catch (err) {
    cachedCode = VERSION_CODE;
  }
  if (cachedCode < 0) {
    cachedCode = VERSION_CODE;
  }
  return cachedCode;
}

/** 纯数值版本（去掉 - / _ 后缀），用于 HTTP User-Agent 等 ASCII 场景 */
export function currentVersionCore(): string {
  const name: string = currentVersionName();
  const dash: number = name.indexOf('-');
  const underscore: number = name.indexOf('_');
  let cut: number = -1;
  if (dash > 0) {
    cut = dash;
  }
  if (underscore > 0 && (cut < 0 || underscore < cut)) {
    cut = underscore;
  }
  return cut > 0 ? name.substring(0, cut) : name;
}
