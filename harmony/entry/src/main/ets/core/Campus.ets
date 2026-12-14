// Pure ArkTS. The same file runs in the offline checks without a live account.
export interface Station {
  id: string;
  name: string;
  full: string;
  hash: string;
  source: string;
  total: number;
}
export interface Reading {
  site: Station;
  free: number;
  total: number;
}
export interface Snapshot {
  time: number;
  rows: Reading[];
  // Ephemeral launch identifiers. Never write these to disk or notifications.
  gids: Map<string, string>;
}
interface Device {
  GID: string;
  operatorId: number | string;
  deviceStatus: string;
  deviceName: string;
  allChannel: number | string;
  freeChannel: number | string;
}
interface Feed {
  returnCode: number | string;
  deviceList: Device[];
}
export interface Ledger {
  day: string;
  delivered: string[];
}
export interface Total {
  checked: number;
  available: number;
  free: number;
}
export const OFFLINE: number = -1;
export const UNKNOWN: number = -2;
const campus: RegExp = /^(?:海淀区)?(?:(?:北京)?理工大学|理工(?=研究生))(?=.*(?:教学楼|食堂|学生公寓|学生宿舍|研究生|硕博公寓|[0-9]+号公寓|实验楼|实验室|主楼|求是楼|图书馆|体育馆|配电室|教学区|校内|学院|综合楼|科研楼|中心楼|体育场|创新楼|宿舍楼|校医院|新[0-9]+公寓|办公楼|大学生[0-9]+号公寓))(?!.*(?:家属|生活区|住宅|单元|教职工公寓|教工公寓|职工宿舍|职工公寓|物业|小区|校外|校门外|社区|居民|拆|烧|停用|脱机)).+$/;
export function allowed(name: string): boolean {
  return typeof name === 'string' && name.length <= 72 &&
    !/[\u0000-\u001f\u007f<>\/:\\@]/.test(name) && campus.test(name);
}
export function normalize(name: string): string {
  return name.toLowerCase().replace(/[\s·、，,#。?!！？-]/g, '')
    .replace(/海淀区|北京理工大学|理工大学|北理工/g, '')
    .replace(/十一/g, '11').replace(/一/g, '1').replace(/二/g, '2')
    .replace(/三/g, '3').replace(/四/g, '4').replace(/五教/g, '5教')
    .replace(/教学楼/g, '教').replace(/学生|宿舍楼|宿舍|公寓|车棚|号楼|号|区|机/g, '');
}
export function matches(site: Station, keyword: string): boolean {
  const key = normalize(keyword);
  return key.length === 0 || normalize(site.name).includes(key) || normalize(site.full).includes(key);
}
export function numberValue(value: number | string): number {
  if (typeof value === 'number' && Number.isInteger(value) && value >= 0) return value;
  if (typeof value === 'string' && /^[0-9]{1,9}$/.test(value)) return Number(value);
  return -1;
}
export function emptyRows(sites: Station[]): Reading[] {
  return sites.map((s: Station): Reading => {
    const r: Reading = { site: s, free: UNKNOWN, total: s.total };
    return r;
  });
}
export function parseFeed(raw: string, known: Station[], hash: (text: string) => string, now: number): Snapshot {
  if (raw.length > 524288) throw new Error('size');
  const data = JSON.parse(raw) as Feed;
  if (!data || numberValue(data.returnCode) !== 200 || !Array.isArray(data.deviceList) ||
    !data.deviceList.length || data.deviceList.length > 300) throw new Error('feed');
  const counts = new Map<string, number>();
  const names = new Map<string, number>();
  for (const d of data.deviceList) {
    if (!d || typeof d.GID !== 'string' || typeof d.deviceName !== 'string') continue;
    const full = d.deviceName.trim();
    counts.set(d.GID, (counts.get(d.GID) ?? 0) + 1);
    names.set(full, (names.get(full) ?? 0) + 1);
  }
  const rows = emptyRows(known);
  const gids = new Map<string, string>();
  for (const d of data.deviceList.slice(0, 150)) {
    if (!d || typeof d.GID !== 'string' || !/^[A-Za-z0-9_-]{1,128}$/.test(d.GID) ||
      counts.get(d.GID) !== 1 || typeof d.deviceName !== 'string' || numberValue(d.operatorId) !== 100664) continue;
    const full = d.deviceName.trim();
    if (!allowed(full) || names.get(full) !== 1) continue;
    const idHash = hash(d.GID);
    const index = known.findIndex((s: Station) => s.hash === idHash);
    if (index >= 0 && known[index].full !== full) continue;
    if (index < 0 && known.some((s: Station) => s.full === full)) continue;
    const count = numberValue(d.allChannel);
    let free = numberValue(d.freeChannel);
    if (d.deviceStatus === '离线') {
      free = OFFLINE;
    } else if (d.deviceStatus !== '在线' || count < 1 || count > 100 || free < 0 || free > count ||
      (index >= 0 && known[index].total > 0 && known[index].total !== count)) continue;
    const newSite: Station = {
      id: 'n' + idHash.substring(0, 20), name: full.replace(/^(海淀区)?(北京)?理工大学/, ''),
      full: full, hash: idHash, source: 'nearby', total: free === OFFLINE ? 0 : count
    };
    const site = index < 0 ? newSite : known[index];
    const row: Reading = { site: site, free: free, total: free === OFFLINE ? site.total : count };
    if (index < 0) rows.push(row);
    else rows[index] = row;
    gids.set(site.id, d.GID);
  }
  if (!gids.size) throw new Error('no campus data');
  const result: Snapshot = { rows: rows, time: now, gids: gids };
  return result;
}
export function fresh(time: number, now: number): boolean {
  return time > 0 && now >= time && now - time <= 120000;
}
export function totals(rows: Reading[]): Total {
  const t: Total = { checked: 0, available: 0, free: 0 };
  for (const r of rows) {
    if (r.free < 0) continue;
    t.checked++;
    if (r.free > 0) t.available++;
    t.free += r.free;
  }
  return t;
}
function beijing(time: number): string {
  return new Date(time + 28800000).toISOString();
}
export function clock(time: number): string {
  return beijing(time).substring(11, 16);
}
export function quiet(time: number): boolean {
  const hour = Number(beijing(time).substring(11, 13));
  return hour < 7 || hour >= 23;
}
export function plan(rows: Reading[], ledger: Ledger, now: number): Reading[] {
  if (quiet(now)) return [];
  const day = beijing(now).substring(0, 10);
  if (ledger.day !== day) {
    ledger.day = day;
    ledger.delivered = [];
  }
  // Missing or offline readings cannot establish that a previously free site was full.
  ledger.delivered = ledger.delivered.filter((id: string) =>
    rows.some((r: Reading) => r.site.id === id && r.free !== 0));
  return rows.filter((r: Reading) => r.free > 0 && !ledger.delivered.includes(r.site.id));
}
export function acknowledge(ledger: Ledger, hits: Reading[]): void {
  for (const r of hits) {
    if (!ledger.delivered.includes(r.site.id)) ledger.delivered.push(r.site.id);
  }
}
export function detail(rows: Reading[], limit: number): string {
  return rows.slice(0, limit).map((r: Reading) =>
    r.site.name + '  ' + r.free + '/' + r.total + ' 个空位').join('\n') +
    (rows.length > limit ? '\n其余请在应用内查看' : '');
}
