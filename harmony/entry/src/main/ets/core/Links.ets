// Allow only the operator's fixed entry point and an explicit business handoff.
export const BASE: string = 'https://wx.99cda.com/cda-wx/';
export const AREA: string = 'latitudeAndLongitude=116.322%2C39.958&offSet=0&pageSize=150&distance=2000';
const PAGE: string = 'pages/startCharging/startCharging';
export function ownEntry(value: string): string {
  const address = value.trim().replace(/^http:\/\//, 'https://').replace(/#(wechat_redirect)?$/, '');
  if (!/^https:\/\/wx\.99cda\.com\/cda-wx\/deviceStorePage\.do\?openId=[A-Za-z0-9_-]{12,80}$/.test(address)) {
    throw new Error('invalid entry');
  }
  return address;
}
export function validRobot(hook: string): boolean {
  return /^https:\/\/open\.feishu\.cn\/open-apis\/bot\/v2\/hook\/[A-Za-z0-9_-]{16,120}$/.test(hook);
}
export function business(value: string): string {
  if (typeof value !== 'string' || !/^weixin:\/\/dl\/business\/\?t=[A-Za-z0-9_-]{5,160}$/.test(value)) {
    throw new Error('unexpected launch URL');
  }
  return value;
}
function property(html: string, key: string): string {
  const match = new RegExp('\\b' + key + '\\s*[:=]\\s*[\\x22\\x27]([^\\x22\\x27\\r\\n]+)[\\x22\\x27]').exec(html);
  if (!match) throw new Error('missing launch parameter');
  return match[1];
}
export function launchForm(html: string, gid: string, owner: string): string {
  const path = property(html, 'path').split('?')[0];
  const env = property(html, 'envVersion');
  const query = property(html, 'query');
  if (path !== PAGE || (env !== 'trial' && env !== 'release') ||
    !html.includes('generateScheme.do') || query.length > 2048) throw new Error('launch page');
  let matches = 0;
  let users = 0;
  for (const part of query.split('&')) {
    const at = part.indexOf('=');
    if (at < 0) continue;
    const key = decodeURIComponent(part.substring(0, at));
    const value = decodeURIComponent(part.substring(at + 1));
    if (key === 'GID') {
      if (value !== gid) throw new Error('different device');
      matches++;
    } else if (key === 'wechatNo') {
      if (value !== owner) throw new Error('different account');
      users++;
    }
  }
  if (matches !== 1 || users !== 1) throw new Error('ambiguous launch');
  return 'path=' + encodeURIComponent(PAGE) + '&query=' + encodeURIComponent(query) + '&envVersion=release';
}
