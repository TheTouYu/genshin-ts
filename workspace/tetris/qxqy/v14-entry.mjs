// Real clients, a deterministic relay and room frames. This does not execute server graphs.
import assert from 'node:assert/strict'
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs'
import { resolve, dirname } from 'node:path'
import { pathToFileURL, fileURLToPath } from 'node:url'
import { moduleFingerprint } from './buildtag.mjs'
const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const sim = process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator'
const fromSim = path => import(pathToFileURL(resolve(sim, 'studio', path)).href)
const {createStudio} = await fromSim('index.js')
const {flattenScenePaint,renderPaintPng} = await fromSim('host-png.js')
const {sharedImageAssets} = await fromSim('host/image-assets.js')
// --dock builds from Lua in memory; no dependency on yesterday's simulator save or device package.
const testDock = process.argv.includes('--dock')
const multi = process.argv.includes('--multi')
assert(!(testDock && multi), 'Use --dock or --multi separately')
let save
if (testDock) {
  process.env.QXQY_SIMULATOR = sim
  const {buildStudio} = await import('./build.mjs')
  save = JSON.parse(Buffer.from(buildStudio().studio.exportData('save').data,'base64').toString('utf8'))
} else save = JSON.parse(readFileSync(resolve(root, 'tetris.save.json'),'utf8'))
const dir = process.argv.find(arg=>arg.startsWith('--out='))?.slice(6)
const out = dir ? resolve(dir) : testDock ? null : resolve(root, 'docs/v14-run')
if (out) mkdirSync(out, {recursive:true})
const pictures = []
const {fp} = moduleFingerprint(root)
const flat = list => list.flatMap(node=>[node, ...flat(node.children||[])])
const packetName = 'tetris_mp_msg'
const client = (id, canvasId) => {
  const c = createStudio(save, {workspacePath:root})
  c.playStart({canvasId})
  c.playServerSet('PlayerSelf', 'tetris_lobby_me', id)
  c.playServerSet('PlayerSelf', 'tetris_seat', id)
  let cursor = 0
  const step = (n=1) => {
    for (let i = 0; i < n; ++i) c.playStep(1/30, {observe:false})
  }
  const logs = () => c.playGet().logs.map(l=>l.text)
  const scene = () => c.playGet({view:true}).scene.nodes
  const controls = () => flat(c.playGet({inspect:true}).tree || [])
  const send = data => c.playServerSend(packetName,data)
  const recv = () => {
    const messages=[]
    for (const p of c.playGet().server.inbound) {
      if (p.id<=cursor) continue
      cursor=p.id
      if (p.name===packetName) messages.push(p.values.map(Number))
    }
    return messages
  }
  const key = i => {
    const k = 'KeyboardCraftspersonKey'+i
    c.playKey(k+'Down', {observe:false})
    step()
    c.playKey(k+'Up', {observe:false})
    step()
  }
  const click = name => {
    const ctl = controls().find(n=>n.name === name)
    assert(ctl?.box, name+' missing '+controls().filter(n=>/Hit/.test(n.name)).map(n=>n.name).slice(-20))
    const b=ctl.box
    for (const evt of ['move','down','up']) {
      c.playPointer(evt, b.left+b.width/2, b.bottom+b.height/2, {observe:false})
      step()
    }
    step(2)
  }
  const check = () => {
    const bad = logs().filter(x=>/error|exception|stack traceback|attempt to |module FAIL|session fail|invalid argument/i.test(x))
    assert.deepEqual(bad, [])
  }
  const shot = label => {
    check()
    const v = c.playGet({view:true})
    const file = `${label}-${canvasId}.png`
    if (out) {
      const paint = flattenScenePaint(v.scene)
      const img = renderPaintPng(paint, v.canvasWidth, v.canvasHeight, sharedImageAssets())
      writeFileSync(resolve(out,file), Buffer.from(img.data,'base64'))
    }
    const clipped = v.scene.nodes.filter(n=>n.text && n.textLayout?.fits===false).map(n=>n.name)
    pictures.push({file,id,fp,clipped,controls:controls().length})
    console.log(out ? file : `${label}-${canvasId}`, clipped, controls().length)
  }
  step(42)
  assert(logs().some(l=>l.includes('fp='+fp)), 'Rebuild the simulator save from these sources')
  check()
  return {id,c,step,logs,scene,controls,send,recv,key,click,shot,check}
}
const keys=[41,38,39,36,37,41,14,12]
const actions=['hard','left','right','rot','soft','hard','hold','skill1']
let version=0
function frame(clients,{players=[],mode=0,stage=0,round=1,watch=[],left=60,ready=0,mask=0,timeout=0}) {
  const pack = (arr,bits) => arr.reduce((w,p,i)=> w | (p << (i*bits)),0)
  const members = clients.map(({id})=>id | ((players.includes(id)?2:watch.includes(id)?3:0)<<5))
  const meta=(players.length?1:0) | round<<5 | stage<<10 | mode<<13 | (players[0]||0)<<14 | left<<19 | timeout<<25
  const counts=players.length<<8 | watch.length<<12 | members.length<<17
  version++
  for (const x of clients) {
    x.send([0,0,60,version,meta,counts,ready,0,0,0])
    x.send([0,0,61,version,pack(players.slice(0,6),5), pack(players.slice(6),5),0,0,0,0])
    x.send([0,0,62,version,pack(members.slice(0,4),7),pack(members.slice(4,8),7),0,0,0,0])
    x.send([0,0,63,version,0,0,0,mask,0,0])
    x.step(2)
    x.check()
  }
}
const has = (x,s) => x.scene().some(n=>n.text?.includes(s))
if (testDock) {
  // 3740 rec1890: members P1/P5 online (641), no match and no participants yet.
  for (const [id,canvas] of [[1,'pc-16-9'],[5,'mobile-16-9']]) {
    const x = client(id,canvas)
    if (id === 1) {
      // Session 1 started with one member. Keep the window open as P5 arrives.
      frame([x],{})
      x.click('dockHit2')
      assert(has(x,'P1') && !has(x,'P5') && !has(x,'当前只有你一人'))
    }
    for (const [kind,b,c] of [[60,0,262144],[61,0,0],[62,641,0],[63,0,0]]) {
      x.send([0,0,kind,7,b,c,0,0,0,0])
    }
    x.step(2)
    if (id === 5) x.click('dockHit2')
    x.shot('dock-two')
    assert(!x.logs().some(l=>/pad note open which=solo|lobby open stage=/.test(l)),
      'v14 dock incorrectly opened the legacy solo preview')
    for (const pid of [1,5]) assert(has(x,`P${pid}`), `missing P${pid} on ${canvas}`)
    const invites = x.controls().filter(n=>/^roomHit\.roomMemInv\d+Hit$/.test(n.name))
    assert.equal(invites.length,1,'only the other member can be invited')
    x.click('roomHit.roomCloseHit')
    assert(!has(x,'多人房间') && x.controls().some(n=>n.name==='dockHit2'))
    x.click('dockHit2')
    assert(has(x,'P1') && has(x,'P5'), 'reopen keeps the current roster')
    x.click(invites[0].name)
    const sent = x.recv()
    assert(!sent.some(p=>p[2]===40), 'no empty nickname broadcasts')
    assert(sent.some(p=>p[0]===id && p[2]===58 && p[3]===7), 'snapshot acknowledged')
    assert.deepEqual(sent.filter(p=>[42,45].includes(p[2])).map(p=>p.slice(2,5)),
      [[42,0,0],[45,1,id===1?5:1]],'open, then invite exactly the other member')
    x.check()
    x.c.playStop()
  }
} else if (!multi) {
  for (const canvas of ['pc-16-9','mobile-16-9','pc-21-9']) {
    const x=client(1,canvas)
    x.shot('home')
    x.click('menuZone1')
    x.step(18)
    x.shot('guide')
    assert(has(x,'教学清单'))
    assert(has(x,'首次不可跳过') && !x.controls().some(n=>n.name==='guideBtnRow2Hit'))
    if(canvas.startsWith('mobile')) for (const a of actions) x.click('guideHitPad'+a)
    else keys.forEach(x.key)
    x.shot('free')
    assert(has(x,'自由练习'), x.logs().slice(-14).join(' / '))
    x.click('guideBtnPrimaryHit')
    x.shot('casual')
    assert(x.logs().includes('guide stage=1'))
    x.c.playStop()
  }
  const unlocked=client(1,'pc-16-9')
  frame([unlocked],{mask:1})
  unlocked.click('menuZone2')
  unlocked.step(18)
  assert(has(unlocked,'自由练习'),unlocked.logs().slice(-10).join('/'))
  unlocked.shot('unlocked-ai')
  unlocked.c.playStop()
}

