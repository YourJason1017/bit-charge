// Test the actual service code using an in-memory SQLite database and local OS doubles.
// No network, real account, device stores, or notification endpoints are used.
import { strict as assert } from 'node:assert'
import { createHash, createHmac } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import { DatabaseSync } from 'node:sqlite'
import { runInNewContext } from 'node:vm'

const root = new URL('../entry/src/main/', import.meta.url)
const sources = ['core/Campus', 'core/Links', 'services/PrivateSettings', 'services/Transport', 'services/Monitor']
const code = sources.map(name => {
  const src = readFileSync(new URL('ets/'+name+'.ets', root), 'utf8')
  return stripTypeScriptTypes(src.replace(/^import .*;$/gm, '').replace(/^export /gm, ''))
}).join('\n')
const db = new DatabaseSync(':memory:')
const store = {
  executeSql(sql,args=[]) { db.prepare(sql).run(...args) },
  executeSync(sql,args=[]) { return db.prepare(sql).run(...args).changes },
  querySqlSync(sql) {
    const row = db.prepare(sql).get()
    return {goToFirstRow: () => !!row, getString: () => row.data, close() {}}
  },
  beginTransaction() {db.exec('BEGIN IMMEDIATE')},
  rollBack() {db.exec('ROLLBACK')},
  commit() {db.exec('COMMIT')}
}
const records = new Map()
const assets = {
  Tag: {ALIAS:1,SECRET:2,RETURN_TYPE:3,ACCESSIBILITY:4,CONFLICT_RESOLUTION:5},
  Accessibility: {DEVICE_UNLOCKED:2,DEVICE_FIRST_UNLOCKED:1},
  ReturnType: {ALL:0,ATTRIBUTES:1}, ConflictResolution: {OVERWRITE:0},
  add: q => records.set(q.get(1).toString(),q),
  remove: q => records.delete(q.get(1).toString()),
  query(q) {
    const r = records.get(q.get(1).toString())
    if (!r) throw new Error('not found')
    return [r]
  }
}
const calls = []
const osAlerts = []
const at = Date.parse('2026-02-16T08:00:00+08:00')
let now = at
let jobs = []
let failLocal = false
let failGroup = false
let free = 3
let taps = 0
const hash = s => createHash('sha256').update(s).digest('hex')
const site = { id:'test', name:'11 号公寓', full:'理工大学学生公寓11号楼', source:'near', hash:hash('demo'), total:10 }
const context = {resourceManager:{ getRawFileContentSync: () => Buffer.from(JSON.stringify([site])) }}
const owner = 'trial-local-user'
const hook = 'https://open.feishu.cn/open-apis/bot/v2/hook/'+'h'.repeat(20)
const secret = 'test-only'
const remote = {
  Request: class {
    constructor(address,method,headers,body,cookies) {
      Object.assign(this,{address,method,headers,body,cookies})
    }
  },
  createSession(options) {
    assert.equal(options.requestConfiguration.transfer.autoRedirect,false)
    return {
      close() {},
      fetch(req) {
        const url = new URL(req.address)
        calls.push(req)
        let response
        let cookies = []
        if (req.address === hook) {
          assert.equal(req.cookies,undefined)
          response = {code:failGroup ? 1 : 0}
        } else {
          assert.equal(url.origin,'https://wx.99cda.com')
          switch(url.pathname.split('/').at(-1)) {
          case 'getNearDevice.do':
            assert.equal(req.method,'POST')
            response = {returnCode:200, deviceList:[{GID:'demo', deviceName:site.full, operatorId:100664,
              allChannel:10, freeChannel:free, deviceStatus:'在线'}]}
            break
          case 'deviceStorePage.do':
            taps++
            response='entry'
            cookies=[{name:'session',value:'local'},{name:'missing'},{name:'invalid',value:'bad;cookie'}]
            break
          case 'lastDeviceList.do':
            assert.deepEqual(Object.keys(req.cookies),['session'])
            assert.equal(req.cookies.session, 'local')
            response=[]
            break
          case 'chargingBike.do':
            assert.equal(url.searchParams.get('GID'),'demo')
            response='path:"pages/startCharging/startCharging",query:"GID=demo&wechatNo='+owner+'",envVersion:"trial" generateScheme.do'
            break
          case 'generateScheme.do':
            assert.ok(req.body.endsWith('envVersion=release'))
            response={code:0,data:'weixin://dl/business/?t=localDemo'}
            break
          default: throw new Error('unexpected route')
          }
        }
        return {statusCode:200, cookies, toString:() => typeof response==='string'? response: JSON.stringify(response)}
      }
    }
  }
}
const api = runInNewContext(code + '\n;({ Monitor,scheduler,savePrivate,readPrivate,forgetPrivate,present,ROBOT,WECHAT,nearby,launch,BASE })', {
  Date: class extends Date { static now() {return now} },
  asset:assets, buffer:{from:(x,enc)=> Buffer.from(Uint8Array.from(Buffer.from(x,enc)).buffer)},
  rcp:remote,
  relationalStore: {getRdbStore: () => store, SecurityLevel:{S2:2}},
  notificationManager: {
    ContentType:{NOTIFICATION_CONTENT_BASIC_TEXT:1},
    publish(n) { if (failLocal) throw new Error('disabled'); osAlerts.push(n) }
  },
  workScheduler: {
    NetworkType:{NETWORK_TYPE_ANY:1}, obtainAllWorks:()=>jobs,
    startWork(work) {jobs.push(work)}, stopWork(work,cancel) {if(cancel)jobs=jobs.filter(j=>j.workId!==work.workId)}
  },
  cryptoFramework: {
    createMd() {
      const hasher = createHash('sha256')
      return { updateSync(x){hasher.update(x.data)}, digestSync(){return {data:hasher.digest()}} }
    },
    createSymKeyGenerator:()=>({convertKeySync:key=>key}),
    createMac() {
      let key
      return {initSync: k=>{key=k.data}, doFinalSync:()=>({data:createHmac('sha256',key).digest()})}
    }
  }
})
assert.equal(await api.scheduler(true),true)
await api.scheduler(true)
assert.equal(jobs.length,1)
assert.equal(jobs[0].repeatCycleTime,7200000)
await api.scheduler(false)
assert.equal(jobs.length,0)
const ui = await api.Monitor.open(context)
const worker = await api.Monitor.open(context)
const group = () => calls.filter(q=>q.address===hook)
const run = async () => {
  now+=60000
  await ui.notify(await api.nearby([site]),false,()=>true)
}
await worker.background(()=>true)
assert.equal(calls.length,0)
ui.save({watched:[site],enabled:true,feishu:false})
await run()
assert.equal(osAlerts.length,1)
assert.equal(group().length,0)
await worker.background(()=>true)
assert.equal(calls.length,1)
assert.equal(await api.present(api.ROBOT),false)
await api.savePrivate(api.ROBOT,JSON.stringify({hook,secret}))
ui.save({watched:[site],enabled:true,feishu:true})
failGroup = true
assert.match(await ui.notify(await api.nearby([site]),false,()=>true),/^$/)
await run()
assert.equal(group().length,1)
assert.equal(osAlerts.length,1)
failGroup=false
await run()
assert.equal(group().length,2)
const sent=JSON.parse(group()[1].body)
assert.equal(sent.sign,createHmac('sha256',sent.timestamp+'\n'+secret).digest('base64'))
assert.ok(sent.content.text.includes('3/10') && !sent.content.text.includes('http'))
free=0
await run()
free=2
now+=7200000
failLocal=true
await worker.background(()=>true)
assert.equal(group().length,3)
assert.equal(osAlerts.length,1)
failLocal=false
await run()
assert.equal(osAlerts.length,2)
assert.equal(group().length,3)
await run()
assert.equal(osAlerts.length,2)
assert.equal(taps,0)
assert.ok(!JSON.stringify(ui.read()).includes(hook))
const count=calls.length
now=Date.parse('2026-02-16T23:00:00+08:00')
await worker.background(()=>true)
assert.equal(calls.length,count)
await api.savePrivate(api.WECHAT,api.BASE+'deviceStorePage.do?openId='+owner)
assert.equal(await api.launch(site),'weixin://dl/business/?t=localDemo')
assert.equal(taps,1)
await api.forgetPrivate(api.WECHAT)
await assert.rejects(api.launch(site))
assert.equal(taps,1)
db.close()
console.log('OK · foreground, scheduler, SQLite, local and group retry, mock WeChat handoff')
