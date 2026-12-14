import { common } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { clock, emptyRows, fresh, matches, OFFLINE, Reading, Station, totals } from '../core/Campus';
import { ownEntry, validRobot } from '../core/Links';
import { initial, Monitor, scheduler, Settings } from '../services/Monitor';
import { forgetPrivate, present, Robot, ROBOT, savePrivate, WECHAT } from '../services/PrivateSettings';
import { launch, nearby } from '../services/Transport';

const INK: string = '#093447';
const GREEN: string = '#007866';
const MUTED: string = '#506D7A';
const MINT: string = '#D9F7EF';
const PAPER: string = '#F2F7FA';

@Entry
@Component
struct Index {
  @State page: number = 0;
  @State known: Station[] = [];
  @State watched: Station[] = [];
  @State rows: Reading[] = [];
  @State history: string[] = [];
  @State filter: string = '';
  @State stamp: string = '正在核实空位';
  @State tip: string = '';
  @State busy: boolean = false;
  @State changing: boolean = false;
  @State watch: boolean = false;
  @State registered: boolean = false;
  @State bound: boolean = false;
  @State robot: boolean = false;
  @State useRobot: boolean = false;
  @State link: string = '';
  @State hook: string = '';
  @State secret: string = '';
  @State opening: string = '';
  @State lastBackground: string = '';
  private monitor?: Monitor;
  private visible: boolean = false;
  private timer: number = -1;
  private sequence: number = 0;
  private checkedAt: number = 0;
  private lastAttempt: number = 0;

