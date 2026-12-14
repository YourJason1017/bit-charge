import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { buffer } from '@kit.ArkTS';
import { notificationManager } from '@kit.NotificationKit';
import { workScheduler } from '@kit.BackgroundTasksKit';
import { acknowledge, clock, detail, fresh, Ledger, plan, quiet, Reading, Snapshot, Station, totals } from '../core/Campus';
import { nearby, sendRobot } from './Transport';

export interface Settings {
  watched: Station[];
  enabled: boolean;
  feishu: boolean;
}
export interface State {
  user: Settings;
  revision: number;
  local: Ledger;
  group: Ledger;
  lastChecked: number;
  lastBackground: number;
  lease: number;
  events: string[];
}
export const JOB: number = 4612;
const CHECK_INTERVAL: number = 2 * 60 * 60 * 1000;

export function initial(context: common.Context): Station[] {
  try {
    const data = context.resourceManager.getRawFileContentSync('stations.json');
    return JSON.parse(buffer.from(data).toString('utf-8')) as Station[];
  } catch (error) {
    throw new Error('catalog unavailable');
  }
}

function freshState(stations: Station[]): State {
  const state: State = {
    user: { watched: stations, enabled: false, feishu: false }, revision: 0,
    local: { day: '', delivered: [] }, group: { day: '', delivered: [] },
    lastChecked: 0, lastBackground: 0, lease: 0, events: []
  };
  return state;
}

export async function scheduler(enabled: boolean): Promise<boolean> {
  try {
    const work: workScheduler.WorkInfo = {
      workId: JOB, bundleName: 'cn.campus.bitpower', abilityName: 'RefreshAbility',
      networkType: workScheduler.NetworkType.NETWORK_TYPE_ANY,
      isRepeat: true, repeatCycleTime: CHECK_INTERVAL, isPersisted: true
    };
    const jobs = await workScheduler.obtainAllWorks();
    const registered = jobs.some((item: workScheduler.WorkInfo) => item.workId === JOB);
    if (!enabled && registered) workScheduler.stopWork(work, true);
    if (enabled && !registered) workScheduler.startWork(work);
    return true;
  } catch (error) {
    return false;
  }
}

export class Monitor {
  private store: relationalStore.RdbStore;

  constructor(store: relationalStore.RdbStore) {
    this.store = store;
  }

  static async open(context: common.Context): Promise<Monitor> {
    const config: relationalStore.StoreConfig = {
      name: 'bit_charge.db', securityLevel: relationalStore.SecurityLevel.S2
    };
    try {
      const db = await relationalStore.getRdbStore(context, config);
      await db.executeSql('CREATE TABLE IF NOT EXISTS charge (id INTEGER PRIMARY KEY, data TEXT NOT NULL)');
      await db.executeSql('INSERT OR IGNORE INTO charge VALUES (1, ?)', [JSON.stringify(freshState(initial(context)))]);
      return new Monitor(db);
    } catch (error) {
      throw new Error('local database unavailable');
    }
  }

  read(): State {
    try {
      const result = this.store.querySqlSync('SELECT data FROM charge WHERE id = 1');
      try {
        if (!result.goToFirstRow()) throw new Error('missing settings');
        return JSON.parse(result.getString(0)) as State;
      } finally {
        result.close();
      }
    } catch (error) {
      throw new Error('cannot read local settings');
    }
  }

  // Foreground and WorkScheduler use different processes. Keep the transaction
  // short and synchronous, including when claiming the right to post an alert.
  private change(edit: (state: State) => void): State {
    let started = false;
    try {
      this.store.beginTransaction();
      started = true;
      const state = this.read();
      edit(state);
      this.store.executeSync('UPDATE charge SET data = ? WHERE id = 1', [JSON.stringify(state)]);
      this.store.commit();
      return state;
    } catch (error) {
      if (started) {
        try {
          this.store.rollBack();
        } catch (rollbackError) {
          throw new Error('local transaction interrupted');
        }
      }
      throw new Error('settings update');
    }
  }

