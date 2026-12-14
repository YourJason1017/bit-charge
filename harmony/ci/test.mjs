// Run the pure logic from the actual ArkTS source, with no device or credentials.
import { strict as assert } from 'node:assert'
import { readFileSync } from 'node:fs'
import { createHash } from 'node:crypto'
import { stripTypeScriptTypes } from 'node:module'
const root = new URL('../entry/src/main/', import.meta.url)
async function load(name) {
  const source = readFileSync(new URL('ets/core/' + name + '.ets', root), 'utf8')
  const code = stripTypeScriptTypes(source)
  return import('data:text/javascript;base64,' + Buffer.from(code).toString('base64'))
}
const campus = await load('Campus')
const links = await load('Links')
const known = JSON.parse(readFileSync(new URL('resources/rawfile/stations.json', root)))
const sha = text => createHash('sha256').update(text).digest('hex')
const at = Date.parse('2026-01-02T07:00:00+08:00')
const later = at + 60000
assert.equal(known.length, 9)
assert.ok(known.every(s => campus.allowed(s.full) && /^[0-9a-f]{64}$/.test(s.hash)))
assert.equal(new Set(known.map(s => s.hash)).size, known.length)
assert.equal(known.filter(s => campus.matches(s, '十一号楼')).length, 2)
assert.equal(known.filter(s => campus.matches(s, '五教')).length, 4)
for (const name of ['理工大学硕博公寓C区车棚2号机', '北京理工大学新1宿舍楼1号机']) assert.ok(campus.allowed(name))
for (const name of ['理工大学家属区5号教学楼', '理工大学校外食堂', '北京大学5号教学楼',
  '理工大学学生公寓停用', '理工大学食堂\n', '北京理工大学食堂@', '理工大学学生公寓社区']) assert.equal(campus.allowed(name), false)
const device = {
  GID: 'demo_1', operatorId: 100664, deviceName: known[0].full, deviceStatus: '在线', allChannel: '10', freeChannel: 2
}
const other = { ...device, GID: 'demo_2', deviceName: '理工大学硕博公寓C区车棚2号机', freeChannel: 3 }
const built = [{ ...known[0], hash: sha(device.GID) }, known[1]]
const parse = devices => campus.parseFeed(JSON.stringify({returnCode:'200',deviceList:devices}), built, sha, at)
const report = parse([device, other, {...other, GID:'away', deviceName:'理工大学家属区学生公寓'}])
assert.equal(report.gids.get(built[0].id), device.GID)
assert.equal(report.rows[1].free, campus.UNKNOWN)
assert.deepEqual(campus.totals(report.rows), {checked:2, available:2, free:5})
assert.ok(!JSON.stringify(report.rows).includes(device.GID))
for (const change of [{allChannel: 9}, {freeChannel: 11}, {freeChannel: true}, {freeChannel: 3.5},
  {freeChannel: null}, {freeChannel: -1}, {operatorId: 33}, {deviceStatus:'维修'}, {GID:'fake'},
  {deviceName: '理工大学校医院'}, {GID:null}, {freeChannel: ' 2'}]) {
  assert.throws(() => parse([{...device, ...change}]))
}
assert.throws(() => parse([device, device]))
assert.throws(() => parse([device, {...device,GID:'other'}]))
assert.throws(() => parse([device, {...other,GID:device.GID}]))
assert.throws(() => parse([]))
assert.throws(() => campus.parseFeed('{"returnCode":400,"deviceList":[]}',built,sha,at))
assert.throws(() => campus.parseFeed(' '.repeat(524289),built,sha,at))
const offline = parse([{...device, deviceStatus:'离线'}]).rows
assert.equal(offline[0].free, campus.OFFLINE)
assert.equal(campus.totals(offline).checked, 0)
const full = parse([{...device, freeChannel:'0'}]).rows
assert.equal(campus.totals(full).checked, 1)
assert.equal(campus.totals(full).available, 0)
assert.ok(campus.fresh(at, at + 120000))
assert.ok(!campus.fresh(at, at + 120001) && !campus.fresh(at, at - 1))
console.log('OK · campus, search aliases, identities, counts, rejected input, freshness')
const local = {day:'', delivered:[]}
const robot = {day:'', delivered:[]}
const watch = report.rows.slice(0, 2)
const hits = campus.plan(watch, local, at)
assert.equal(hits.length, 1)
assert.equal(campus.plan(watch, local, later).length, 1)
campus.acknowledge(local, hits)
assert.equal(campus.plan(watch, local, later).length, 0)
assert.equal(campus.plan(watch, robot, later).length, 1)
assert.equal(campus.plan(offline, local, later).length, 0)
assert.equal(campus.plan(watch, local, later).length, 0)
assert.equal(campus.plan(full, local, later).length, 0)
assert.equal(campus.plan(watch, local, later).length, 1)
campus.acknowledge(local, hits)
assert.equal(campus.clock(at), '07:00')
assert.ok(campus.quiet(at-1) && !campus.quiet(at))
assert.ok(!campus.quiet(at+16*3600000-1) && campus.quiet(at+16*3600000))
assert.equal(campus.plan(watch, robot, at+16*3600000).length, 0)
assert.equal(campus.plan(watch, local, at+86400000).length, 1)
assert.ok(!campus.detail(hits,5).includes('GID'))
console.log('OK · quiet hours, retry, independent delivery, deduplication, recovery')
const owner = 'local-test-owner'
const entry = links.BASE + 'deviceStorePage.do?openId=' + owner
assert.equal(links.ownEntry(entry.replace('https:', 'http:')+'#wechat_redirect'), entry)
for (const address of [entry+'&next=1',entry.replace('.com/', '.com.example/'),entry.replace('wx.', 'me@wx.')])
  assert.throws(() => links.ownEntry(address))
const page = 'path:"pages/startCharging/startCharging",query:"GID=demo_1&wechatNo='+owner+'",envVersion:"trial" generateScheme.do'
assert.ok(links.launchForm(page, device.GID, owner).endsWith('&envVersion=release'))
for (const invalid of [page.replace('demo_1','demo_2'),page.replace(owner,'other'),page.replace('GID','GID=demo_1&GID'),
  page.replace('startCharging','payment'),page.replace('generateScheme','other')])
  assert.throws(() => links.launchForm(invalid,device.GID,owner))
assert.match(links.business('weixin://dl/business/?t=mockTest'),/mockTest$/)
assert.throws(() => links.business('weixin://dl/business/?t=mockTest&x=1'))
const hook = 'https://open.feishu.cn/open-apis/bot/v2/hook/' + 'x'.repeat(24)
assert.ok(links.validRobot(hook))
assert.ok(!links.validRobot(hook+'?ref=1') && !links.validRobot(hook.replace('cn/', 'cn.example/')))
console.log('OK · owner, device and URL validation. No network access.')
