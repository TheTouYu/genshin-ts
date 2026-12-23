#!/usr/bin/env node
// node qxqy/wallpaper-play.mjs .scratch/<new-directory>
// Real Lua, controls and renderer. Only the archive reply and v14 room snapshot
// are supplied by the harness. This does not run the server graph or a real save.
import assert from 'node:assert/strict'
import {mkdirSync,readdirSync,writeFileSync} from 'node:fs'
import {dirname,resolve} from 'node:path'
import {fileURLToPath,pathToFileURL} from 'node:url'
import {buildTag,moduleFingerprint} from './buildtag.mjs'

const motionOnly=process.argv[3]==='--motion'
assert(process.argv.length===(motionOnly?4:3)&&process.argv[2],'provide a new output directory [--motion]')
const out=resolve(process.argv[2]),root=resolve(dirname(fileURLToPath(import.meta.url)),'..')
mkdirSync(out,{recursive:true})
assert.equal(readdirSync(out).length,0,'use an empty output directory')
const sim=process.env.QXQY_SIMULATOR ||= 'H:/@home/h/miliastra-beyond-simulator'
const fromSim=p=>import(pathToFileURL(resolve(sim,'studio',p)).href)
const {createStudio}=await fromSim('index.js')
const {flattenScenePaint,renderPaintPng}=await fromSim('host-png.js')
const {sharedImageAssets}=await fromSim('host/image-assets.js')
const {buildStudio}=await import('./build.mjs')
const {fp,count}=moduleFingerprint(root),tag=buildTag(root)
const save=JSON.parse(Buffer.from(buildStudio().studio.exportData('save').data,'base64').toString('utf8'))
assert.equal(moduleFingerprint(root).fp,fp,'Lua changed during build')
const assets=sharedImageAssets(),signal='tetris_mp_msg',quiet={observe:false}
const keys=['default','nahida','keqing','columbina','ganyu']
const flat=nodes=>nodes.flatMap(n=>[n,...flat(n.children||[])])
const frames=[],archive=[],motion=[],relay={input:0,state:0}
const report=()=>writeFileSync(resolve(out,'report.json'),JSON.stringify({tag,fp,count,archive,relay,frames,motion},null,2)+'\n')