  save(user: Settings): void {
    this.change((state: State) => {
      if (state.user.enabled !== user.enabled) {
        state.local.delivered = [];
        state.group.delivered = [];
      }
      if (state.user.feishu !== user.feishu) state.group.delivered = [];
      const ids = user.watched.map((s: Station) => s.id);
      state.local.delivered = state.local.delivered.filter((id: string) => ids.includes(id));
      state.group.delivered = state.group.delivered.filter((id: string) => ids.includes(id));
      state.user = user;
      state.revision++;
      state.lease = 0;
    });
  }

  async background(active: () => boolean): Promise<void> {
    const state = this.read();
    const now = Date.now();
    if (!state.user.enabled || !state.user.watched.length || !active() || quiet(now) ||
      (now >= state.lastChecked && now - state.lastChecked < 55000)) return;
    const snapshot = await nearby(state.user.watched);
    if (active()) await this.notify(snapshot, true, active);
  }

  async notify(snapshot: Snapshot, background: boolean, active: () => boolean): Promise<string> {
    const now = Date.now();
    if (!active() || !fresh(snapshot.time, now)) return '';
    let claimed = false;
    const state = this.change((current: State) => {
      if (!current.user.enabled || quiet(now) || (current.lastChecked >= snapshot.time && current.lastChecked <= now) ||
        (current.lease > now && current.lease <= now + 45000)) return;
      current.lastChecked = snapshot.time;
      if (background) current.lastBackground = now;
      current.lease = now + 45000;
      claimed = true;
    });
    if (!claimed) return '';
    const rows = snapshot.rows.filter((r: Reading) => state.user.watched.some((s: Station) => r.site.id === s.id));
    const local = plan(rows, state.local, now);
    const group = state.user.feishu ? plan(rows, state.group, now) : [];
    let message = '';
    const events: string[] = [];
    const allowed = (): boolean => {
      const current = this.read();
      return active() && fresh(snapshot.time, Date.now()) && !quiet(Date.now()) &&
        current.user.enabled && current.revision === state.revision && current.lease === state.lease;
    };
    try {
      if (local.length && allowed()) {
        await notificationManager.publish({
          id: 4101, content: { notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
            normal: { title: '北理充电 · ' + local.length + ' 台有新空位', text: detail(local, 5).slice(0, 180) } }
        });
        acknowledge(state.local, local);
        events.push('手机提醒\n' + detail(local, 4));
      }
    } catch (error) {
      message = '手机通知未送达，请检查通知权限';
      events.push(message);
    }
    try {
      if (group.length && allowed()) {
        const t = totals(rows);
        const rest = rows.filter((r: Reading) => r.free > 0 && !group.includes(r));
        const body = '北理充电助手 · 有空位\n' + clock(now) + '  已核实 ' + t.checked + '/' +
          rows.length + ' 台\n' + t.available + ' 台有空位，共 ' + t.free + ' 个空位\n' +
          detail(group.concat(rest), 30) + '\n空闲数来自车充安，出发前请在微信小程序复核。';
        await sendRobot(body);
        acknowledge(state.group, group);
        events.push('飞书提醒已送达，共 ' + t.free + ' 个空位');
      }
    } catch (error) {
      message = message ? '手机和飞书通知均未确认送达' : '飞书未确认送达，请检查机器人设置';
      events.push('飞书未确认送达');
    }
    this.change((current: State) => {
      if (current.lease !== state.lease || current.revision !== state.revision) return;
      current.lease = 0;
      current.local = state.local;
      current.group = state.group;
      const stamp = new Date(now + 28800000).toISOString().substring(5, 16).replace('T', '  ');
      current.events = events.map((v: string) => stamp + '   ' + v).concat(current.events).slice(0, 20);
    });
    return message;
  }
}