if (multi) {
  const all = [1,2,3,4,5,6,7,8]
  const clients=all.map(id=>client(id,id===2 || id===4?'mobile-16-9':id===3?'pc-21-9':'pc-16-9'))
  const [a,b,h,r]=clients
  const six=all.slice(2)
  const part={players:six,watch:[2],mode:1}
  frame(clients,{...part,stage:1})
  h.shot('team')
  assert(!has(a,'准备'), 'A nonparticipant stays at home')
  a.key(1);a.step(20);keys.forEach(a.key)
  a.click('guideBtnPrimaryHit')
  assert(a.logs().includes('guide stage=1'))
  frame(clients,{...part,stage:2,left:9})
  h.shot('gate')
  r.shot('rotate')
  for (const who of six) {
    const x=clients[who-1]
    const role = (who-3)%3
    const sequence = role===2 ? keys : role===1 ? [36,14,12] : [38,39,37,41]
    sequence.forEach(x.key)
    assert(has(x,'自由练习'), x.logs().slice(-16).join(' / '))
    x.click('guideBtnPrimaryHit')
    assert(x.recv().some(p=>p[2]===48),`P${who} ready`)
  }
  frame(clients,{...part,stage:2,left:5,ready:4})
  h.shot('waiting')
  const relay = (p,watch=[])=>{
    const delivered = []
    const host = clients[p[0]-1]
    const audience = [...p,...watch]
    for(const x of clients){
      for(const v of x.recv()){
        const [from,seq,k,...args]=v
        if (k===30 || k===31) host.send(v)
        if (k===32 || k===33 || k===36) for(const id of audience) if(id!==from) clients[id-1].send(v)
        if(k===53 || k===54) for(const id of audience) {
          if(id===from)continue
          if(k===53 && (!p.includes(id) || (p.indexOf(id)<p.length/2)!==(p.indexOf(from)<p.length/2))) continue
          clients[id-1].send([0,seq,k===53?69:70,from,...args.slice(0,6)])
        }
        delivered.push(v)
      }
    }
    clients.forEach(x=>x.step())
    return delivered
  }
  const run = (players,mode,round,watch=[])=>{
    frame(clients,{players,watch,mode,stage:3,round})
    const packets = []
    for(let i=0;i<12;i++) packets.push(...relay(players,watch))
    const host=clients[players[0]-1]
    assert(packets.some(v=>v[2]===32 && v[0]===host.id),host.logs().slice(-15).join(' / '))
    for(const id of [...players,...watch]) {
      const x=clients[id-1]
      x.check()
      assert(x.scene().some(n=>n.name==='arenaBg'),x.logs().slice(-13).join(' / '))
    }
    for (const id of players.slice(1)) {
      const index = players.indexOf(id)
      const off = mode===1 ? index%(players.length/2) : index
      clients[id-1].key(off%2 ? 36 : 38)
    }
    const commands=relay(players,watch).filter(v=>v[2]===30)
    for(const id of players.slice(1)) assert(commands.some(v=>v[0]===id),`P${id} round ${round}: missing input`)
    console.log('round',round,players.length,'players mode',mode,packets.length,'packets')
  }
  run(six,1,1,[2])
  h.shot('match')
  b.shot('watch')
  r.shot('mate')
  b.key(41);r.key(36)
  h.click('arenaMarkHit');h.click('arenaMarkHitC4')
  b.click('socChipHit1')
  const sent=relay(six,[2])
  assert(sent.some(v=>v[2]===30 && v[0]===4),'rotation input')
  assert(!sent.some(v=>v[2]===30 && v[0]===2),'watcher cannot play')
  assert(sent.some(v=>v[2]===53 && v[0]===3),'mark')
  assert(sent.some(v=>v[2]===54 && v[0]===2),'encouragement')
  r.step(2)
  r.shot('social')
  const marker=x=>x.scene().some(n=>n.name.startsWith('socMark3_'))
  assert(marker(r) && has(r,'稳住'), 'ally sees marker and encouragement')
  for (const x of [b,clients[5]]) {
    x.send([3,1,69,3,1,4,0,1,0,0])
    x.step(2)
    assert(!marker(x),'opponent or watcher saw marker')
  }
  frame(clients,{...part,stage:4})
  for (const id of six) assert(clients[id-1].recv().some(v=>v[2]===38 && v[5]===1),`P${id} unlock`)
  h.shot('result')
  frame(clients,{...part,stage:2,round:2,mode:0,mask:7})
  run(six,0,2,[2])
  h.shot('coop6')
  frame(clients,{...part,stage:4,round:2,mode:0})
  frame(clients,{})
  a.send([0,0,64,1,3,0,1,30,0,0]);a.step(3)
  a.shot('invited')
  const localBoard = () => a.scene().filter(n=>/^cell[0-9]+$/.test(n.name)).map(n=>[n.name,n.imageColor]).sort()
  const saved=localBoard()
  assert.equal(saved.length,200)
  a.click('roomHit.soloAcceptHit')
  assert(a.recv().some(v=>v[2]===46 && v[4]===1))
  for(const [round,mode] of [[3,0],[4,1]]) {
    frame(clients,{players:all,stage:1,mode,round})
    frame(clients,{players:all,stage:2,mode,round,mask:7})
    run(all,mode,round)
    a.shot(mode?'pvp8':'coop8')
    frame(clients,{players:all,stage:4,mode,round})
  }
  frame(clients,{})
  a.shot('room')
  a.click('roomHit.roomCloseHit')
  a.shot('restored')
  assert.deepEqual(localBoard(),saved)
  assert(!a.scene().some(n=>n.name.startsWith('arena')||n.name.startsWith('p2cell')))
  frame(clients,{...part,stage:2,round:5,left:2})
  frame(clients,{timeout:1})
  h.shot('timeout')
  h.step(65)
  h.shot('after-timeout')
  for(const x of clients) x.c.playStop()
}
if (out) writeFileSync(resolve(out,testDock?'dock.json':multi?'multi.json':'solo.json'), JSON.stringify({fp,pictures},null,2))
assert.deepEqual(pictures.filter(p=>p.clipped.length),[])
console.log('v14 client checks passed',fp,pictures.length)
