'use strict';
const $=id=>document.getElementById(id), all=x=>Array.from(document.querySelectorAll(x));
const icons={
search:'M19 19l-4-4a7.2 7.2 0 1 0-2 1.4M17 17l4.5 4.5',
grid:'M3 3h7v7H3z M14 3h7v7h-7z M3 14h7v7H3z M14 14h7v7h-7z',
refresh:'M20 5v5h-5 M4 19v-5h5 M20 10a8 8 0 0 0-14-4L4 9m16 6-2 3a8 8 0 0 1-14-4',
history:'M3 4v6h6 M3 10a9 9 0 1 1 .6 6 M12 7v5l3 2',
moon:'M20 15A9 9 0 0 1 9 4a9 9 0 1 0 11 11Z',
settings:'M4 7h6m4 0h6M4 17h10m4 0h2M10 5v4m4 6v4 M6 12h9m4 0h1 M16 10v4',
filter:'M3 6h7m5 0h6M12 4v4M3 12h2m5 0h11M7 10v4M3 18h11m5 0h2M16 16v4',
bell:'M5 10a7 7 0 0 1 14 0v4l2 3H3l2-3z M10 20q2 2 4 0',
arrow:'m9 6 6 6-6 6',plug:'M9 3v6m6-6v6M6 9h12v3a6 6 0 0 1-12 0zM12 18v3',
chat:'M4 4h16v13H9l-5 4zM8 9h8m-8 4h4'
};
const icon=k=>'<svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="'+icons[k]+'"/></svg>';
all('[data-icon]').forEach(e=>e.innerHTML=icon(e.dataset.icon));
const phone=!!window.BitNative;
let token=location.hash.slice(1);
if(!phone){
 if(!token)token=sessionStorage.getItem('access')||'';
 if(token){sessionStorage.setItem('access',token);history.replaceState(null,'','/');}
}
const scoped=token.startsWith('station.');
let seq=0,pending=new Map(),busy=false,model,section='overview',filter='all',lastToast,settingsBuilt=false,pinTimer,exited=false;
function text(id,s){$(id).textContent=s;}
function show(id,x){$(id).hidden=!x;}
function esc(t){return String(t).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));}
function toast(s){if(!s)return;text('toast',s);show('toast',true);clearTimeout(lastToast);lastToast=setTimeout(()=>show('toast',false),4000);}
function time(n,day=false){let d=new Date((+n+28800)*1000).toISOString();return day?d.slice(5,16).replace('T',' '):d.slice(11,19);}
window.receive=(n,d)=>{if(pending.has(n)){pending.get(n)(d);pending.delete(n);}};
async function request(cmd,data){
 if(phone)return new Promise((resolve,reject)=>{
   let n=++seq;pending.set(n,resolve);BitNative.call(n,cmd,JSON.stringify(data));
   setTimeout(()=>{if(pending.delete(n))reject(Error('超时'));},65000);
 });
 let r=await fetch('/api',{method:'POST',cache:'no-store',headers:{'X-Local':token,'Content-Type':'application/json'},body:JSON.stringify({cmd,data})});
 if(!r.ok)throw Error(String(r.status));return r.json();
}
async function act(cmd,data={}){
 if(exited)return;
 if(busy){if(cmd!=='state')toast('正在处理，请稍候');return;}
 busy=true;
 if(cmd!=='state')$('refresh').classList.add('spin');
 if(cmd==='discover')text('foundCount','正在向车充安查询…');
 if(cmd==='replyNow')toast('仅检查这一次…');
 if(cmd==='authorize')toast('正在连接飞书官方授权页…');
 if(cmd==='open')toast(phone?'正在获取微信正式版入口…':'正在打开微信充电页，请自行确认微信提示…');
 try{
  let m=await request(cmd,data);if(!m||!m.cfg)throw Error('响应异常');
  if(cmd==='quit'){exited=true;show('alert',true);text('alert','程序已退出。再次双击北理充电即可打开。');return;}
  if(cmd==='save'&&!m.bad){settingsBuilt=false;$('hook').value='';$('secret').value='';$('advanced').open=false;}
  if(cmd==='pair')$('pairCode').value='';
  if(cmd==='wxOwner'){$('wxUrl').value='';if(!m.bad&&m.hasLink)go('overview');}
  if(m.pin){text('pinCode',m.pin.replace(/(.{4})(?=.)/g,'$1  '));delete m.pin;show('pinCode',true);clearTimeout(pinTimer);pinTimer=setTimeout(clearPin,60000);}
  if(m.copy){try{await navigator.clipboard.writeText(m.copy);toast('原链接已复制，请在微信中打开');}catch(e){prompt('请复制到微信打开',m.copy);}delete m.copy;}
  if(cmd==='follow'||(model&&model.cfg.ids.join(',')!==m.cfg.ids.join(',')))settingsBuilt=false;
  model=m;receivedAt=Date.now();render();toast(m.notice);
  if(cmd==='save'&&!m.bad)go('overview');
  if(cmd==='pair'&&!m.bad){settingsBuilt=false;go('settings');toast(m.running?'已配对，手机监测已开启。':'配对成功。请点「开始手机监测」。');}
  return m;
 }catch(e){
  text('alert',phone?'操作超时，请重试。':'本机连接不可用，请重新打开北理充电电脑端。');
  show('alert',true);
  if(!phone)exited=true;
 }finally{busy=false;$('refresh').classList.remove('spin');}
}
function clearPin(){text('pinCode','');show('pinCode',false);}
function go(page){
 if(scoped&&page!=='overview')return;
 section=page;
 ['overview','discover','history','settings'].forEach(id=>show(id,id===page));
 all('[data-page]').forEach(b=>b.classList.toggle('active',b.dataset.page===page));
 if(section!=='settings')clearPin();
 window.scrollTo(0,0);
 if(page==='discover'){drawDiscovery();if(!model?.foundAt||model.now-model.foundAt>60)act('discover');}
}
function buildSettings(m){
 let cfg=m.cfg;
 if(phone){
  $('useFeishu').checked=!!m.useFeishu;
  $('advanced').open=m.useFeishu&&!m.hasHook&&!m.personal;
 }
 $('from').value=cfg.from;$('to').value=cfg.to;
 $('interval').value=cfg.interval;
 $('choices').innerHTML=m.sites.map(s=>'<label class="check"><input type="checkbox" value="'+esc(s.id)+'" '+(cfg.ids.includes(s.id)?'checked':'')+'>'+esc(s.name)+'<small>'+(s.total?s.total+' 路':'待上线')+'</small></label>').join('');
 settingsBuilt=true;
}
function drawChannel(m){
 const use=$('useFeishu').checked,changed=use!==!!m.useFeishu;
 show('freeMode',!m.personal);show('wxPanel',!m.personal);show('wxRemove',!m.personal&&m.hasLink);
 text('wxState',m.hasLink?'已绑定':'可选');text('wxSave',m.hasLink?'验证并更换':'验证并保存');
 show('channelChoice',true);show('feishuSetup',use&&!m.hasHook);
 show('mobilePair',false);
 show('advanced',use);show('privateHelp',!!m.personal);
 text('channelTitle','提醒方式');
 text('botBadge',changed?'待保存':use?(m.hasHook?'飞书已绑定':'待设置'):'手机通知');
 text('hookLabel',m.hasHook?'更换机器人':'填写自己的机器人地址');
 text('botExplain',use?(m.hasHook?(m.personal&&m.hasLink?'自动提醒发到你的「充电桩提醒」群，关机后手机仍可独立监测。':'自动提醒发到你绑定的飞书群，仅向这个机器人发送。'):(m.personal?'使用本机专属配对码，或填写自己的机器人地址。':'请绑定自己的飞书群。')):'不需要飞书账号。开启监测并允许通知，在白天有新空位时提醒。');
 show('saveRoute',changed||use&&(!m.hasHook||$('advanced').open));
 show('phonePower',!changed&&m.bound);
 show('test',!changed&&m.bound);
 text('test',m.quiet?'静默中，暂不发送测试':use?'测试飞书提醒':'测试手机通知');
 show('phoneAnswer',!!m.personal&&!!m.chatReady&&!!m.useFeishu);show('assistBlock',!!m.personal&&!!m.chatReady&&use&&!!m.useFeishu);show('queryStatus',!!m.personal);show('queryBadge',!!m.personal);if(!m.personal)text('queryStatus','');
 show('personalNotice',!!m.personal&&!!m.hasLink&&use);
}
function mobileStatus(m){
 let chat=m.mobileChat||{},connected=!!chat.active,reading=m.running&&connected&&!chat.pending&&!!m.assistant;
 let bg=m.foreground?'常驻运行':m.starting?'正在启动':m.running?'系统补查':'已暂停';
 let mode=!m.bound?'先配对':!m.running?'待开启':!m.foreground?bg:m.quiet?'静默中':'监测中';
 let q=!m.bound?'先配对':!m.chatReady?'需重新配对':chat.pending?'授权中':!connected?'未授权':!m.running?'随监测暂停':chat.failed?'待检查':reading?'按需自动答':'手动触发';
 show('phoneRun',true);show('phoneHealth',true);
 text('watchFlag',mode);text('queryFlag',m.chatReady?q:m.useFeishu?'飞书机器人':'本机通知');text('queryBadge',m.useFeishu?q:'已关闭');text('runBadge',bg);
 text('chatTitle',m.chatReady?'飞书问答':'提醒方式');
 $('monitorInfo').classList.toggle('ready',!!m.running&&!!m.foreground);
 $('chatInfo').classList.toggle('ready',reading);
 text('queryStatus',!m.chatReady?'先完成上方配对。旧版用户可重新输入原配对码。':(chat.status||'准备连接')+(connected?(m.running?(m.assistant?'。在手机原群发送“五教 2 号机还有空位吗”即可。':'。开启下方只读助手，可在手机群里发问自动答。'):'。开始监测后可用。'):''));
 text('readAt',connected?('待机不读群 · 新版已读 '+(chat.checks||0)+' 次'+(chat.lastRead?' · 上次 '+time(chat.lastRead,true):'')):'关闭问答不影响定时监测与空位提醒。');
 show('replyNow',!!m.running&&connected&&!chat.pending);
 show('personalNotice',true);
 text('assistBadge',m.assistant?'已开启':'未开启');
 text('assist',m.assistant?'管理系统只读权限':'去系统开启只读助手');
 show('connectSteps',!!m.chatReady&&!connected);
 show('phoneAuth',!!m.chatReady&&!connected);
 text('phoneAuth',chat.pending?'返回飞书授权页':chat.registered?'授权读取群消息':'连接飞书问答');
 show('phoneDisconnect',!!(connected||chat.pending||chat.registered));
 text('phoneDisconnect',connected?'断开问答':'重置问答授权');
 show('phonePower',!!m.bound);text('phonePower',m.running?'暂停手机监测和问答':'开始手机监测');
 $('phonePower').classList.toggle('pause',m.running);
 text('bgStatus',(!m.alertsAllowed?'请允许通知，便于确认后台状态。':'')+'请允许后台运行和自启动。若系统暂停常驻服务，应用会按系统调度补查，提醒可能延迟。');
 text('bgTime',m.heartbeat?'上次后台检查 '+time(m.heartbeat,true):'尚未记录后台检查');
 show('recoverWatch',m.running&&!m.foreground&&!m.starting);
 if(!m.useFeishu&&m.personal)text('queryStatus','当前使用手机通知，飞书问答暂停。');
 text('phonePower',m.running?(m.chatReady?'暂停手机监测和问答':'暂停手机监测'):'开始手机监测');
 drawChannel(m);
}
let favOnly=false,onlyOpen=false;
function simplify(s){return String(s).normalize('NFKC').toLowerCase().replace(/海淀区|北京理工大学|理工大学|北理工|学生|车棚/g,'').replace(/新一/g,'新1').replace(/五教/g,'5教').replace(/教学楼/g,'教').replace(/宿舍楼|宿舍|公寓|号楼|[号区机]/g,'').replace(/[\s#·-]/g,'');}
function drawDiscovery(){
 if(!model||section!=='discover')return;
 const m=model, key=simplify($('siteQuery').value), fresh=m.foundAt&&m.now>=m.foundAt&&m.now-m.foundAt<120;
 const rows=(m.directory||[]).filter(s=>(!favOnly||m.cfg.ids.includes(s.id))&&(!onlyOpen||fresh&&s.free>0)&&(!key||simplify(s.name).includes(key)||simplify(s.full).includes(key)||s.code===key));
 text('foundCount',(m.foundAt?rows.length+' 台 · '+(fresh?time(m.foundAt)+' 更新':'请更新列表'):'等待获取设备'));
 text('findFree',onlyOpen?'显示全部状态':'只看有空位');
 all('[data-area]').forEach(b=>b.classList.toggle('selected',favOnly?b.dataset.area==='@':b.dataset.area!=='@'&&b.dataset.area===$('siteQuery').value));
 let cards=rows.map(s=>{
  let active=m.cfg.ids.includes(s.id);
  const available=fresh&&s.status==='online', tag=!fresh?'待更新':!available?'离线':s.free?s.free+'/'+s.total+' 空闲':'已满';
  let off=!available||!s.free;
  const title=active&&m.hasLink?'<button type="button" class="openFromList" data-launch="'+esc(s.id)+'">'+esc(s.name)+' <span>'+(phone?'进微信':'电脑微信')+' ›</span></button>':esc(s.name);
  return '<article class="findRow"><div><h3>'+title+'</h3><div class="findLine"><b class="'+(off?'dim':'')+'">'+tag+'</b> · '+Number(s.distance)+' 米 · #'+esc(s.code)+'</div></div><button class="track '+(active?'tracked':'')+'" data-track="'+esc(s.id)+'" aria-pressed="'+active+'">'+(active?'已关注':'+ 关注')+'</button></article>';
 }).join('');
 let markup=cards||'<div class="empty">'+(!m.foundAt?'点击「更新列表」获取校内设备':!fresh?'请更新附近列表':'没有匹配的设备，试试“新1”或“硕博”')+'</div>';
 if($('found').dataset.previous!==markup){$('found').innerHTML=markup;$('found').dataset.previous=markup;}
}
let receivedAt=0;
function reveal(key){go('settings');$(key).scrollIntoView({block:'center'});}
function render(){
 if(section==='discover')drawDiscovery();
 let m=model,c=m.cfg,now=m.now+Math.floor(Math.max(0,Date.now()-receivedAt)/1000),stale=Number(m.at)>0&&now-m.at>Math.max(120,c.interval*2+20);
 let sites=m.sites.filter(s=>c.ids.includes(s.id));
 let data=sites.map(s=>{
  let r=(m.rows[s.id]||{});
  if(stale||r.source==='wechat')r={};
  let status=r.status||(s.source==='mini'?'mini':'unknown');
  if(status==='online'&&(!Number.isInteger(r.free)||!Number.isInteger(r.total)||r.total<1||r.free<0||r.free>r.total))status='unknown';
  let kind=status==='online'?(r.free>0?'free':'full'):'unknown';
  return {s,r,status,kind};
 });
 let n=kind=>data.filter(x=>x.kind===kind).length;
 let ok=data.length-n('unknown');
 let live=data.filter(x=>x.kind!=='unknown');
 let free=live.reduce((a,x)=>a+x.r.free,0);
 let total=live.reduce((a,x)=>a+x.r.total,0);
 let value=ok?String(free):'–';
 if($('free').textContent!==value){
  text('free',value);
  if($('free').animate&&!matchMedia('(prefers-reduced-motion: reduce)').matches)$('free').animate([{transform:'translateY(5px)',opacity:.6},{transform:'translateY(0)',opacity:1}],{duration:340,easing:'ease-out'});
 }
 text('heroTime',stale?'请刷新':m.at?time(m.at)+' 更新':'');
 text('summary',ok?n('free')+' 台有空位  ·  已核实 '+ok+'/'+sites.length+' 台，共 '+total+' 个插座':stale?'上次数据已过期，请刷新':m.busy?'正在向车充安查询…':'暂无可核实的设备');
 $('overview').classList.toggle('monitor',!!m.running&&!m.quiet);
 text('runText',scoped?'电脑查看':phone&&m.running&&!m.foreground?(m.starting?'正在启动':'系统补查'):m.running?(m.quiet?'夜间静默':(m.busy?'正在查询':'监测中')):'单次查看');
 text('quiet',c.from===c.to?'全天提醒':c.from+' – '+c.to+' 免打扰');
 text('asof',m.running?(m.quiet?'恢复时有空位就提醒':'每 '+(c.interval/60)+' 分钟检查 · 新空位提醒'):'监测未开启');
 $('power').querySelector('span').textContent=m.running?'暂停监测':!m.bound?'配对飞书':'开始监测';
 $('power').classList.toggle('pause',m.running);
 let warning=[m.error,m.pushError,phone&&m.running&&!m.useFeishu&&!m.alertsAllowed&&!m.pushError?'请允许系统通知，才能收到本机空位提醒。':'',m.groupChanged?'原群成员可能有变化，个人入口已暂停。':''].filter(Boolean).join(' · ');show('alert',warning);text('alert',warning);
 let tip=scoped?'点「电脑微信」打开这台充电桩。若微信未响应，请用手机点飞书中的设备名。':
 phone?(!m.bound?'首次使用请点「配对飞书」，开启后手机可独立监测。':!m.running?(m.useFeishu?'点「开始监测」，由手机独立发送飞书提醒。':'点「开始监测」并允许通知，即可收到新空位提醒。'):!m.foreground&&!m.starting?'常驻监测未运行，点「手机提醒」检查后台设置。':m.quiet?(m.chatReady?'夜间不主动推送，已授权的问答仍可使用。':'夜间静默中，可手动刷新。'):''):
 m.running&&m.quiet?'夜间不主动查询或推送，点击刷新可手动查看。':
 !m.bound?'在设置中输入电脑端配对码，即可开启飞书提醒。':
 m.running&&phone?'手机正在监测。请保留后台运行，电脑端无需同时开启。':
 m.running?'关闭标签页后电脑仍会监测，可在设置中退出程序。':'';
 show('notice',!!tip);text('notice',tip);
 let labels={all:'全部',free:'有空位',full:'已满',unknown:'待核实'};
 all('[data-kind]').forEach(b=>{let k=b.dataset.kind;b.innerHTML=labels[k]+' <span>'+(k==='all'?sites.length:n(k))+'</span>';b.classList.toggle('selected',filter===k);});
 let cards=data.filter(x=>filter==='all'||x.kind===filter).map(x=>{
  let {s,r,status,kind}=x,known=kind!=='unknown';
  const tag=known?(kind==='free'?'有空位':'已满'):status==='offline'?'离线':status==='mini'?'仅微信':'待核实';
  const word=known?'<strong>'+r.free+'</strong> / '+r.total+' 空闲':status==='mini'?'去微信查看':status==='offline'?'设备当前离线':stale?'数据已过期':m.busy?'正在查询…':'未取得有效数据';
  const action=phone&&!m.hasLink?'绑定微信':phone?'进微信':'电脑微信';
  const name=esc(s.name);
  const summary=known?'<div class="bar" aria-hidden="true"><b style="width:'+Math.round(r.free/r.total*100)+'%"></b></div>':'';
  return '<article data-station="'+esc(s.id)+'" class="card '+kind+(scoped?' minimode':'')+'"><div class="row"><h3>'+name+'</h3><span class="pill '+kind+'">'+tag+'</span></div><div class="row bottom"><div class="value">'+word+'</div><div class="cardActions"><button class="enter" aria-label="'+esc(s.name)+' · '+action+'" data-open="'+esc(s.id)+'">'+action+'<i>'+icon('arrow')+'</i></button></div></div>'+summary+'</article>';
 }).join('');
 if($('cards').dataset.rendered!==cards){$('cards').innerHTML=cards||'<div class="empty">当前筛选下没有设备</div>';$('cards').dataset.rendered=cards;}
 text('note',phone&&!m.hasLink?'空位数来自车充安。绑定自己的微信入口后，可点「进微信」打开对应设备。':'空位数来自车充安。未核实的设备不计入总数，实际状态以微信充电页为准。');
 show('copy',!scoped&&!!m.hasLink&&(!phone||m.personal));
 if(scoped){
  ['nav','power','filters','edit','copy'].forEach(key=>show(key,false));
  $('cards').classList.add('oneStation');text('quiet','单桩查询');document.title=(sites[0]?.name||'设备查询')+' · 北理充电';text('overviewTitle',sites[0]?.full||'暂未核实该设备');return;
 }
 if(!settingsBuilt)buildSettings(m);
 let events=(m.events||[]).map(e=>'<article class="event"><div class="heading"><b>'+esc(e.title)+'</b><time>'+time(e.time,true)+'</time></div><p>'+esc(e.text)+'</p></article>').join('');
 $('events').innerHTML=events||'<div class="empty">还没有提醒记录</div>';
 text('device',phone?'安卓通用版 · 4.6':'Windows 电脑');
 text('botBadge',m.bound?'已绑定':'待配对');
 text('botExplain',m.bound?'提醒由「北理充电助手」发往你的飞书群。手机与电脑仅需开启一端监测。':phone?'打开电脑端设置查看配对码。配对后手机即可单独运行。':'请在原 Windows 账户下打开，或在下方设置自定义机器人。');
 show('mobilePair',phone&&(!m.bound||!m.hasLink||!m.chatReady));show('desktopPair',!phone&&m.hasPin);
 show('test',m.bound);$('test').disabled=!!m.quiet;text('test',m.quiet?'免打扰中，暂不发送测试':'发送测试消息');
 show('chatPanel',!phone&&m.chatReady);text('chatState',m.chatStatus||'未连接');text('chatSwitch',m.chat?'回答中…':'回答一次');
 show('quit',!phone);
 if(phone)mobileStatus(m);
 text('warning',phone?'监测开启后会尝试在重启时恢复。强行停止、断网或深度休眠可能延迟提醒，请重新打开应用查看后台状态。':'飞书地址由 Windows 当前账户加密保管。关机、睡眠或退出本程序会停止电脑监测和问答。');
}
all('[data-page]').forEach(e=>e.onclick=()=>go(e.dataset.page));
all('[data-kind]').forEach(e=>e.onclick=()=>{filter=e.dataset.kind;render();});
$('refresh').onclick=()=>act(section==='discover'?'discover':'refresh');
$('findAgain').onclick=()=>act('discover');
$('siteQuery').oninput=()=>{favOnly=false;drawDiscovery();};
$('findFree').onclick=()=>{onlyOpen=!onlyOpen;drawDiscovery();};
all('[data-area]').forEach(b=>b.onclick=()=>{favOnly=b.dataset.area==='@';$('siteQuery').value=favOnly?'':b.dataset.area;onlyOpen=false;drawDiscovery();});
$('found').onclick=e=>{
 const open=e.target.closest('[data-launch]');
 if(open){act('open',{id:open.dataset.launch,fresh:true});return;}
 const b=e.target.closest('[data-track]');if(!b||!model)return;
 const id=b.dataset.track,add=!model.cfg.ids.includes(id);
 if(!add&&!confirm('将该设备移出监测列表？'))return;
 act('follow',{id,add});
};
$('power').onclick=()=>{if(!model)return;if(!model.bound)go('settings');else act(model.running?'stop':'start');};
$('edit').onclick=()=>{go('settings');$('devices').scrollIntoView({block:'center'});};
$('copy').onclick=()=>act('copy');
$('pin').onclick=()=>{if($('pinCode').hidden)act('pin');else clearPin();};
$('all').onclick=()=>{all('#choices input').forEach(e=>e.checked=true);};
$('save').onclick=()=>{let ids=all('#choices input:checked').map(b=>b.value);if(!ids.length)return toast('至少选择一台设备');
 if(phone&&model?.personal&&$('useFeishu').checked&&model?.hasLink&&$('hook').value.trim()&&!confirm('更换为其他机器人会断开原群问答和个人微信入口，确定更换？'))return;
 act('save',{ids,feishu:phone&&$('useFeishu').checked,interval:Number($('interval').value),from:$('from').value,to:$('to').value,hook:$('hook').value.trim(),secret:$('secret').value.trim()});};
$('test').onclick=()=>act('test');
$('pair').onclick=()=>act('pair',{pin:$('pairCode').value.trim()});
$('quit').onclick=()=>{if(confirm('退出后，电脑的监测和问答都会停止。确定退出？'))act('quit');};
$('chatSwitch').onclick=()=>act('chatOnce');
if(phone){

 $('monitorInfo').onclick=()=>reveal('phoneHealth');
 $('chatInfo').onclick=()=>reveal(model.chatReady?'phoneAnswer':'channelChoice');
 $('useFeishu').onchange=()=>{
   if($('useFeishu').checked&&!model.hasHook)$('advanced').open=true;
   drawChannel(model);
 };
 $('advanced').ontoggle=()=>{if(model)drawChannel(model);};
 $('saveRoute').onclick=()=>$('save').click();
 $('wxOpen').onclick=()=>act('wechatHome');
 $('wxSave').onclick=()=>{const url=$('wxUrl').value.trim();if(!url)return toast('请粘贴自己的常用设备链接');act('wxOwner',{url});};
 $('wxRemove').onclick=()=>{if(confirm('从本机移除微信入口？空位监测仍会继续。'))act('wxOwner',{url:''});};
 $('botHelp').onclick=()=>act('botHelp');
 $('goFeishu').onclick=()=>act('goFeishu');
 $('phonePower').onclick=()=>act(model.running?'stop':'start');
 $('phoneAuth').onclick=()=>act('authorize');
 $('replyNow').onclick=()=>act('replyNow');
 $('assist').onclick=()=>act('assist');
 $('phoneDisconnect').onclick=()=>act('disconnect');
 $('phoneOptions').onclick=()=>act('options');
 $('recoverWatch').onclick=()=>act('restart');
}
$('cards').onclick=e=>{
 const b=e.target.closest('[data-open]');
 if(!b||!model)return;
 if(phone&&!model.hasLink){reveal('wxPanel');return;}
 act('open',{id:b.dataset.open,fresh:true});
};
window.backView=()=>{if(section!=='overview'){go('overview');return true;}return false;};
window.resumeView=async()=>{
 if(!model||busy)return;
 const stale=section==='overview'&&Date.now()/1000-model.at>45&&(!model.running||phone);
 await act(stale?'refresh':'state');
};
(async()=>{
 let data=await act('state');if(!data)return;
 if((scoped||(!data.running||phone)&&(!data.at||data.now-data.at>45))&&!data.busy)await act('refresh');
})();
setInterval(()=>{if(!document.hidden&&!busy&&!exited)act('state');},4500);
document.addEventListener('visibilitychange',()=>{
 if(document.hidden)clearPin();
 else window.resumeView();
});