async function run(canvasId,oldSave,seat=1,onReady){
  const c=createStudio(save,{workspacePath:root})
  const tick=(n=1)=>{for(let i=0;i<n;i++)c.playStep(1/30,quiet)}
  const logs=()=>c.playGet().logs.map(row=>row.text)
  const check=()=>assert.deepEqual(logs().filter(s=>/error|exception|stack traceback|attempt to |module FAIL|session fail|platform fail|invalid argument/i.test(s)),[])
  const lookup=name=>flat(c.playGet({inspect:true}).tree||[]).find(n=>n.name===name)?.box
  const request=kind=>c.playGet().server.inbound.findLast(p=>p.name===signal&&Number(p.values[2])===kind)
  const send=p=>c.playServerSend(signal,p)
  // A track change uses the same archive. Echo the whole packet but compare
  // only the guide, wallpaper, avatar and affinity fields in this suite.
  const profile=d=>[d[0]&0x3fffffff,d[1]&0x1ffff81f,d[2]&0x1fffffff,d[3]&0x3fffffff]
  let acknowledged=0,prior
  function wait(predicate,description,budget=90){
    for(let i=0;i<=budget;i++){
      const value=predicate()
      if(value)return value
      if(i<budget)tick()
    }
    check()
    assert.fail(description+' / '+logs().slice(-6).join(' / '))
  }
  function click(id){
    const b=lookup('quick.'+id)
    assert(b,'missing quick.'+id)
    for(const evt of ['move','down','up']){
      c.playPointer(evt,b.left+b.width/2,b.bottom+b.height/2,quiet)
      tick()
    }
    tick(2)
    check()
  }
  // server-v14/tools/guide-archive/README.md: mirror request from, seq and
  // kind. No direct writes to player variables or in-memory Lua progress.
  function reply(packet,data,recipient=seat){
    const [requested,seq,kind]=packet.values.map(Number)
    assert.equal(requested,seat)
    const response=[recipient,seq,71,...data,recipient,kind,0]
    if(recipient===seat){acknowledged=packet.id;prior=profile(data)}
    archive.push({canvasId,request:packet.values.map(Number),response})
    send(response)
    tick(5)
    check()
  }
  function states(){
    const rows=c.playGet({view:true}).scene.nodes
    return keys.map((_,i)=>rows.find(n=>n.name==='wall'+i+'State')?.text)
  }
  const expected=(index,locked=false)=>keys.map((_,i)=>i===index?'使用中':locked?'未解锁':'使用')
  async function shot(label,index,panel=false,locked=false){
    check()
    const {scene,canvasWidth:width,canvasHeight:height}=c.playGet({view:true})
    const paint=flattenScenePaint(scene).filter(n=>n.visible!==false&&n.visibleInHierarchy!==false)
    const active=paint.filter(n=>keys.some(k=>n.name==='panorama_'+k)).map(n=>n.name)
    const clipped=paint.filter(n=>n.text&&n.textLayout?.fits===false).map(n=>n.name)
    const tables=await assets.prepare(paint.filter(n=>n.kind==='image'))
    assert.deepEqual(tables.warnings,[],label+' missing images '+JSON.stringify(tables.warnings))
    const file=label+'-'+canvasId+'.png'
    const png=Buffer.from(renderPaintPng(paint,width,height,tables).data,'base64')
    assert(png.length>20480,label+' empty image')
    writeFileSync(resolve(out,file),png)
    const badges=panel?states():undefined
    frames.push({file,canvasId,width,height,active,badges,clipped,visible:paint.length})
    report()
    console.log(file,active,paint.length,clipped)
    assert.deepEqual(active,index?['panorama_'+keys[index]]:[],label+' panorama')
    if(panel)assert.deepEqual(badges,expected(index,locked),label+' choices')
    assert.deepEqual(clipped,[],label+' clipped labels')
  }
  function change(id){
    click(id)
    const data=wait(()=>{
      const p=request(56)
      if(!p||p.id<=acknowledged)return
      const raw=p.values.slice(3,7).map(Number),fields=profile(raw)
      const changed=fields.some((n,i)=>n!==prior[i])
      reply(p,raw)
      if(changed)return fields
    },'no client save after '+id)
    assert.deepEqual([data[0]&31,data[1]&0x1ffff800,data[2]],[31,0x1ffff800,0x1ffff800],'guide progress')
    return data
  }
  function measure(page){
    const poses=[]
    for(let i=0;i<=30;i++){
      if(i) tick()
      const paint=flattenScenePaint(c.playGet({view:true}).scene)
      const joints=paint.filter(n=>n.name?.startsWith('scene_')&&n.visibleInHierarchy!==false)
      assert(joints.length>=2,page+' has no live wallpaper')
      poses.push(JSON.stringify(joints.map(n=>n.matrix)))
    }
    const updates=poses.slice(1).filter((n,i)=>n!==poses[i]).length
    motion.push({page,samples:30,updates})
    console.log('motion',page,updates)
    report()
  }
  async function equip(index,label){
    const data=change('wall'+index)
    assert.deepEqual(data.slice(0,3),[31,0x1ffff81f,0x1ffff800])
    assert.equal((data[3]&0x1ffffff)===0,index===0,'default restores discovery order')
    assert.equal(data[3]>>>27,2,'wallpaper changed avatar')
    wait(()=>lookup('quick.wall0'),'panel did not reappear after '+keys[index])
    await shot(label,index,true)
    return data
  }
  c.playStart({canvasId})
  try{
    for(const key of ['tetris_lobby_me','tetris_seat'])c.playServerSet('PlayerSelf',key,seat)
    tick(42)
    wait(()=>logs().some(s=>s.includes('art ready sheets=')),'preload',180)
    assert(logs().some(s=>s.includes('fp='+fp)),'stale simulator build')
    const read=wait(()=>request(55),'missing archive read')
    if(onReady==='motion'||onReady==='restore-favor'){
      reply(read,oldSave)
      wait(()=>lookup('quick.roster'),'home not ready',180)
      const label=key=>c.playGet({view:true}).scene.nodes.find(n=>n.name===key)?.text
      if(onReady==='restore-favor'){
        click('roster')
        assert.equal(label('lookSource'),'青睐中 · 甘雨')
        click('pick4')
        assert.equal(label('favorLabel'),'正在青睐')
        await shot('03-restored-favorite',2)
        return
      }
      measure('home')
      click('roster')
      measure('roster')
      click('details')
      measure('details')
      click('dismiss')
      click('more')
      click('music')
      measure('music')
      click('dismiss')
      click('close')
      click('help')
      measure('help')
      check()
      assert(motion.every(m=>m.updates>=14&&m.updates<=16),'expected 15 moving frames per second')
      click('dismiss')
      click('roster')
      assert.equal(label('favorLabel'),'正在青睐')
      click('pick4')
      assert.equal(label('lookSource'),'青睐中 · 纳西妲')
      await shot('01-before-choice',2)
      const profile=change('favor')
      assert.equal(label('favorLabel'),'正在青睐')
      assert.equal(profile[3]>>>27,7,'Ganyu preference not saved')
      await shot('02-favorite',2)
      click('pick1')
      assert.equal(label('lookSource'),'青睐中 · 甘雨')
      assert.equal(logs().filter(s=>s.endsWith('/view_quick_music')).length,1,'music module reloaded')
      return archive.at(-1).response.slice(3,7)
    }
    if(onReady==='earn'){
      // No points supplied. Drive a real practice board for a minute and
      // examine the client's automatic save while the piece is still live.
      reply(read,oldSave)
      click('start')
      wait(()=>lookup('g1_piece1'),'practice did not start')
      let packet
      for(let step=0;step<24;step++){
        click(step%2?'right':'left')
        for(let j=0;j<50;j++)c.playStep(.1,quiet)
        const p=request(56)
        if(p&&packet?.id!==p.id){
          packet=p
          const raw=p.values.slice(3,7).map(Number),data=profile(raw)
          reply(p,raw)
          if((data[1]&16)!==0){
            const credit=(data[0]>>>5)|(data[3]&0x6000000)
            assert(credit>0&&credit<101**4)
            assert.equal(data[1]&15,0,'earning hearts granted a skin')
            assert(lookup('quick.hard'),'credit came after leaving practice')
            console.log('PASS active practice earned credit from zero',credit)
            report()
            return
          }
        }
      }
      assert.fail('no automatic save of active play')
    }
    if(!onReady){
      click('more')
      click('wallpaper')
      await shot('01-cold',0,true,true)
      click('wall3')
      await shot('02-locked',0)
      assert(lookup('lookScore')&&!lookup('quick.unlockLook'))
      assert(!request(56),'locked selection issued a save')
      click('dismiss')
      reply(read,oldSave,5)
      assert.deepEqual(states(),expected(0,true),'another seat granted progress')
      reply(read,oldSave)
      click('wall1')
      await shot('02a-ready',0)
      for(let i=1;i<=4;i++){
        if(i>1)click('pick'+i)
        const purchased=change('unlockLook')
        const balance=101**4-101**i
        assert.deepEqual(purchased,[31|((balance&0x1ffffff)<<5),0x1ffff810+(1<<i)-1,0x1ffff800,
          (balance&0x6000000)+(i>2?2<<27:0)])
        assert(!lookup('quick.unlockLook')&&lookup('quick.equipAvatar')&&lookup('quick.equipWall'))
        if(i===2){
          const portrait=change('equipAvatar')
          assert.equal(portrait[3]>>>27,2)
          await shot('02b-avatar',0)
        }
      }
      click('dismiss')
      await shot('03-unlocked',0,true)
      const equipped={}
      for(let i=1;i<=4;i++)equipped[keys[i]]=await equip(i,'0'+(i+3)+'-'+keys[i])
      await equip(0,'08-default')
      const selected=await equip(3,'09-reselect')
      click('dismiss')
      assert(lookup('quick.wallpaper'),'dismiss should return to more')
      click('close')
      assert(lookup('quick.start'),'close should return to home')
      await shot('10-home',3)
      tick(18)
      await shot('11-home-later',3)
      click('start')
      wait(()=>lookup('g1_piece1'),'no playable first piece')
      const left=lookup('g1_piece1').left
      click('right')
      assert(lookup('g1_piece1').left>left,'piece did not move')
      click('hard')
      assert(!lookup('g1_piece1')&&lookup('previewshine'),'hard drop did not enter the spawn delay')
      wait(()=>lookup('g1_piece1'),'no second piece')
      assert(lookup('quick.hard')&&lookup('usheart')&&!lookup('themheart'),'missing solo HUD')
      await shot('12-solo',3)
      assert.deepEqual(selected,equipped.columbina,'reselect changed the saved wallpaper')
      return equipped
    }
    // A new process-equivalent client reads the actual mobile write. Check
    // both the control state and the image underneath it before joining.
    reply(read,oldSave)
    wait(()=>lookup('quick.more'),'restored home did not finish loading')
    if(canvasId==='pc-16-9'){
      click('more')
      for(const event of ['Down','Up']){
        c.playKey('KeyboardCraftspersonKey4'+event,quiet)
        tick(2)
      }
      await shot('13-restored',3,true)
      click('dismiss')
      click('close')
    }
    let cursor=0
    function receive(){
      const list=[]
      for(const p of c.playGet().server.inbound){
        if(p.id<=cursor)continue
        cursor=p.id
        if(p.name===signal)list.push(p.values.map(Number))
      }
      return list
    }
    function rosterKey(){
      for(const event of ['Down','Up']){
        c.playKey('KeyboardCraftspersonKey16'+event,quiet)
        tick(2)
      }
      check()
    }
    return await onReady({click,lookup,tick,shot,receive,send,canvasId,rosterKey})
  }finally{
    c.playStop()
  }
}

