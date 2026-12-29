/*
 * 状态接口：GET {HUB}/status.json?t=<ts>
 * 语义与 Android 原版一致：仅允许 HTTPS、手动跟随重定向（最多 6 跳）
 */
import http from '@ohos.net.http';
import { currentVersionCore } from './AppInfo';
import { HUB_BASE_URL, STATUS_PATH, BOOTSTRAP_PATH, joinUrl } from './Config';

export interface StatusJson {
  is_open?: boolean;
  version_code?: number;
  latest_version?: string;
  apk_url?: string;
  notice?: string;
  apk_sha256?: string;
  ui_rev?: number;
  ui_version?: string;
  chat_url?: string;
  open_hours?: string;
  config?: Object;
}

export class StatusPayload {
  isOpen: boolean = false;
  versionCode: number = 0;
  latestVersion: string = '';
  apkUrl: string = '';
  notice: string = '';
  apkSha256: string = '';
  uiRev: number = 0;
  uiVersion: string = '';
  chatUrl: string = '';
  openHours: string = '';
  configJson: string = '{}';
}

export class HttpResult {
  code: number = 0;
  body: string = '';
  location: string = '';
}

/** 跟随重定向的 HTTPS GET（对齐原版 openHttpsWithRedirects） */
export async function httpsGet(url: string, timeoutMs: number, maxRedirects: number): Promise<HttpResult> {
  let current: string = url;
  for (let hop = 0; hop <= maxRedirects; hop++) {
    if (!current.toLowerCase().startsWith('https://')) {
      throw new Error('拒绝非 HTTPS 明文连接: ' + current);
    }
    const client: http.HttpRequest = http.createHttp();
    try {
      const resp: http.HttpResponse = await client.request(current, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: timeoutMs,
        readTimeout: timeoutMs,
        usingCache: false,
        header: {
          'User-Agent': 'QyiHarmony/' + currentVersionCore(),
          'Accept': '*/*'
        }
      });
      const result: HttpResult = new HttpResult();
      result.code = resp.responseCode;
      result.body = typeof resp.result === 'string' ? resp.result : '';
      const locLower: string = resp.header['location'];
      const locUpper: string = resp.header['Location'];
      if (typeof locLower === 'string' && locLower.length > 0) {
        result.location = locLower;
      } else if (typeof locUpper === 'string') {
        result.location = locUpper;
      } else {
        result.location = '';
      }
      if (result.code === 301 || result.code === 302 || result.code === 303 || result.code === 307 || result.code === 308) {
        if (result.location.length === 0) {
          throw new Error('重定向地址为空');
        }
        current = resolveLocation(current, result.location);
        continue;
      }
      return result;
    } finally {
      client.destroy();
    }
  }
  throw new Error('重定向次数过多');
}

function resolveLocation(base: string, location: string): string {
  const lower: string = location.toLowerCase();
  if (lower.startsWith('http://') || lower.startsWith('https://')) {
    return location;
  }
  const schemeIdx: number = base.indexOf('://');
  const scheme: string = schemeIdx >= 0 ? base.substring(0, schemeIdx) : 'https';
  if (location.startsWith('//')) {
    return scheme + ':' + location;
  }
  const hostEnd: number = base.indexOf('/', schemeIdx + 3);
  const qIdx: number = base.indexOf('?', schemeIdx + 3);
  const hIdx: number = base.indexOf('#', schemeIdx + 3);
  let originEnd: number = base.length;
  if (hostEnd >= 0 && hostEnd < originEnd) {
    originEnd = hostEnd;
  }
  if (qIdx >= 0 && qIdx < originEnd) {
    originEnd = qIdx;
  }
  if (hIdx >= 0 && hIdx < originEnd) {
    originEnd = hIdx;
  }
  const origin: string = base.substring(0, originEnd);
  if (location.startsWith('/')) {
    return origin + location;
  }
  if (location.startsWith('#')) {
    const baseNoHash: string = base.substring(0, hIdx >= 0 ? hIdx : base.length);
    return baseNoHash + location;
  }
  if (location.startsWith('?')) {
    let baseNoHash: string = base.substring(0, hIdx >= 0 ? hIdx : base.length);
    const q: number = baseNoHash.indexOf('?');
    if (q >= 0) {
      baseNoHash = baseNoHash.substring(0, q);
    }
    return baseNoHash + location;
  }
  if (hostEnd < 0) {
    // base 没有路径（如 https://host），相对地址直接从根开始
    return origin + '/' + location;
  }
  let pathAndQuery: string = base;
  const hash: number = pathAndQuery.indexOf('#');
  if (hash >= 0) {
    pathAndQuery = pathAndQuery.substring(0, hash);
  }
  const slash: number = pathAndQuery.lastIndexOf('/');
  const dir: string = slash >= 0 ? pathAndQuery.substring(0, slash + 1) : origin + '/';
  return dir + location;
}

export function statusUrl(): string {
  return joinUrl(HUB_BASE_URL, STATUS_PATH) + '?t=' + Date.now().toString();
}

export function parseStatus(body: string): StatusPayload {
  const payload: StatusPayload = new StatusPayload();
  const json: StatusJson = JSON.parse(body) as StatusJson;
  payload.isOpen = json.is_open === true;
  payload.versionCode = typeof json.version_code === 'number' ? json.version_code : 0;
  payload.latestVersion = typeof json.latest_version === 'string' ? json.latest_version : '';
  payload.apkUrl = typeof json.apk_url === 'string' ? json.apk_url : '';
  payload.notice = typeof json.notice === 'string' ? json.notice : '';
  payload.apkSha256 = typeof json.apk_sha256 === 'string' ? json.apk_sha256 : '';
  payload.uiRev = typeof json.ui_rev === 'number' ? json.ui_rev : 0;
  payload.uiVersion = typeof json.ui_version === 'string' ? json.ui_version : '';
  payload.chatUrl = typeof json.chat_url === 'string' ? json.chat_url : '';
  payload.openHours = typeof json.open_hours === 'string' ? json.open_hours : '';
  if (json.config !== undefined && json.config !== null) {
    payload.configJson = JSON.stringify(json.config);
  }
  return payload;
}

/** 拉取状态；失败抛出异常（由调用方降级到离线兜底页） */
export async function fetchStatus(timeoutMs: number): Promise<StatusPayload> {
  const resp: HttpResult = await httpsGet(statusUrl(), timeoutMs, 6);
  if (resp.code !== 200) {
    throw new Error('状态接口返回 ' + resp.code.toString());
  }
  return parseStatus(resp.body);
}

/** 原版 isChatUrlAlive：探测聊天服务是否可用 */
export async function isChatUrlAlive(chatUrl: string): Promise<boolean> {
  try {
    const resp: HttpResult = await httpsGet(joinUrl(chatUrl, BOOTSTRAP_PATH), 3500, 4);
    return resp.code >= 200 && resp.code < 400;
  } catch (err) {
    return false;
  }
}
