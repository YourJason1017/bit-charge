import { http } from '@kit.NetworkKit';
import { notificationManager } from '@kit.NotificationKit';
import { common } from '@kit.AbilityKit';

interface Item {
  deviceName: string;
  deviceStatus: string;
  operatorId: number;
  allChannel: number;
  freeChannel: number;
}
interface Nearby {
  returnCode: string;
  deviceList: Item[];
}
interface Site {
  full: string;
  name: string;
  free: number;
  total: number;
}
const campus: RegExp = /^(?:海淀区)?(?:(?:北京)?理工大学|理工(?=研究生))(?=.*(?:教学楼|食堂|学生公寓|学生宿舍|研究生|硕博公寓|[0-9]+号公寓|实验楼|实验室|主楼|求是楼|图书馆|体育馆|配电室|教学区|校内|学院|综合楼|科研楼|中心楼|体育场|创新楼|宿舍楼|校医院|新[0-9]+公寓|办公楼|大学生[0-9]+号公寓))(?!.*(?:家属|生活区|住宅|单元|教职工公寓|教工公寓|职工宿舍|职工公寓|物业|小区|校外|校门外|社区|居民|拆|烧|停用|脱机)).+/;
const endpoint: string = 'https://wx.99cda.com/cda-wx/getNearDevice.do';
const body: string = 'latitudeAndLongitude=116.322%2C39.958&offSet=0&pageSize=150&distance=2000';
function allowed(x: Item): boolean {
  return !!x && typeof x.deviceName === 'string' && Number(x.operatorId) === 100664 && campus.test(x.deviceName.trim()) &&
    (x.deviceStatus === '离线' || (x.deviceStatus === '在线' &&
    Number.isInteger(x.allChannel) && x.allChannel > 0 && x.allChannel <= 100 &&
    Number.isInteger(x.freeChannel) && x.freeChannel >= 0 && x.freeChannel <= x.allChannel));
}
@Entry
@Component
struct Index {
  @State sites: Site[] = [];
  @State info: string = '正在读取校内设备';
  @State notice: string = '提醒仅在当前页面运行时有效';
  @State keyword: string = '';
  @State watch: boolean = false;
  @State busy: boolean = false;
  private task: number = -1;
  private seen: Map<string, boolean> = new Map<string, boolean>();
  private day: string = '';
  private visible: boolean = false;
  onPageShow(): void {
    this.visible = true;
    this.update();
    if (this.task < 0) {
      this.task = setInterval(() => { if (this.watch) this.update(); }, 60000);
    }
  }
  onPageHide(): void {
    this.visible = false;
    if (this.task >= 0) clearInterval(this.task);
    this.task = -1;
  }
  async toggle(value: boolean): Promise<void> {
    this.watch = false;
    this.seen.clear();
    if (!value) { this.notice = '已关闭提醒'; return; }
    try {
      let ctx = getContext(this) as common.UIAbilityContext;
      if (!(await notificationManager.isNotificationEnabled())) {
        await notificationManager.requestEnableNotification(ctx);
      }
      this.watch = await notificationManager.isNotificationEnabled();
      this.notice = this.watch ? '前台每分钟查询 · 北京时间 23 点至 7 点静默' : '请在系统设置允许通知';
      if (this.watch) this.update();
    } catch (_) { this.notice = '请在系统设置允许通知后重试'; }
  }
  async update(): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    let client = http.createHttp();
    try {
      const response = await client.request(endpoint, {
        method: http.RequestMethod.POST, extraData: body,
        usingCache: false, header: { 'Referer': 'https://wx.99cda.com/cda-wx/siteList.html', 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8' },
        connectTimeout: 9000, readTimeout: 10000,
        expectDataType: http.HttpDataType.STRING
      });
      if (response.responseCode !== 200 || typeof response.result !== 'string' || response.result.length > 524288) throw new Error('http');
      const result = JSON.parse(response.result as string) as Nearby;
      if (String(result.returnCode) !== '200' || !Array.isArray(result.deviceList) || result.deviceList.length > 300) throw new Error('response');
      let accepted = result.deviceList.filter(allowed);
      let rows: Site[] = [];
      for (let x of accepted) {
        let name = x.deviceName.trim();
        if (accepted.filter((d: Item) => d.deviceName.trim() === name).length !== 1) continue;
        let row: Site = { full: name, name: name.replace(/^(海淀区)?(北京)?理工大学/, ''),
          free: x.deviceStatus === '离线' ? -1 : x.freeChannel, total: x.allChannel };
        rows.push(row);
      }
      if (!rows.length) throw new Error('missing');
      this.sites = rows.sort((a: Site,b: Site) => b.free-a.free);
      this.info = new Date().toLocaleTimeString() + ' 更新 · ' + rows.length + ' 台校内设备';
      if (this.watch && this.visible) await this.alertNew();
    } catch (_) {
      this.sites = [];
      this.info = '暂未取得状态，请检查网络后刷新';
    } finally { client.destroy(); this.busy = false; }
  }
  async alertNew(): Promise<void> {
    const now: Date = new Date(Date.now() + 28800000);
    if (now.getUTCHours() < 7 || now.getUTCHours() >= 23) return;
    let day = now.toISOString().substring(0,10);
    if (this.day !== day) { this.day = day; this.seen.clear(); }
    let hits: Site[] = [];
    for (let x of this.sites) {
      if (!x.name.includes(this.keyword.trim()) || x.free < 0) continue;
      if (x.free === 0) this.seen.set(x.name,false);
      else if (!this.seen.get(x.name)) hits.push(x);
    }
    if (hits.length === 0) return;
    try {
      await notificationManager.publish({
        id: 4101,
        content: { notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: { title: '北理充电 · 有空位', text: hits.map((x: Site) => x.name+' '+x.free+'个').join('，').slice(0,180) } }
      });
      for (let x of hits) this.seen.set(x.name,true);
    } catch (_) { this.notice = '通知未送达，请检查权限'; }
  }
  build() {
    Column({space:12}) {
      Column({space:8}) {
        Text('北理充电').fontColor('#79F3D4').fontSize(30).fontWeight(FontWeight.Bold)
        Text(this.info).fontColor(Color.White).fontSize(15)
      }.width('100%').backgroundColor('#102E43').borderRadius(22).padding(24)
      Row({space:12}) {
        TextInput({placeholder:'筛选校内楼名',text:this.keyword}).layoutWeight(1)
          .onChange((v:string)=>{ this.keyword=v; })
        Button(this.busy?'查询中':'刷新').enabled(!this.busy).backgroundColor('#00776B').onClick(()=>{this.update();})
      }.width('100%')
      Row() {
        Text('前台空位提醒').layoutWeight(1).fontColor('#102E43')
        Toggle({type:ToggleType.Switch,isOn:this.watch}).selectedColor('#00776B').onChange((v:boolean)=>{this.toggle(v);})
      }.width('100%')
      Text(this.notice).fontSize(13).fontColor('#49677B')
        Text('空位数来自车充安，实际状态请在微信小程序查看').fontSize(12).fontColor('#49677B')
      List({space:10}) {
        ForEach(this.sites.filter((s:Site)=>s.name.includes(this.keyword.trim())),(s:Site)=>{
          ListItem(){
            Row({space:10}){
              Text(s.name).layoutWeight(1).fontSize(16).fontColor('#102E43')
              Text(s.free<0?'离线':s.free+'/'+s.total+' 空闲').fontColor(s.free>0?'#00776B':'#8B6948').fontWeight(FontWeight.Bold)
            }.padding(18).backgroundColor(Color.White).borderRadius(16).width('100%')
          }
        },(s:Site)=>s.full+'-'+s.free+'-'+s.total)
      }.width('100%').layoutWeight(1)
    }.padding({left:16,right:16,top:36,bottom:24}).width('100%').height('100%').backgroundColor('#F0F6FA')
  }
}
