// Production UI on an isolated Android bridge. Never contacts WeChat or Feishu.
const {chromium}=require('playwright-core');
const assert=require('node:assert/strict');
const path=require('node:path'),fs=require('node:fs');
const {pathToFileURL}=require('node:url');
const ui=path.resolve(__dirname,'../app/src/main/assets'),url=pathToFileURL(path.join(ui,'index.html')).href;
const extra='n'+'f'.repeat(20);
const sites=[['dorm1','11 号公寓 · 1 号机','near'],['class1','5 号教学楼 · 1 号机','near'],
 ['canteen','教工食堂','mini'],[extra,'硕博公寓 C 区车棚 2 号机','nearby'],['lab','信息科学实验楼南侧','near']]
 .map(([id,name,source])=>({id,name,full:'北京理工大学'+name,source,total:10}));
const now=Math.floor(Date.now()/1000);
const row=free=>({free,total:10,status:'online'});
const model={cfg:{ids:sites.map(s=>s.id),interval:60,from:'23:00',to:'07:00'},sites,at:now,now,rows:{
 dorm1:row(2),class1:row(0),canteen:{status:'mini'},[extra]:row(10),lab:{status:'offline'}
},running:true,bound:true,foreground:true,quiet:false,assistant:true,hasLink:true,alertsAllowed:true,
  openingIds:['dorm1'],openingPlan:['dorm1'],entry:21,canOpen:true};
async function start(browser,m=model,w=360){
 const p=await browser.newPage({viewport:{width:w,height:827}});
 p.setDefaultTimeout(3000);
 p.on('pageerror',e=>{throw e});
 await p.route(/^https?:/,r=>r.abort());
 await p.addInitScript(data=>{
  window.data=data;window.called=[];
  window.BitNative={call(n,cmd,str){
   if(cmd!=='state')window.called.push([cmd,JSON.parse(str)]);
   queueMicrotask(()=>window.receive(n,JSON.parse(JSON.stringify(window.data))));
  }};
 },m);
 await p.goto(url);await p.locator('article.card').first().waitFor();
 return p;
}
(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROME||undefined,headless:true,args:['--disable-background-networking']});
 try{
  const p=await start(browser);
  await p.waitForTimeout(900);
  assert.deepEqual(await p.evaluate(()=>window.called),[],'旧版自动查号配置不能在启动时触发微信');
  await p.locator('#refresh').click();
  await p.waitForTimeout(800);
  await p.evaluate(()=>window.resumeView());
  assert.deepEqual(await p.evaluate(()=>window.called.map(x=>x[0])),['refresh'],'刷新和返回首页都不调起微信');
  assert.doesNotMatch(await p.locator('body').innerText(),/查号|查编号|批量核实|更新编号|粘贴微信页|只读助手|号全部可用/);
  assert.equal(await p.locator('#free').innerText(),'12');
  assert.match(await p.locator('#summary').innerText(),/已核实 3\/5 台/);
  assert.match(await p.locator('[data-station="dorm1"]').innerText(),/2\s*\/\s*10\s*空闲/);
  assert.match(await p.locator('[data-station="canteen"]').innerText(),/微信/);
  assert.doesNotMatch(await p.locator('[data-station="canteen"]').innerText(),/已满|0\s*\//);
  for(const id of ['dorm1','class1','canteen',extra]){
   await p.locator('button.enter[data-open="'+id+'"]').click();
   assert.deepEqual(await p.evaluate(()=>window.called.at(-1)),['open',{id,fresh:true}]);
  }
  await p.close();
  console.log('PASS 常规、已满、无公开计数及新增桩，显式微信入口，旧自动查号配置');
  for(const w of [320,390,432]){
   const q=await start(browser,{...model,hasLink:false,assistant:false,openingPrompt:true},w);
   await q.locator('.card button.enter').first().click();
   assert.equal(await q.locator('#wxPanel').isVisible(),true);
   assert.equal(await q.locator('#assistBlock').isVisible(),false);
   await q.getByRole('button',{name:'看空位',exact:true}).click();
   await q.locator('[data-kind="free"]').click();
   assert.equal(await q.locator('article.card').count(),2);
   assert.equal(await q.evaluate(()=>document.documentElement.scrollWidth>window.innerWidth),false);
   await q.locator('[data-kind="unknown"]').click();
   assert.equal(await q.locator('article.card').count(),2);
   await q.evaluate(async()=>{window.data.at=window.data.now-600;await window.resumeView()});
   assert.equal(await q.locator('#free').innerText(),'–');
   assert.equal(await q.evaluate(()=>window.called.some(c=>c[0]==='open'||c[0]==='sync')),false);
   await q.close();
  }
  const joined=await start(browser,{...model,personal:true,useFeishu:true,chatReady:true,hasHook:true,mobileChat:{active:true}});
  await joined.locator('#chatInfo').click();
  assert.equal(await joined.locator('#phoneAnswer').isVisible(),true);
  assert.equal(await joined.locator('#assistBlock').isVisible(),true);
  assert.match(await joined.locator('#assistBlock').innerText(),/飞书/);
  await joined.close();
  console.log('PASS 绑定入口、未核实、超时隐藏、飞书问答开关及 320/390/432 像素');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