  private contextOfPage(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  onPageShow(): void {
    this.visible = true;
    this.begin(++this.sequence);
    if (this.timer >= 0) clearInterval(this.timer);
    this.timer = setInterval(() => {
      if (this.checkedAt && !fresh(this.checkedAt, Date.now())) {
        this.stale('上次状态已过期，请刷新');
      }
      if (this.watch && Date.now() - this.lastAttempt >= 60000) this.update();
    }, 5000);
  }
  onPageHide(): void {
    this.visible = false;
    this.sequence++;
    if (this.timer >= 0) clearInterval(this.timer);
    this.timer = -1;
    this.busy = false;
    this.opening = '';
    this.clearInputs();
  }
  private clearInputs(): void {
    this.link = '';
    this.hook = '';
    this.secret = '';
  }
  private async begin(id: number): Promise<void> {
    try {
      const ctx = this.contextOfPage();
      const stations = initial(ctx);
      this.known = stations;
      if (this.watched.length === 0 && !this.monitor) this.watched = stations;
      if (!fresh(this.checkedAt, Date.now())) this.stale('正在核实空位');
      const monitor = this.monitor ?? await Monitor.open(ctx);
      if (!this.visible || this.sequence !== id) return;
      this.monitor = monitor;
      const state = monitor.read();
      this.watched = state.user.watched;
      this.watch = state.user.enabled;
      this.useRobot = state.user.feishu;
      this.history = state.events;
      this.lastBackground = state.lastBackground ?
        new Date(state.lastBackground + 28800000).toISOString().slice(5, 16).replace('T', ' ') : '';
      if (!this.checkedAt) this.rows = emptyRows(this.catalog());
      this.bound = await present(WECHAT);
      this.robot = await present(ROBOT);
      if (this.watch) this.registered = await scheduler(true);
    } catch (error) {
      this.tip = '无法读取本机设置，请重新打开应用';
    }
    if (this.visible && this.sequence === id) this.update();
  }
  private catalog(): Station[] {
    return this.known.concat(this.watched.filter((s: Station) =>
      !this.known.some((k: Station) => k.hash === s.hash)));
  }
  private stale(note: string): void {
    this.checkedAt = 0;
    this.rows = emptyRows(this.catalog());
    this.stamp = note;
  }
  private async update(): Promise<void> {
    if (this.busy || !this.visible) return;
    const seq = this.sequence;
    const active = (): boolean => this.visible && this.sequence === seq;
    this.busy = true;
    this.lastAttempt = Date.now();
    try {
      const snapshot = await nearby(this.catalog());
      if (!active()) return;
      this.rows = snapshot.rows;
      this.checkedAt = snapshot.time;
      this.stamp = clock(this.checkedAt) + ' 更新 · 北京时间';
      if (this.watch && this.monitor) {
        try {
          const alert = await this.monitor.notify(snapshot, false, active);
          if (active()) {
            this.history = this.monitor.read().events;
            if (alert) this.tip = alert;
          }
        } catch (error) {
          this.tip = '本次提醒未确认，请检查系统设置';
        }
      }
    } catch (error) {
      if (active()) this.stale('网络或数据异常，旧数已隐藏');
    } finally {
      if (active()) this.busy = false;
    }
  }

  private persist(items: Station[], enabled: boolean, feishu: boolean): boolean {
    try {
      if (!this.monitor) throw new Error('settings');
      const user: Settings = { watched: items, enabled: enabled, feishu: feishu };
      this.monitor.save(user);
      this.watched = items;
      this.watch = enabled;
      this.useRobot = feishu;
      return true;
    } catch (error) {
      this.tip = '设置未保存，请稍后重试';
      return false;
    }
  }
  private follows(site: Station): boolean {
    return this.watched.some((s: Station) => s.id === site.id);
  }
  private follow(site: Station): void {
    const items = this.follows(site) ? this.watched.filter((s: Station) => s.id !== site.id) :
      this.watched.concat([site]);
    if (this.persist(items, this.watch, this.useRobot)) this.tip = '';
  }
  private async toggle(value: boolean): Promise<void> {
    if (this.changing || value === this.watch) return;
    this.changing = true;
    this.tip = '';
    try {
      if (value && !(await notificationManager.isNotificationEnabled())) {
        await notificationManager.requestEnableNotification(this.contextOfPage());
        if (!(await notificationManager.isNotificationEnabled())) throw new Error('notification permission');
      }
      if (!this.persist(this.watched, value, this.useRobot)) return;
      this.registered = await scheduler(value);
      if (value) this.update();
    } catch (error) {
      this.tip = '请先在系统设置允许北理充电发送通知';
    } finally {
      this.changing = false;
    }
  }
  private async openSite(site: Station): Promise<void> {
    if (!this.bound) {
      this.page = 3;
      this.tip = '先在下方绑定本人车充安「常用设备」入口';
      return;
    }
    if (this.opening || !this.visible) return;
    const id = this.sequence;
    this.opening = site.id;
    this.tip = '';
    try {
      const scheme = await launch(site);
      if (this.visible && this.sequence === id && this.page === 0 && this.follows(site)) {
        await this.contextOfPage().openLink(scheme);
      }
    } catch (error) {
      if (this.sequence === id) this.tip = '未能直达，请在微信车充安中查看「' + site.name + '」';
    } finally {
      if (this.sequence === id) this.opening = '';
    }
  }
  private async configure(slot: string, remove: boolean): Promise<void> {
    if (this.changing) return;
    this.changing = true;
    this.tip = '';
    try {
      if (remove) {
        if (slot === ROBOT && !this.persist(this.watched, this.watch, false)) return;
        await forgetPrivate(slot);
        if (slot === WECHAT) this.bound = false;
        else this.robot = false;
        this.tip = '已移除本机绑定';
      } else if (slot === WECHAT) {
        let normalized = '';
        try {
          normalized = ownEntry(this.link);
        } catch (error) {
          this.tip = '请粘贴本人车充安的完整常用设备链接';
          return;
        }
        await savePrivate(WECHAT, normalized);
        this.bound = true;
        this.tip = '已绑定，回到看空位后点对应设备的「进微信」';
      } else {
        const robot: Robot = { hook: this.hook.trim(), secret: this.secret.trim() };
        if (!validRobot(robot.hook) || robot.secret.length > 128) {
          this.tip = '请检查飞书自定义机器人地址和签名密钥';
          return;
        }
        await savePrivate(ROBOT, JSON.stringify(robot));
        this.robot = true;
        this.tip = '机器人已保存，打开飞书开关后才会推送';
      }
      this.clearInputs();
    } catch (error) {
      this.tip = '无法更新安全存储，请解锁手机后重试';
    } finally {
      this.changing = false;
    }
  }

  private cards(): Reading[] {
    const home = this.page === 0;
    return this.rows.filter((r: Reading) => home ? this.follows(r.site) : matches(r.site, this.filter))
      .sort((a: Reading, b: Reading) => b.free - a.free);
  }
  private heading(): string {
    if (this.page === 1) return '校内找桩';
    if (this.page === 2) return '提醒记录';
    if (this.page === 3) return '设置';
    const t = totals(this.cards());
    if (!this.watched.length) return '还没关注充电桩';
    if (!t.checked) return '暂未核实空位';
    return t.free + ' 个空位';
  }
  private subtitle(): string {
    if (this.page === 1) return this.stamp;
    if (this.page === 2) return '最近 20 条 · 仅保存在本机';
    if (this.page === 3) return '北理充电 4.6 · 原生鸿蒙';
    const t = totals(this.cards());
    return t.available + ' 台有空位   ·   已核实 ' + t.checked + '/' + this.watched.length + ' 台';
  }
  private monitorNote(): string {
    if (!this.watch) return '开启后按关注列表提醒，23:00 至 07:00 静默';
    return this.registered ? '前台每分钟检查，后台由系统安排' : '当前仅在前台检查，后台任务未注册';
  }

  @Builder
  hero() {
    Row({ space: 14 }) {
      Column({ space: 5 }) {
        Text('北理充电   /   中关村校区').fontSize(13).fontColor('#89EBD0')
        Text(this.heading()).fontSize(30).fontWeight(FontWeight.Bold).fontColor(Color.White)
          .maxLines(1).minFontSize(18).maxFontSize(30)
        Text(this.subtitle()).fontSize(13).fontColor('#DCEFF4')
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Image($r('app.media.app_icon')).width(60).height(60).borderRadius(19)
    }.padding(19).borderRadius(22).width('100%')
    .linearGradient({ angle: 125, colors: [['#0A3048', 0], ['#006659', 1]] })
  }
  @Builder
  lineSwitch() {
    Row({ space: 8 }) {
      Column({ space: 4 }) {
        Text('空位提醒').fontSize(16).fontWeight(FontWeight.Bold).fontColor(INK)
        Text(this.monitorNote()).fontSize(12).fontColor(MUTED)
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Button(this.watch ? '已开启' : '开启').fontSize(14).height(38)
        .backgroundColor(this.watch ? MINT : GREEN).fontColor(this.watch ? GREEN : Color.White)
        .enabled(!this.changing).onClick(() => { this.toggle(!this.watch); })
    }.width('100%').backgroundColor(Color.White).padding(14).borderRadius(16)
  }
  @Builder
  card(r: Reading) {
    Column({ space: 11 }) {
      Row({ space: 6 }) {
        Text(r.site.name).layoutWeight(1).fontColor(INK).fontSize(17).fontWeight(FontWeight.Bold)
        if (this.page === 1) {
          Button(this.follows(r.site) ? '已关注' : '＋ 关注').height(36).fontSize(14)
            .fontColor(this.follows(r.site) ? GREEN : Color.White)
            .backgroundColor(this.follows(r.site) ? MINT : GREEN)
            .onClick(() => { this.follow(r.site); })
        } else {
          Text(r.free > 0 ? '有空位' : r.free === 0 ? '已满' : r.free === OFFLINE ? '离线' : '待核实')
            .fontSize(13).fontColor(r.free > 0 ? GREEN : MUTED)
            .padding({ left: 9, right: 9, top: 5, bottom: 5 })
            .backgroundColor(r.free > 0 ? MINT : PAPER).borderRadius(10)
        }
      }.width('100%')
      Row({ space: 8 }) {
        if (r.free >= 0) {
          Text(String(r.free)).fontSize(27).fontWeight(FontWeight.Bold).fontColor(r.free > 0 ? GREEN : '#96642C')
          Text('/ ' + r.total + ' 空闲').fontSize(14).fontColor(MUTED).layoutWeight(1)
        } else {
          Text(r.free === OFFLINE ? '设备离线' : '请在微信复核').fontColor(MUTED).fontSize(14).layoutWeight(1)
        }
        if (this.page === 0) {
          Button(this.opening === r.site.id ? '正在打开' : '进微信 ›').height(37)
            .backgroundColor(MINT).fontColor(GREEN).fontSize(14)
            .enabled(this.opening === '').onClick(() => { this.openSite(r.site); })
        }
      }.width('100%')
      if (r.free >= 0) {
        Progress({ value: r.free, total: r.total, type: ProgressType.Linear })
          .color('#00A584').backgroundColor(r.free > 0 ? '#E2EFF3' : '#F1E9DC')
          .width('100%').style({ strokeWidth: 5 })
      }
    }.width('100%').padding(16).borderRadius(18).backgroundColor(Color.White)
  }
  @Builder
  listing() {
    if (this.page === 0) {
      this.lineSwitch()
    }
    Row({ space: 10 }) {
      if (this.page === 0) {
        Text(this.stamp).fontColor(MUTED).fontSize(13).layoutWeight(1)
      } else {
        TextInput({ text: this.filter, placeholder: '搜楼名，如 11 号楼、新1、硕博' })
          .fontSize(14).backgroundColor(Color.White).fontColor(INK).layoutWeight(1)
          .onChange((v: string) => { this.filter = v; })
      }
      Button(this.busy ? '查询中' : '刷新').enabled(!this.busy).height(38).fontSize(14)
        .backgroundColor(INK).onClick(() => { this.update(); })
    }.width('100%')
    List({ space: 10 }) {
      if (!this.cards().length) {
        ListItem() {
          Text(this.page === 0 ? '在「找桩」里添加关注的充电桩' : '未找到匹配的校内设备')
            .fontSize(15).fontColor(MUTED).padding(18)
        }
      }
      ForEach(this.cards(), (item: Reading) => {
        ListItem() {
          this.card(item)
        }
      }, (item: Reading) => this.page + '-' + item.site.id + '-' + item.free + '-' +
        item.total + '-' + this.follows(item.site))
      ListItem() {
        Text('空位数来自车充安，出发前请在微信中复核。').fontSize(12).fontColor(MUTED).padding(10)
      }
    }.width('100%').layoutWeight(1).scrollBar(BarState.Auto)
  }
  @Builder
  preferences() {
    Scroll() {
      Column({ space: 12 }) {
        this.lineSwitch()
        Text('按北京时间 23:00 至次日 07:00 静默。仅在首次有空位或满位后重新出现空位时提醒。后台检查最短间隔为两小时，系统可能延迟或暂停。' +
          (this.lastBackground ? '\n上次后台核实  ' + this.lastBackground : ''))
          .fontSize(13).fontColor(MUTED).lineHeight(21).width('100%')
        Column({ space: 10 }) {
          Text('微信 · 车充安').fontWeight(FontWeight.Bold).fontSize(18).fontColor(INK)
          if (this.bound) {
            Text('已绑定。仅在点按「进微信」时请求打开对应设备。').fontColor(MUTED).fontSize(14)
            Button('解除绑定').enabled(!this.changing).backgroundColor(PAPER).fontColor(INK)
              .onClick(() => { this.configure(WECHAT, true); })
          } else {
            Text('从车充安服务号复制自己的「常用设备」链接。未绑定也可查询空位。').fontColor(MUTED).fontSize(14)
            TextInput({ text: this.link, placeholder: '粘贴本人常用设备链接' })
              .type(InputType.Password).enableAutoFill(false).maxLength(220)
              .onChange((v: string) => { this.link = v; })
            Button('绑定微信入口').enabled(!this.changing).backgroundColor(GREEN)
              .onClick(() => { this.configure(WECHAT, false); })
          }
        }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(18).backgroundColor(Color.White)
        Column({ space: 10 }) {
          Text('飞书群机器人 · 可选').fontWeight(FontWeight.Bold).fontSize(18).fontColor(INK)
          Text('默认只用手机通知。开启后，群内成员可看到设备名和空位数。不会发送个人链接或读取群消息。')
            .fontSize(14).fontColor(MUTED)
          if (this.robot) {
            Row({ space: 10 }) {
              Button(this.useRobot ? '关闭飞书推送' : '开启飞书推送').enabled(!this.changing)
                .fontSize(14).backgroundColor(GREEN).onClick(() => {
                  if (this.persist(this.watched, this.watch, !this.useRobot)) {
                    this.tip = this.useRobot && !this.watch ? '请同时开启空位提醒' : '';
                  }
                })
              Button('移除').enabled(!this.changing).backgroundColor(PAPER).fontColor(INK)
                .onClick(() => { this.configure(ROBOT, true); })
            }
          } else {
            TextInput({ text: this.hook, placeholder: '机器人 Webhook' })
              .type(InputType.Password).enableAutoFill(false).maxLength(220)
              .onChange((v: string) => { this.hook = v; })
            TextInput({ text: this.secret, placeholder: '加签密钥（可选）' })
              .type(InputType.Password).enableAutoFill(false).maxLength(128)
              .onChange((v: string) => { this.secret = v; })
            Button('保存机器人').enabled(!this.changing).backgroundColor(GREEN)
              .onClick(() => { this.configure(ROBOT, false); })
          }
        }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(18).backgroundColor(Color.White)
        Text('个人配置保存在本机安全存储。非学校或运营商官方应用。')
          .fontSize(12).fontColor(MUTED).width('100%')
      }.width('100%')
    }.width('100%').layoutWeight(1).scrollBar(BarState.Auto)
  }
  @Builder
  tab(name: string, id: number) {
    Button(name).layoutWeight(1).height(44).padding(0).fontSize(15)
      .fontColor(this.page === id ? Color.White : MUTED)
      .backgroundColor(this.page === id ? INK : Color.White)
      .onClick(() => {
        if (this.page !== id) {
          this.clearInputs();
          this.tip = '';
          this.page = id;
        }
      })
  }
  build() {
    Column({ space: 10 }) {
      this.hero()
      if (this.tip.length > 0) {
        Text(this.tip + '   ×').fontSize(13).fontColor('#714817').backgroundColor('#FFF1DB')
          .padding(10).borderRadius(12).width('100%').onClick(() => { this.tip = ''; })
      }
      if (this.page < 2) {
        this.listing()
      } else if (this.page === 2) {
        List({ space: 10 }) {
          if (!this.history.length) {
            ListItem() {
              Text('暂无记录。开启提醒后，送达结果会显示在这里。').fontColor(MUTED).padding(18)
            }
          }
          ForEach(this.history, (message: string) => {
            ListItem() {
              Text(message).width('100%').padding(16).borderRadius(16)
                .backgroundColor(Color.White).fontSize(15).fontColor(INK).lineHeight(23)
            }
          }, (message: string, index: number) => index + '-' + message)
        }.width('100%').layoutWeight(1)
      } else {
        this.preferences()
      }
      Row({ space: 3 }) {
        this.tab('看空位', 0)
        this.tab('找桩', 1)
        this.tab('记录', 2)
        this.tab('设置', 3)
      }.backgroundColor(Color.White).borderRadius(26).padding(5).width('100%')
    }.padding({ left: 14, right: 14, top: 22, bottom: 14 })
    .width('100%').height('100%').backgroundColor(PAPER)
  }
}
