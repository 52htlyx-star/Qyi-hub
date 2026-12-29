/*
 * 主题色板 —— 与 Android 原版 ThemePalette 一一对应
 */
import { HARMONY_PORT_NOTICE } from './Config';
import { currentVersionName } from './AppInfo';

export class ThemePalette {
  bg: string = '#F5F3EE';
  surf: string = '#FFFFFF';
  ink: string = '#2B2D31';
  muted: string = '#8A8F98';
  line: string = '#E8E4DB';
  accent: string = '#5B8C85';
  warm: string = '#B07A4F';
}

export function palette(dark: boolean): ThemePalette {
  const p: ThemePalette = new ThemePalette();
  if (dark) {
    p.bg = '#121417';
    p.surf = '#1B1E23';
    p.ink = '#E4E6EA';
    p.muted = '#8B919B';
    p.line = '#2A2E35';
    p.accent = '#82B5AC';
    p.warm = '#D1A27A';
  }
  return p;
}

/** 原版「唤醒」启动页 HTML（loadDataWithBaseURL 等价物） */
export function splashHtml(dark: boolean): string {
  const p: ThemePalette = palette(dark);
  return '\n' +
    '<!DOCTYPE html>\n' +
    '<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">\n' +
    '<style>\n' +
    '  html,body{margin:0;height:100%;background:' + p.bg + ';color:' + p.ink + ';display:flex;align-items:center;justify-content:center;\n' +
    '    font-family:"PingFang SC","Noto Sans SC",system-ui,sans-serif;user-select:none}\n' +
    '  .wrap{text-align:center;animation:fade .32s ease}\n' +
    '  .dot{width:13px;height:13px;border-radius:50%;background:' + p.accent + ';margin:0 auto 18px;\n' +
    '    animation:pulse 2.2s ease-in-out infinite}\n' +
    '  .t{font-size:20px;font-weight:600;letter-spacing:1.2px}\n' +
    '  .s{font-size:12px;color:' + p.muted + ';margin-top:8px;letter-spacing:.4px}\n' +
    '  @keyframes pulse{0%,100%{transform:scale(1);opacity:.72}50%{transform:scale(1.38);opacity:1}}\n' +
    '  @keyframes fade{from{opacity:0;transform:translateY(5px)}to{opacity:1;transform:none}}\n' +
    '</style></head><body>\n' +
    '  <div class="wrap"><div class="dot"></div><div class="t">Qyi</div><div class="s">正在唤醒连接…</div></div>\n' +
    '</body></html>\n';
}

/** 原版离线兜底页 HTML（卡片 / 开放时段 / 当前客户端 / 最近公告 / 重连按钮） */
export function offlineHtml(dark: boolean, notice: string, openHours: string, uiVersion: string): string {
  const p: ThemePalette = palette(dark);
  const hours: string = openHours.length > 0 ? escapeHtml(openHours) : '不定期开放';
  const rawNotice: string = notice.length > 0 ? notice : '网络暂时未连通，或主机正在安静休息中。';
  const safeNotice: string = escapeHtml(rawNotice).split('\n').join('<br>');
  const versionLabel: string = uiVersion.length > 0
    ? 'v' + escapeHtml(currentVersionName()) + ' · UI ' + escapeHtml(uiVersion)
    : 'v' + escapeHtml(currentVersionName());
  return '\n' +
    '<!DOCTYPE html>\n' +
    '<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">\n' +
    '<style>\n' +
    '  *{box-sizing:border-box;-webkit-tap-highlight-color:transparent}\n' +
    '  html,body{margin:0;min-height:100%;background:' + p.bg + ';color:' + p.ink + ';display:flex;align-items:center;justify-content:center;\n' +
    '    padding:20px;font-family:"PingFang SC","Noto Sans SC",system-ui,sans-serif;user-select:none}\n' +
    '  .card{width:100%;max-width:390px;background:' + p.surf + ';border:1px solid ' + p.line + ';border-radius:24px;padding:26px 22px;\n' +
    '    box-shadow:0 8px 30px rgba(0,0,0,.08);text-align:center;animation:rise .28s ease}\n' +
    '  .pill{display:inline-flex;align-items:center;gap:6px;padding:5px 13px;border-radius:999px;font-size:12px;font-weight:600;\n' +
    '    color:' + p.warm + ';background:rgba(176,122,79,.12);margin-bottom:14px}\n' +
    '  .dot{width:7px;height:7px;border-radius:50%;background:' + p.warm + '}\n' +
    '  h2{margin:0;font-size:21px;font-weight:600;letter-spacing:.5px}\n' +
    '  .sub{font-size:12px;color:' + p.muted + ';margin-top:5px}\n' +
    '  .box{margin:18px 0;padding:14px 15px;border-radius:16px;background:' + p.bg + ';border:1px solid ' + p.line + ';text-align:left;font-size:12.5px;line-height:1.75;color:' + p.muted + '}\n' +
    '  .row{display:flex;justify-content:space-between;margin-bottom:6px;font-size:12px}\n' +
    '  .row b{color:' + p.ink + ';font-weight:500}\n' +
    '  .btn{width:100%;padding:12px;border:none;border-radius:14px;background:' + p.accent + ';color:#fff;font-size:14px;font-weight:600;cursor:pointer}\n' +
    '  .btn:active{transform:scale(.97);opacity:.9}\n' +
    '  .foot{margin-top:14px;font-size:11px;color:' + p.muted + ';line-height:1.7}\n' +
    '  .port{margin-top:10px;padding-top:10px;border-top:1px dashed ' + p.line + ';font-size:11px;line-height:1.7;color:' + p.warm + ';text-align:left}\n' +
    '  @keyframes rise{from{opacity:0;transform:translateY(8px)}to{opacity:1;transform:none}}\n' +
    '</style></head><body>\n' +
    '  <div class="card">\n' +
    '    <div class="pill"><span class="dot"></span>主机休息或网络未连通</div>\n' +
    '    <h2>Qyi</h2>\n' +
    '    <div class="sub">安静守候 · 随时重连</div>\n' +
    '    <div class="box">\n' +
    '      <div class="row"><span>开放时段</span><b>' + hours + '</b></div>\n' +
    '      <div class="row"><span>当前客户端</span><b>' + versionLabel + '</b></div>\n' +
    '      <div style="margin-top:8px;padding-top:8px;border-top:1px dashed ' + p.line + '">' + safeNotice + '</div>\n' +
    '    </div>\n' +
    '    <button class="btn" onclick="window.QyiApp && window.QyiApp.retryConnect()">重新检测主机连接</button>\n' +
    '    <div class="foot"><em>Never hardcoded. Always becoming.</em><br>—— Qyi by Untitled-company</div>\n' +
    '    <div class="port">' + escapeHtml(HARMONY_PORT_NOTICE) + '</div>\n' +
    '  </div>\n' +
    '</body></html>\n';
}

function escapeHtml(text: string): string {
  let out: string = '';
  for (let i = 0; i < text.length; i++) {
    const ch: string = text.charAt(i);
    if (ch === '&') {
      out += '&amp;';
    } else if (ch === '<') {
      out += '&lt;';
    } else if (ch === '>') {
      out += '&gt;';
    } else if (ch === '"') {
      out += '&quot;';
    } else if (ch === '\'') {
      out += '&#39;';
    } else {
      out += ch;
    }
  }
  return out;
}