async function versus(host,guest){
  const pair=[host,guest]
  const before={...relay}
  let version=0
  function room(stage,n){
    // v14 OPEN -> VOTE -> PLAY. Seat 1 hosts, seat 5 sends real inputs.
    const players=[1,5].slice(0,n),mode=n?1:0
    const members=[1,5].map(p=>p|(players.includes(p)?2<<5:0))
    const meta=mode|1<<5|stage<<10|mode<<13|(players[0]||0)<<14|60<<19
    const counts=n<<4|n<<8|2<<17
    version++
    for(const u of pair){
      u.send([0,0,60,version,meta,counts,0,0,0,0])
      u.send([0,0,61,version,(players[0]||0)|(players[1]||0)<<5,0,0,0,0,0])
      u.send([0,0,62,version,members[0]|members[1]<<7,0,0,0,0,0])
      u.send([0,0,63,version,0,0,0,0,0,0])
      u.tick(2)
    }
  }
  function play(n){
    for(let i=0;i<n;i++){
      for(const p of guest.receive())if([30,31].includes(p[2])){
        host.send(p)
        if(p[2]===30)relay.input++
      }
      host.tick()
      for(const p of host.receive())if([32,33,36,20].includes(p[2])){
        guest.send(p)
        relay.state++
      }
      guest.tick()
    }
  }
  room(0,0)
  const outgoing=pair.map(u=>u.receive())
  const seed=outgoing[0].findLast(p=>p[2]===54&&p[3]===15108)
  assert(seed,'roster portrait seed')
  guest.send([1,0,70,1,seed[3],seed[4],0,0,0,0])
  for(const [i,list] of outgoing.entries()){
    const face=list.findLast(p=>p[2]===54&&p[3]===15110)
    assert.equal(face?.[4],2,'new client did not restore the selected portrait')
    pair[1-i].send([face[0],0,70,face[0],face[3],face[4],0,0,0,0])
  }
  for(const u of pair){
    u.tick(8)
    assert(u.lookup('quick.coop')&&u.lookup('quick.versus'),'missing multiplayer vote')
    const index=u===host?3:4
    await u.shot('14-vote-'+keys[index],index)
    u.click('roster')
    u.click('pick2')
    assert(u.lookup('quick.equipAvatar'))
    u.click('equipWall')
    await u.shot('14-role-'+keys[index],2)
    u.click('pick'+index)
    u.click('equipWall')
    u.click('dismiss')
    assert(u.lookup('quick.versus')&&u.lookup('quick.roster'),'return to ballot')
  }
  host.click('versus')
  room(1,1)
  guest.click('versus')
  room(1,2)
  room(3,2)
  play(30)
  for(const u of pair){
    u.click(u===host?'right':'left')
    u.click('hard')
  }
  play(32)
  assert(relay.input>before.input&&relay.state>before.state,'missing relayed controls or match state')
  for(const u of pair){
    assert(u.lookup('usheart')&&u.lookup('themheart')&&u.lookup('quick.hard'),'missing two-board HUD')
    const index=u===host?3:4
    await u.shot('15-versus-'+keys[index],index)
    if(u.canvasId.startsWith('pc-'))u.rosterKey()
    else u.click('roster')
    u.click('pick'+index)
    await u.shot('16-role-'+keys[index],index)
    u.click('dismiss')
    assert(u.lookup('quick.hard')&&u.lookup('quick.roster'),'return to match')
  }
}

if(motionOnly){
  const profile=await run('pc-21-9',[31,0x1ffff812,0x1ffff800,2**20+19**5],1,'motion')
  await run('mobile-16-9',profile,1,'restore-favor')
  console.log('PASS',tag,fp,'motion and favorite')
  process.exit(0)
}
await run('mobile-16-9',[31,0x1ffff800,0x1ffff800,0],1,'earn')
// IDs 12..29 are all discoverable events. The first eleven are built in.
const credit=101**4-1
const saved=await run('mobile-16-9',[31|((credit&0x1ffffff)<<5),0x1ffff810,0x1ffff800,credit&0x6000000])
// playSetCanvas starts a fresh runtime. Replay each pair from the saved
// preferences instead of resizing a running match or a captured image.
for(const [a,b] of [['pc-16-9','mobile-4-3'],['mobile-4-3','mobile-16-9'],['pc-21-9','mobile-19.5-9']]){
  await run(a,saved.columbina,1,host=>run(b,saved.ganyu,5,guest=>versus(host,guest)))
}
assert.equal(moduleFingerprint(root).fp,fp,'Lua changed during replay')
console.log('PASS',tag,fp,frames.length+' frames',out)
