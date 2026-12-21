// Real clients, a deterministic relay and room frames. This does not execute server graphs.
import assert from 'node:assert/strict'
import { createRequire } from 'node:module'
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
// Room and match checks must exercise the same sources, not yesterday's simulator save.
const testDock = process.argv.includes('--dock')
const multi = process.argv.includes('--multi')
const ux = process.argv.includes('--ux')
const practice = process.argv.includes('--practice')
const freshSolo = process.argv.includes('--solo')
const mirror = process.argv.includes('--mirror')
const endless = process.argv.includes('--endless')
const signals = process.argv.includes('--signals')
const quick = process.argv.includes('--quick')
const scenarios = [quick,testDock,multi,ux,practice,freshSolo,mirror,endless,signals]
assert(scenarios.filter(Boolean).length <= 1, 'Use one scenario at a time')
let save
if (scenarios.some(Boolean)) {
  process.env.QXQY_SIMULATOR = sim
  const {buildStudio} = await import('./build.mjs')
  save = JSON.parse(Buffer.from(buildStudio().studio.exportData('save').data,'base64').toString('utf8'))
} else save = JSON.parse(readFileSync(resolve(root, 'tetris.save.json'),'utf8'))
const dir = process.argv.find(arg=>arg.startsWith('--out='))?.slice(6)
const out = dir ? resolve(dir) : quick || testDock || ux || practice || freshSolo || mirror || endless || signals ? null : resolve(root, 'docs/v14-run')
if (out) mkdirSync(out, {recursive:true})
const pictures = [], renderShots = []
const {fp} = moduleFingerprint(root)
const flat = list => list.flatMap(node=>[node, ...flat(node.children||[])])
// Official chat itself is absent from the simulator. Test the *final composited*
// client scene, including parked legacy UI, and its cursor tree separately.
async function checkChat(paint,width,height,tables,cursors,probe) {
  const {createCanvas,loadImage}=createRequire(resolve(sim,'studio/host-png.js'))('@napi-rs/canvas')
  const s=Math.min(width/1600,height/900)
  // Exclude only the anti-aliased edge of the frame.
  const w=Math.floor(356*s),h=Math.floor(150*s)
  // Device 3769: a 2013.33 × 900 UI on a 2560 × 1080 display. Project
  // beyond both edges without stretching the UI to the window.
  const extra=probe?Math.ceil(height/15):0
  const scene=extra?paint.map(p=>({...p,matrix:{...p.matrix,tx:p.matrix.tx+extra}})):paint
  const image=renderPaintPng(scene,width+2*extra,height,{...tables,background:'transparent'})
  const png=await loadImage(Buffer.from(image.data,'base64'))
  const ctx=createCanvas(w,h).getContext('2d')
  ctx.drawImage(png,extra,height-h,w,h,0,0,w,h)
  const data=ctx.getImageData(0,0,w,h).data
  let pixels=0
  for(let i=3;i<data.length;i+=4)if(data[i])pixels++
  const hits=cursors.filter(n=>n.box&&n.visible!==false&&n.box.left<w&&n.box.bottom<h
    &&n.box.left+n.box.width>0&&n.box.bottom+n.box.height>0).map(n=>n.name)
  const result={w,h,pixels,hits}
  if(probe){
    const strip=createCanvas(extra,height).getContext('2d')
    for(const left of [0,width+extra]){
      strip.clearRect(0,0,extra,height)
      strip.drawImage(png,left,0,extra,height,0,0,extra,height)
      const rgba=strip.getImageData(0,0,extra,height).data
      for(let i=3;i<rgba.length;i+=4)assert.equal(rgba[i],255,probe+' exposed edge '+left)
    }
    const icons=paint.filter(p=>p.imageId===100160)
    assert.equal(icons.length,1,probe+' chat sprites')
    const icon=icons[0],plate=paint.find(p=>p.name==='chatPlate')
    assert(plate && paint.indexOf(plate)<paint.indexOf(icon))
    assert.equal(icon.name,'chatIcon')
    const {tx:x,ty:y}=icon.matrix
    const touch=probe.startsWith('mobile-'),scale=s*(touch?1.25:1)
    const near=(a,b)=>assert(Math.abs(a-b)<.1,probe+' chat '+a+' vs '+b)
    near(x,49*scale);near(y,(touch?60:34)*scale)
    near(x,plate.matrix.tx);near(y,plate.matrix.ty)
    near(icon.sourceWidth,32*scale);near(icon.sourceHeight,32*scale)
    // Verify contrast in the composited image, even if a later sibling was added.
    const side=Math.floor(30*scale)
    const rgb=ctx.getImageData(Math.round(x-side/2),Math.round(h-y-side/2),side,side).data
    let ink=0,white=0
    for(let i=0;i<rgb.length;i+=4){
      if(rgb[i]<110&&rgb[i+1]<170&&rgb[i+2]<170)ink++
      if(Math.min(rgb[i],rgb[i+1],rgb[i+2])>236)white++
    }
    assert(Math.min(ink,white)>side*side*.13,probe+' chat contrast')
    result.icon={x,y,side:icon.sourceWidth,ink,white}
    result.extra=extra
  }
  return result
}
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
  const click = (name, afterDown) => {
    const ctl = controls().find(n=>n.name === name)
    assert(ctl?.box, name+' missing '+controls().filter(n=>/Hit/.test(n.name)).map(n=>n.name).slice(-20))
    const b=ctl.box
    for (const evt of ['move','down','up']) {
      c.playPointer(evt, b.left+b.width/2, b.bottom+b.height/2, {observe:false})
      step()
      if (evt==='down' && afterDown) afterDown()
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
    const record={file,id,fp}
    if (out) {
      const cursors=controls().filter(n=>n.kind==='cursor'||n.name?.startsWith('quick.'))
      const paint = flattenScenePaint(v.scene)
      // The image store itself contains no decoded pixel table. Resolve the
      // exact assets of this frame before painting (never accept placeholders).
      const {canvasWidth:width,canvasHeight:height} = v
      const icons = v.scene.nodes.filter(n=>n.kind==='image' && n.visible!==false)
      renderShots.push(async()=>{
        const tables = await sharedImageAssets().prepare(icons)
        assert.deepEqual(tables.warnings, [], file+' missing static images: '+JSON.stringify(tables.warnings))
        const img = renderPaintPng(paint,width,height,tables)
        writeFileSync(resolve(out,file),Buffer.from(img.data,'base64'))
        if(quick)record.chat=await checkChat(paint,width,height,tables,cursors,label.startsWith('chat-')?canvasId:null)
      })
    }
    const clipped = v.scene.nodes.filter(n=>n.text && n.textLayout?.fits===false).map(n=>n.name)
    pictures.push(Object.assign(record,{clipped,controls:controls().length}))
    console.log(out ? file : `${label}-${canvasId}`, clipped, controls().length)
  }
  step(42)
  if (quick) {
    for (let i=0;i<90&&!logs().some(l=>l.includes('art ready sheets='));i++) step()
    assert(logs().some(l=>l.includes('art ready sheets=')),'art preload did not complete')
  }
  assert(logs().some(l=>l.includes('fp='+fp)), 'Rebuild the simulator save from these sources')
  check()
  return {id,c,step,logs,scene,controls,send,recv,key,click,shot,check}
}
const keys=[41,38,39,36,37,41,14,12]
const actions=['hard','left','right','rot','soft','hard','hold','skill1']
let version=0
function frame(clients,{players=[],mode=0,stage=0,round=1,watch=[],left=60,ready=0,mask=0,timeout=0,restart=0,back=0,coop=0,pvp=0,roster}) {
  const pack = (arr,bits) => arr.reduce((w,p,i)=> w | (p << (i*bits)),0)
  const members = (roster||clients.map(x=>x.id)).map(id=>id | ((players.includes(id)?2:watch.includes(id)?3:0)<<5))
  const meta=(players.length?1:0) | round<<5 | stage<<10 | mode<<13 | (players[0]||0)<<14 | left<<19 | timeout<<25
  const counts=coop | pvp<<4 | players.length<<8 | watch.length<<12 | members.length<<17
  version++
  for (const x of clients) {
    x.send([0,0,60,version,meta,counts,ready,restart,back,0])
    x.send([0,0,61,version,pack(players.slice(0,6),5), pack(players.slice(6),5),0,0,0,0])
    x.send([0,0,62,version,pack(members.slice(0,4),7),pack(members.slice(4,8),7),0,0,0,0])
    x.send([0,0,63,version,0,0,0,mask,0,0])
    x.step(2)
    x.check()
  }
}
const has = (x,s) => x.scene().some(n=>n.text?.includes(s))
const cellsOf = x => x.scene().filter(n=>/^cell\d+$/.test(n.name)).map(n=>[n.name,n.imageColor]).sort()
const ctl = (x,name) => x.controls().some(n=>n.name===name)
// A static triangle or a cached page is not a working animation. Check actual controls.
function checkArrow(x,name) {
  const positions = [0,10,10].map(n=>{
    x.step(n)
    const left=x.controls().find(node=>node.name===name)?.box?.left
    assert(Number.isFinite(left),`${name} missing on ${x.id}`)
    return left
  })
  assert(Math.max(...positions)-Math.min(...positions)>=1,`${name} stalled: ${positions}`)
}
if (quick) {
  const {run}=await import('./quick-play.mjs')
  run({client,frame,ctl,has})
} else if (signals) {
  const a=client(1,'mobile-16-9'), b=client(5,'pc-16-9'), pair=[a,b]
  const sounds=(x,id)=>x.c.playGet().audio.recent.filter(v=>Number(v.audioId)===id).length
  const sendFrame=(stage,opts={})=>frame(pair,{players:[1,5],stage,...opts})
  const votes=x=>x.recv().filter(v=>v[2]===50||v[2]===51).map(v=>v.slice(2,6))
  const sync=()=>{
    for(let i=0;i<90;i++) {
      for(const v of b.recv()) if([30,31].includes(v[2])) a.send(v)
      const packets=a.recv().filter(v=>[32,33].includes(v[2]))
      for(const v of packets) b.send(v)
      for(const x of pair) x.step()
      if(packets.some(v=>v[2]===32 && (v[5]&15)===6)) return
    }
    assert.fail('initial sync not committed')
  }
  frame(pair,{})
  for(const x of pair){
    const bud=[0,10,10].map(n=>{x.step(n); return x.controls().find(v=>v.name==='menuDeco3')?.box?.bottom})
    assert(Math.max(...bud)-Math.min(...bud)>=1,`seedling stopped: ${bud}`)
  }
  a.click('menuZone2'); frame(pair,{players:[1],stage:1})
  b.click('menuOnlineZone'); b.click('roomHit.roomCtxJoinHit'); sendFrame(1)
  a.click('roomHit.roomCtxStartHit'); sendFrame(2); sendFrame(3); sync()
  const ping=(x,y,hit,code,text)=>{
    x.recv(); x.click('arenaPingHit_'+hit)
    const sent=x.recv().filter(v=>[30,53,54].includes(v[2]))
    assert.deepEqual(sent.map(v=>v.slice(2,8)),[[53,1,0,code,33,1]],x.logs().slice(-12).join(' / '))
    const v=sent[0], n=sounds(y,50897)
    const relay=stamp=>{y.send([0,v[1],69,x.id,1,0,code,stamp,0,0]); y.step(2)}
    relay(34); assert(!has(y,text),'stale round')
    relay(33); assert(has(y,text),y.logs().slice(-16).join(' / '))
    assert.equal(sounds(y,50897),n+1)
    relay(33); assert.equal(sounds(y,50897),n+1)
    x.click('arenaPingHit_'+hit); assert(!x.recv().some(p=>p[2]===53),'repeat ping')
    y.shot('partner-'+hit)
  }
  ping(a,b,'skill',7,'请放技能'); ping(b,a,'left',1,'请往左移')
  b.click('arenaLeaveHit'); assert.deepEqual(votes(b),[[51,1,1,1]])
  sendFrame(3,{back:16}); a.shot('return-request')
  assert(has(a,'P5') && has(a,'一起回大厅') && ctl(a,'voteAcceptHit') && !ctl(b,'voteAcceptHit'))
  assert.equal(sounds(a,50946),1); a.step(65); sendFrame(3,{back:16}); assert.equal(sounds(a,50946),1)
  a.click('voteLaterHit'); sendFrame(3,{back:16}); assert.deepEqual(votes(a),[]); assert(!ctl(a,'voteAcceptHit'))
  sendFrame(3); sendFrame(3,{back:16}); a.click('voteAcceptHit'); assert.deepEqual(votes(a),[[51,1,1,1]])
  assert.equal(sounds(a,50915),1)
  sendFrame(4); assert(!ctl(a,'voteAcceptHit')); a.click('roomHit.roomVoteBtn1Hit')
  assert.deepEqual(votes(a),[[50,1,1,1]])
  sendFrame(4,{restart:1}); b.shot('restart-request')
  assert(has(b,'再来一局') && ctl(b,'voteAcceptHit') && !ctl(a,'voteAcceptHit'))
  b.click('voteAcceptHit'); assert.deepEqual(votes(b),[[50,1,1,1]])
  sendFrame(3,{round:2}); assert(!ctl(b,'voteAcceptHit'))
  // Fresh two-team match: the mirror has full control and emits one packet per soft step.
  frame(pair,{}); sendFrame(1,{mode:1}); sendFrame(2,{mode:1}); sendFrame(3,{mode:1}); sync()
  const soft=()=>b.recv().filter(v=>v[2]===30 && v[5]===3).length
  for(const keyboard of [false,true]) {
    soft()
    if(keyboard) {
      b.c.playKey('KeyboardCraftspersonKey37Down',{observe:false});b.step(23)
      b.c.playKey('KeyboardCraftspersonKey37Up',{observe:false});b.step(2)
    } else b.click('arenaPadHit_soft',()=>b.step(22))
    const count=soft(); assert(count>=6 && count<=9,`soft ${keyboard}: ${count}`)
    b.step(12); assert.equal(soft(),0,'release stops repeat')
    console.log(keyboard?'keyboard':'pointer','soft:',count)
  }
  // A legal host trajectory is not enough: the guest also has to see the intermediate poses.
  frame(pair,{}); sendFrame(1); sendFrame(2); sendFrame(3); sync()
  const tracks=[[],[]]
  for(let i=0;i<120;i++) {
    for(const v of b.recv()) if([30,31].includes(v[2])) a.send(v)
    for(const v of a.recv()) if([32,33].includes(v[2])) b.send(v)
    for(const [j,x] of pair.entries()) {
      x.step()
      if(i%2) continue
      const cells=x.scene().map(n=>n.name.match(/^arenaB2b(\d+)_(\d+)$/)).filter(m=>m && +m[1]<14)
      if(cells.length!==4) continue
      const pose=cells.map(m=>+m[2]).sort((u,v)=>u-v).join(',')
      if(tracks[j].at(-1)?.pose!==pose) tracks[j].push({i,pose})
    }
  }
  console.log('visible AI poses', JSON.stringify(tracks))
  for(const track of tracks) assert(track.length>=4,'missing intermediate AI poses')
  assert(tracks[1].every(p=>tracks[0].some(h=>p.pose===h.pose)), 'guest invented an AI pose')
  for(const x of pair){x.check();x.c.playStop()}
} else if (endless) {
  for (const mode of [0,1]) {
    const h=client(1,'pc-16-9'), r=client(5,'mobile-16-9'), pair=[h,r]
    const match={players:[1,5],mode,stage:1}
    const pace='roomHit.roomCtxPaceHit'
    const preview=()=>{
      const v=h.recv().find(v=>v[2]===54 && v[3]===693)
      assert(v,'missing host preview')
      return v
    }
    const relay=(v,from=1)=>{ r.send([from,0,70,from,v[3],v[4],0,0,0,0]); r.step(3) }
    const timer=x=>x.scene().find(n=>n.name==='arenaTimerT')?.text
    frame(pair,{})
    h.click(mode ? 'menuZone3' : 'menuZone2')
    frame(pair,{...match,players:[1]})
    r.click('menuOnlineZone'); r.click('roomHit.roomCtxJoinHit')
    frame(pair,match)
    assert(has(h,'限时 4 分钟') && has(r,'限时 4 分钟'))
    r.click(pace); assert(!r.recv().some(v=>v[2]===54))
    h.click(pace); const first=preview()
    relay(first,3); assert(!has(r,'死斗'))
    relay(first); assert(has(r,'死斗'))
    h.click(pace); relay(preview()); relay(first)
    assert(has(r,'限时 4 分钟'),'old preview cannot roll back new choice')
    h.click(pace); preview() // lose this preview; recover from room heartbeat
    h.step(125); frame(pair,match); relay(preview())
    for(const x of pair) { assert(has(x,'死斗')); x.shot(`pace-${mode}`) }
    checkArrow(h,'roomCtxStartArrow')
    h.click('roomHit.roomCtxStartHit'); assert(h.recv().some(v=>v[2]===49))
    for (const round of [1,2]) {
      frame(pair,{...match,stage:2,round})
      if (round===1) for(const x of pair) {
        x.step(9)
        assert(has(x,'死斗') && has(x,'准备倒计时'),'practice and match time are distinct')
        x.shot(`prepare-${mode}`)
      }
      frame(pair,{...match,stage:3,round})
      for(let i=0;i<60 && timer(r)!=='死斗';i++) {
        for(const v of r.recv()) if([30,31].includes(v[2])) h.send(v)
        for(const v of h.recv()) if([32,33].includes(v[2])) r.send(v)
        for(const x of pair) x.step()
      }
      for(const x of pair) { assert.equal(timer(x),'死斗'); x.shot(`run-${mode}-${round}`) }
      frame(pair,{...match,stage:4,round})
    }
    frame(pair,{})
    frame(pair,match)
    assert(has(h,'限时 4 分钟') && has(r,'限时 4 分钟'),'new room resets pace')
    // No preview is delivered this time. The authoritative FULL must still switch the guest.
    h.click(pace); preview()
    frame(pair,{...match,stage:2}); frame(pair,{...match,stage:3})
    for(let i=0;i<60 && timer(r)!=='死斗';i++) {
      for(const v of h.recv()) if([32,33].includes(v[2])) r.send(v)
      for(const x of pair) x.step()
    }
    assert.equal(timer(r),'死斗','FULL must override a missing preview')
    for(const x of pair) x.c.playStop()
  }
} else if (mirror) {
  // An actual keyboard on P1, the mobile renderer on P5. Compare cell names, not just wire words.
  const h=client(1,'pc-16-9'), r=client(5,'mobile-16-9'), pair=[h,r]
  const match={players:[1,5],mode:1}
  const grid=x=>x.scene().filter(n=>/^arena(B1b|Ghost1_)\d+_\d+$/.test(n.name))
    .map(n=>n.name+':'+(n.imageColor>>>0)).sort()
  const column=(x,ghost=false)=>x.scene().filter(n=>n.name.startsWith(ghost?'arenaGhost1_':'arenaB1b'))
    .map(n=>n.name.match(/(\d+)_(\d+)$/)).filter(m=>ghost || Number(m[1])<15)
    .map(m=>Number(m[2])).sort((a,b)=>a-b)
  let dropNext=false, recovering=false, frozen=null, committed=0, frames=0
  const tick=()=>{
    frames++
    for(const v of r.recv()) if(v[2]===30 || v[2]===31) h.send(v)
    for(const v of h.recv()) {
      if(v[2]!==32 && v[2]!==33) continue
      if(dropNext && v[2]===32 && (v[5]&15)===2) { dropNext=false;recovering=true;continue }
      if(recovering && v[2]===33) frozen=grid(r)
      if(v[2]===32 && (v[5]&15)===6) {
        if(frozen) { committed++; frozen=null; recovering=false }
      }
      r.send(v)
    }
    for(const x of pair) x.step()
    if(frozen) assert.deepEqual(grid(r),frozen,'partial FULL must not erase or replace the last good board')
  }
  const press=k=>{
    for(const phase of ['Down','Up']) {
      h.c.playKey('KeyboardCraftspersonKey'+k+phase,{observe:false});tick()
    }
  }
  const until=(name,predicate,max=90)=>{
    const start=frames
    while(frames-start<max && !predicate()) tick()
    for(const x of pair) x.check()
    console.log('mirror',name,'frames',frames-start,'col',column(h),column(r),'ghost',column(h,true),column(r,true))
    assert(predicate(),`${name}: host=${grid(h)} peer=${grid(r)} ${r.logs().slice(-5).join('/')}`)
  }
  const aligned=()=>grid(h).join()===grid(r).join() && column(r).length===4 && column(r,true).length===4
  frame(pair,{...match,stage:2});frame(pair,{...match,stage:3})
  until('initial',aligned)
  // Base seed's first bag starts O, Z, I. A right-wall lock also exercises columns 9 and 10.
  for(let i=0;i<6;i++) press(39)
  until('right wall',()=>column(h)[3]===10 && aligned())
  press(41)
  until('right stack',()=>grid(h).length===12 && aligned())
  for(const [shape,min] of [['Z',2],['I',3]]) {
    press(36)
    for(let i=0;i<7 && column(h)[0]>min;i++) press(38)
    until(shape+' x=1',()=>column(h)[0]===min && aligned())
    for(let col=min-1;col>=1;col--) {
      press(38)
      until(`${shape} x=${col-min+1}`,()=>column(h)[0]===col && column(h,true)[0]===col && aligned())
    }
    for(const x of pair) x.shot('wall-'+shape)
    if(shape==='Z') {
      press(41)
      until('left stack',()=>grid(h).length===16 && aligned())
    }
  }
  dropNext=true;press(39);press(39)
  until('gap + resync',()=>committed===1 && aligned(),210)
  for(const x of pair) {x.shot('resynced');x.c.playStop()}
} else if (practice) {
  // Same clients, two outgoing roles, simulated room snapshots. No fake guide actions.
  const mover=client(1,'mobile-16-9'), spinner=client(5,'mobile-2400-1080'), pc=client(1,'pc-16-9')
  const group=[mover,spinner,pc]
  const sendClock=left=>{
    for (const peers of [[mover,spinner],[pc]]) frame(peers,{players:[1,5],stage:2,left})
  }
  sendClock(56)
  const pad=(x,a)=>ctl(x,'guideHitPad'+a)
  const effects=x=>x.scene().filter(n=>n.name.startsWith('fx_'))
  const timer=x=>Number(x.scene().find(n=>n.name==='guideTimerT')?.text.match(/\d+/)?.[0])
  for (const x of group) {
    x.shot('practice')
    assert.equal(timer(x),56)
    assert(has(x,'技能详情'),x.logs().slice(-8).join('/'))
    assert.equal(pad(x,'left'),x===mover)
    assert.equal(pad(x,'rot2'),x===spinner)
    assert.equal(pad(x,'Skill'),x===spinner)
    x.click('guideBtnHelpHit')
    x.shot('skill-details')
    assert(has(x,'充能') && has(x,'35') && has(x,'冷却') && has(x,'40') && has(x,'全控'))
    assert(!pad(x,'left') && !pad(x,'rot2') && !ctl(x,'guideBtnPrimaryHit'))
    x.key(38)
    x.click('guideBtnHelpCloseHit')
    assert(has(x,'教学清单') && !has(x,'充能方式'))
    x.step(24)
    assert.equal(timer(x),55,'skill details do not freeze the clock')
  }
  sendClock(56)
  for (const x of group) assert.equal(timer(x),55,'stale clock after closing the skill details')
  const fxShot=(x,name)=>()=>{
    // Pointer dispatch can precede the next render update. Allow at most 100 ms to paint.
    for(let i=1; i<3 && !effects(x).length; i++) x.step()
    x.check()
    assert(effects(x).length>0,`${name}: no visible effect after pointer down: ${x.logs().slice(-14).join(' / ')}`)
    x.shot(name)
  }
  for (const k of ['left','right','soft']) mover.click('guideHitPad'+k)
  mover.click('guideHitPadhard',fxShot(mover,'practice-landing'))
  spinner.click('guideHitPadrot2')
  spinner.click('guideHitPadhold2')
  spinner.click('guideHitPadSkill',fxShot(spinner,'practice-cast'))
  assert(pad(spinner,'left') && pad(spinner,'hard'),'full control unlocks both thumbs')
  for (const x of [mover,spinner]) {
    assert(has(x,'自由练习'),x.logs().slice(-14).join('/'))
    assert(!x.recv().some(p=>p[2]===30 || p[2]===48),'practice must not control a real board or auto-ready')
    x.shot('practice-free')
    checkArrow(x,'guideBtnPrimaryArrow')
    x.click('guideBtnPrimaryHit')
    assert.equal(x.recv().filter(p=>p[2]===48).length,1)
  }
  mover.step(30)
  assert.equal(effects(mover).length,0,'expired landing effects must be removed')
  // An open dialog must not outlive the phase it belongs to.
  pc.click('guideBtnHelpHit')
  frame([pc],{players:[1,5],stage:3})
  assert(ctl(pc,'arenaBg') && !ctl(pc,'guideBtnHelpCloseHit'))
  for(const x of group) { x.check(); x.c.playStop() }
} else if (ux) {
  // Simulate only complete snapshots, never call a controller on behalf of a player.
  const host = client(1,'pc-16-9'), mate = client(5,'mobile-16-9')
  const duo = [host,mate]
  frame([host],{})
  assert(has(host,'同屏对战') && !ctl(host,'menuLocal1Zone'))
  frame(duo,{})
  const local = host.controls().find(n=>n.name==='menuLocal1Zone')?.box
  assert(local, 'a second member must add PC local shortcuts without a page reload')
  // The engine may return the same ARGB word as either a signed or an unsigned number.
  const tint = () => host.scene().find(n=>n.name==='menuLocal1B').imageColor >>> 0
  const resting = tint()
  host.c.playPointer('move',local.left+local.width/2,local.bottom+local.height/2,{observe:false})
  host.step(2)
  assert.notEqual(tint(),resting,'late same-screen entry needs real hover feedback')
  host.c.playPointer('move',0,0,{observe:false}); host.step(2)
  assert.equal(tint(),resting)
  for (const x of duo) {
    x.shot('online-home')
    assert(has(x,'联机合作') && has(x,'联机对抗') && has(x,'多人联机'))
    assert.equal(ctl(x,'menuLocal1Zone'),x===host,'only desktop offers same-screen play')
  }
  host.click('menuZone3')
  assert(host.recv().some(p=>p[2]===42 && p[3]===1),'third primary card goes to online VS')
  const vote = {stage:1,mode:1,players:[1]}
  frame(duo,vote)
  assert(host.recv().some(p=>p[2]===47 && p[4]===1),'host votes VS once after OPEN confirmation')
  host.shot('host-invite')
  assert(has(host,'你是房主') && has(host,'邀请其他队友'))
  host.click('roomHit.roomCtxStartHit')
  assert(!host.recv().some(p=>p[2]===49),'no start before there are two players')
  host.click('roomHit.roomCtxInvAllHit')
  assert(host.recv().some(p=>p[2]===45 && p[3]===0),'team screen actually sends invite')
  assert(has(host,'已邀请 · 等待回应'))
  host.click('roomHit.roomCtxInvAllHit')
  assert(!host.recv().some(p=>p[2]===45),'a double tap cannot fill the invite slots')
  host.shot('host-waiting')
  const before = cellsOf(host)
  host.step(75)
  assert.equal(before.length,200)
  assert.notDeepEqual(cellsOf(host),before,'AI demo continues behind the room window')
  mate.click('menuOnlineZone')
  mate.shot('choose-join')
  mate.click('roomHit.roomCtxJoinHit')
  assert(mate.recv().some(p=>p[2]===43 && p[4]===0))
  vote.players=[1,5]
  frame(duo,vote)
  assert(has(mate,'房主 P1') && has(mate,'等待房主开始'))
  mate.click('roomHit.roomPickTeam3Hit')
  mate.click('roomHit.roomPickRole3Hit')
  assert(mate.recv().some(p=>p[2]===47 && p[5]===2 && p[6]===2))
  mate.shot('team-preferences')
  mate.click('roomHit.roomCtxStartHit')
  assert(!mate.recv().some(p=>p[2]===49),'guest cannot initiate start')
  for (const x of duo) x.click('roomHit.roomMinHit')
  frame(duo,vote)
  for (const x of duo) {
    x.step(20)
    x.shot('minimized')
    assert(has(x,'返回多人房间') && has(x,'退出房间后可玩') && ctl(x,'dockHit2'))
    assert(has(x,'先退房') && !has(x,'正在加入') && !has(x,'正在发起'))
    assert(!ctl(x,'roomHit.roomMinHit') && !ctl(x,'menuLocal1Zone'))
  }
  mate.click('menuZone1');mate.step(20)
  assert(has(mate,'请先点') && !has(mate,'教学清单'),'solo click restores room with instructions')
  host.key(2);host.step(20)
  assert(has(host,'你是房主') && !has(host,'教学清单'),'shortcut cannot bypass the lock')
  host.click('roomHit.roomMinHit');host.click('menuOnlineZone')
  host.shot('host-ready')
  mate.click('roomHit.roomCtxLeaveHit')
  const leave=mate.recv()
  assert(leave.some(p=>p[2]===44) && !leave.some(p=>p[2]===43),'wait for removal before spectating')
  frame(duo,{...vote,players:[1]})
  assert(mate.recv().some(p=>p[2]===43 && p[4]===1))
  frame(duo,{...vote,players:[1],watch:[5]})
  mate.shot('watch-choice')
  assert(has(mate,'观战选择') && has(mate,'改为参赛'))
  mate.click('roomHit.roomCtxSpecEnterHit')
  assert(mate.recv().some(p=>p[2]===43 && p[4]===0),'spectator actually requests a seat')
  frame(duo,{...vote,players:[1],watch:[5]})
  assert(has(mate,'正在加入'),'old spectator state cannot acknowledge a player join')
  frame(duo,vote)
  assert(has(mate,'等待房主开始') && !has(mate,'正在加入'))
  mate.click('roomHit.roomMinHit')
  host.click('roomHit.roomCtxStartHit')
  assert(host.recv().some(p=>p[2]===49))
  frame(duo,{...vote,stage:2,left:56})
  assert(has(mate,'准备倒计时') && !has(mate,'返回多人房间'))
  for(const x of duo) assert(x.scene().some(n=>n.name==='roomEventTxt' && n.text.includes('限时 4 分钟')))
  const time = x=>Number(x.scene().find(n=>n.text?.includes('准备倒计时'))?.text.match(/\d+/)?.[0])
  mate.step(32)
  assert.equal(time(mate),55)
  frame(duo,{...vote,stage:2,left:56})
  assert.equal(time(mate),55,'late clock never rewinds')
  // The room clock can overtake both END packets. Real clicks and relay, not an actual server graph.
  frame(duo,{...vote,stage:3})
  for(const x of duo) assert(!ctl(x,'roomEventTxt'),'no preparation toast over the running game')
  frame(duo,{...vote,stage:4})
  mate.send([1,1,20,1,2,5,1,999,111,123]);mate.step(2)
  assert(!has(mate,'999'),'ignore a future round even after settlement')
  mate.send([1,2,20,1,1,5,1,45,258,123]);mate.step(2)
  assert(has(mate,'258'),'a late same-round 20 restores scores')
  mate.send([1,3,36,1,1,5,123,45,258,2+4*1024]);mate.step(2)
  assert(has(mate,'2 / 4') || has(mate,'2/4'),'late END supplements the line totals')
  for (const x of duo) {
    x.shot('personal-leave')
    assert(has(x,'我先退出') && !ctl(x,'roomHit.roomTabHomeHit') && !has(x,'正在进入观战'))
    x.click('roomHit.roomCloseHit')
    const sent=x.recv()
    assert(sent.some(p=>p[2]===44) && !sent.some(p=>p[2]===51),'personal exit is not a majority vote')
    assert(has(x,'正在退出') && !ctl(x,'menuZone1'))
  }
  frame(duo,{})
  for (const x of duo) {
    assert(ctl(x,'menuOnlineZone') && !has(x,'退出房间后可玩'))
    x.click('menuZone1');x.step(21)
    assert(has(x,'教学清单'),'leaving the room unlocks single player')
    x.check()
  }
  mate.c.playStop()
  keys.forEach(host.key)
  host.click('guideBtnPrimaryHit');host.step(3)
  host.shot('solo-ghost')
  assert.equal(cellsOf(host).length,200)
  assert.equal(new Set(cellsOf(host).map(c=>c[1])).size,3,'empty + live + ghost colors')
  const initial = cellsOf(host).sort(([a],[b])=>Number(a.slice(4))-Number(b.slice(4)))
  const empty = initial[99][1], occupied=initial.filter(([,col])=>col!==empty)
  const ink = occupied[0][1], projected = occupied.slice(-4)
  assert.equal(occupied.length,8,'unobstructed first piece and four projected cells')
  assert(projected.every(([,col])=>col!==ink),'projection must be lighter than the piece')
  host.key(41); host.step(3)
  const landed = new Map(cellsOf(host))
  for(const [name] of projected) assert.equal(landed.get(name),ink,`hard drop missed ${name}`)
  const invite = id=>{host.send([0,0,64,id,5,0,2,20,0,0]);host.step(4)}
  invite(9)
  assert(ctl(host,'roomHit.soloLaterHit'))
  for (let i=0;i<45 && !host.logs().some(s=>s.includes('gameover score='));i++) host.key(41)
  host.step(25)
  assert(host.logs().some(s=>s.includes('gameover score=')),host.logs().slice(-12).join('/'))
  host.shot('settled-old-invite')
  const settled=()=>host.scene().some(n=>n.name==='settleTitle' && n.text)
  assert(settled() && ctl(host,'roomHit.soloAcceptHit') && !ctl(host,'roomHit.soloLaterHit'))
  host.click('roomHit.soloDeclineHit')
  assert(settled() && !ctl(host,'roomHit.soloAcceptHit'))
  invite(10)
  host.shot('settled-new-invite')
  host.click('roomHit.soloAcceptHit')
  assert(settled() && host.recv().some(p=>p[2]===46 && p[3]===10 && p[4]===1))
  frame([host],{stage:1,players:[5,1]})
  host.shot('accepted')
  assert(!settled() && has(host,'等待房主开始'),'only confirmation releases settlement')
  assert(!has(host,'邀请你加入') && !has(host,'正在加入'),'no stale invitation after acceptance')
  host.c.playStop()
} else if (testDock) {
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
    assert(!ctl(x,'roomHit.roomCloseHit') && ctl(x,'menuOnlineZone') && ctl(x,'dockHit2'))
    x.click('dockHit2')
    assert(has(x,'P1') && has(x,'P5'), 'reopen keeps the current roster')
    x.click(invites[0].name)
    const sent = x.recv()
    assert(!sent.some(p=>p[2]===40), 'no empty nickname broadcasts')
    assert(sent.some(p=>p[0]===id && p[2]===58 && p[3]===7), 'snapshot acknowledged')
    assert.deepEqual(sent.filter(p=>[42,45].includes(p[2])).map(p=>p.slice(2,5)),
      [[42,0,0],[45,1,id===1?5:1]],'open, then invite exactly the other member')
    x.send([0,0,64,9,id===1?5:1,0,2,20,0,0]); x.step(10)
    assert(x.scene().some(n=>n.name==='roomEventTxt' && n.text.includes('邀请')),'incoming invite highlighted')
    x.shot('invite-highlight')
    x.step(80)
    assert(!ctl(x,'roomEventTxt'),'highlight expires without dismissing the invitation')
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
    x.click('guideBtnHelpHit')
    x.shot('solo-details')
    assert(has(x,'智慧代打') && has(x,'充能') && !ctl(x,'guideBtnPrimaryHit'))
    x.click('guideBtnHelpCloseHit')
    assert(has(x,'教学清单') && !has(x,'智慧代打'))
    if(canvas.startsWith('mobile')) for (const a of actions) x.click('guideHitPad'+(a==='skill1'?'Skill':a))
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
  const canvas = {2:'mobile-16-9',3:'pc-21-9',4:'mobile-16-9',5:'mobile-2400-1080'}
  const clients=all.map(id=>client(id,canvas[id] || 'pc-16-9'))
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
    // End the wait on SYNC_DONE, not a fixed number of frames. Keep a real upper bound.
    for(let i=0;i<180;i++) {
      const sent=relay(players,watch)
      packets.push(...sent)
      if(sent.some(v=>v[2]===32 && (v[5]&15)===6)) break
    }
    const host=clients[players[0]-1]
    assert(packets.some(v=>v[2]===32 && v[0]===host.id && (v[5]&15)===6),host.logs().slice(-15).join(' / '))
    for(const id of [...players,...watch]) {
      const x=clients[id-1]
      x.check()
      assert(x.scene().some(n=>n.name==='arenaBg'),x.logs().slice(-13).join(' / '))
      assert(x.scene().some(n=>/^arenaB\db\d+_/.test(n.name)),`P${id} round ${round}: blank field after SYNC_DONE`)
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
  assert(!b.controls().some(n=>n.name.startsWith('arenaPadHit_')))
  assert(!ctl(r,'arenaPadHit_left') && ctl(r,'arenaPadHit_rot2') && ctl(r,'arenaPadHit_hold2'))
  b.key(41);r.click('arenaPadHit_rot2')
  h.click('arenaMarkHit');h.click('arenaMarkHitC4')
  b.click('socChipHit1')
  const sent=relay(six,[2])
  assert(sent.some(v=>v[2]===30 && v[0]===4 && v[5]===5),'right thumb rotation input')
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
  assert.equal(localBoard().length,200,'no teardown before admission')
  for(const [round,mode] of [[3,0],[4,1]]) {
    frame(clients,{players:all,stage:1,mode,round})
    frame(clients,{players:all,stage:2,mode,round,mask:7})
    run(all,mode,round)
    a.shot(mode?'pvp8':'coop8')
    const mover=clients[4]
    assert(ctl(mover,'arenaPadHit_left') && !ctl(mover,'arenaPadHit_rot2'))
    mover.shot(mode?'mobile-move-vs':'mobile-move-coop')
    mover.click('arenaPadHit_left')
    const moves=relay(all).filter(v=>v[2]===30 && v[0]===5).map(v=>v[5])
    assert(moves.includes(1) && moves.includes(8),'left thumb must send press and release: '+moves)
    frame(clients,{players:all,stage:4,mode,round})
  }
  frame(clients,{})
  a.shot('room')
  a.click('roomHit.roomCloseHit')
  a.shot('restored')
  assert(ctl(a,'menuOnlineZone') && !has(a,'退出房间后可玩') && localBoard().length===200,
    'after accepting, personal exit returns home rather than resuming a stale solo game')
  assert(!a.scene().some(n=>n.name.startsWith('arena')||n.name.startsWith('p2cell')))
  frame(clients,{...part,stage:2,round:5,left:2})
  frame(clients,{timeout:1})
  h.shot('timeout')
  h.step(65)
  h.shot('after-timeout')
  for(const x of clients) x.c.playStop()
}
for (const render of renderShots) await render()
if (out) writeFileSync(resolve(out,quick?'quick.json':testDock?'dock.json':multi?'multi.json':ux?'ux.json':practice?'practice.json':mirror?'mirror.json':endless?'endless.json':signals?'signals.json':'solo.json'), JSON.stringify({fp,pictures},null,2))
assert.deepEqual(pictures.filter(p=>p.clipped.length),[])
if(out&&quick)assert.deepEqual(pictures.filter(p=>p.chat.pixels!==p.chat.w*p.chat.h||p.chat.hits.length),[],'chat corner must have a full background and no game hit boxes')
console.log(quick?'direct-play checks passed':'v14 client checks passed',fp,pictures.length)
