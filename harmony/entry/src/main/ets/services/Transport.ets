import { rcp } from '@kit.RemoteCommunicationKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { buffer } from '@kit.ArkTS';
import { numberValue, parseFeed, Snapshot, Station } from '../core/Campus';
import { AREA, BASE, business, launchForm, ownEntry, validRobot } from '../core/Links';
import { bytes, readPrivate, Robot, ROBOT, WECHAT } from './PrivateSettings';

interface Previous {
  gid: string;
  device_name: string;
}
interface Result {
  code: string | number;
  StatusCode: string | number;
  data: string;
}
interface MessageBody {
  text: string;
}
interface Payload {
  msg_type: string;
  content: MessageBody;
  timestamp?: string;
  sign?: string;
}
function digest(value: string): string {
  try {
    const md = cryptoFramework.createMd('SHA256');
    md.updateSync({ data: bytes(value) });
    return buffer.from(md.digestSync().data).toString('hex');
  } catch (error) {
    throw new Error('identity digest');
  }
}

// A fresh, in-memory scope per scan, tap or push. No redirects or shared account cookies.
class Session {
  private client: rcp.Session = rcp.createSession({
    requestConfiguration: {
      transfer: { autoRedirect: false, timeout: { connectMs: 9000, transferMs: 12000 } }
    }
  });
  private cookies: rcp.RequestCookies = {};

  async request(address: string, body: string = '', robot: boolean = false): Promise<string> {
    if (robot ? !validRobot(address) : !address.startsWith(BASE)) throw new Error('destination');
    const headers: rcp.RequestHeaders = { 'Cache-Control': 'no-cache' };
    if (body !== '') {
      headers['Content-Type'] = (robot ? 'application/json' : 'application/x-www-form-urlencoded') + '; charset=UTF-8';
      if (address === BASE + 'getNearDevice.do') headers['Referer'] = BASE + 'siteList.html';
      else if (!robot) headers['X-Requested-With'] = 'XMLHttpRequest';
    }
    try {
      const req = new rcp.Request(address, body ? 'POST' : 'GET', headers, body ? body : undefined,
        robot ? undefined : this.cookies);
      const resp = await this.client.fetch(req);
      if (resp.statusCode !== 200) throw new Error('response');
      if (!robot && resp.cookies) {
        for (const c of resp.cookies) {
          const value = c.value;
          if (typeof value === 'string' && typeof c.name === 'string' &&
            /^[a-zA-Z0-9_-]{1,64}$/.test(c.name) && !/[\r\n;]/.test(value) &&
            c.name !== '__proto__' && c.name !== 'constructor' && c.name !== 'prototype') {
            this.cookies[c.name] = value;
          }
        }
      }
      const content = resp.toString();
      if (content === null || content.length > 524288) throw new Error('response size');
      return content;
    } catch (error) {
      throw new Error('request failed');
    }
  }
  close(): void {
    this.client.close();
  }
}
export async function nearby(sites: Station[]): Promise<Snapshot> {
  const client = new Session();
  try {
    const raw = await client.request(BASE + 'getNearDevice.do', AREA);
    return parseFeed(raw, sites, digest, Date.now());
  } finally {
    client.close();
  }
}

// Called only by the station button. Nothing here selects an outlet or starts an order.
export async function launch(site: Station): Promise<string> {
  const address = ownEntry(await readPrivate(WECHAT));
  const owner = address.split('openId=')[1];
  const client = new Session();
  try {
    await client.request(address);
    const previous = JSON.parse(await client.request(BASE + 'lastDeviceList.do')) as Previous[];
    let gid = '';
    if (Array.isArray(previous)) {
      for (const item of previous) {
        if (item && item.device_name === site.full && typeof item.gid === 'string' &&
          /^[A-Za-z0-9_-]{1,128}$/.test(item.gid) && digest(item.gid) === site.hash) {
          gid = item.gid;
          break;
        }
      }
    }
    if (!gid && site.source !== 'mini') gid = (await nearby([site])).gids.get(site.id) ?? '';
    if (!gid || digest(gid) !== site.hash) throw new Error('no identity match');
    const page = await client.request(BASE + 'chargingBike.do?GID=' + encodeURIComponent(gid));
    const response = await client.request(BASE + 'generateScheme.do', launchForm(page, gid, owner));
    const result = JSON.parse(response) as Result;
    if (numberValue(result.code) !== 0) throw new Error('launch rejected');
    return business(result.data);
  } finally {
    client.close();
  }
}

export async function sendRobot(text: string): Promise<void> {
  const robot = JSON.parse(await readPrivate(ROBOT)) as Robot;
  if (!validRobot(robot.hook)) throw new Error('invalid hook');
  const payload: Payload = { msg_type: 'text', content: { text: text } };
  if (robot.secret.length > 0) {
    try {
      const stamp = String(Math.floor(Date.now() / 1000));
      const key = cryptoFramework.createSymKeyGenerator('HMAC').convertKeySync({ data: bytes(stamp + '\n' + robot.secret) });
      const mac = cryptoFramework.createMac('SHA256');
      mac.initSync(key);
      payload.timestamp = stamp;
      payload.sign = buffer.from(mac.doFinalSync().data).toString('base64');
    } catch (error) {
      throw new Error('robot signature');
    }
  }
  const client = new Session();
  try {
    const response = await client.request(robot.hook, JSON.stringify(payload), true);
    const result = JSON.parse(response) as Result;
    if (numberValue(result.code ?? result.StatusCode) !== 0) throw new Error('delivery failed');
  } finally {
    client.close();
  }
}
