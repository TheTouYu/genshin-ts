import assert from 'node:assert/strict'
import {exerciseTactics,challengeIce,finishMatch,voltTrial,giftTrial,pairTrial,together} from './element-duel.mjs'
import {handbook} from './handbook.mjs'
import {pauseTrial} from './quick-pause.mjs'
// Long cases first so a full pass does not finish on one idle worker.
export const quickSuites=Object.freeze([
  'rounds','burst','finish','last','gift','crowd','six','grow','quicken','hyper','combo','volts','mixed','active','waiting',
  'solo','lessons','shield','fresh','burgeon','goals','together','ice','chat','return','settle','audio',
  'multi','keys','switch','demo','folio','handbook','elements','rewards','lone','pause',
])
export function run({client,frame,ctl,has}) {
  const test=process.argv.find(x=>x.startsWith('--suite='))?.slice(8)
  const mobile='mobile-16-9', pc='pc-16-9'
  const click=(x,id)=>{
    x.check()
    const before=new Map(vfx(x,10001050).map(e=>[e.id,e.generation]))
    x.click('quick.'+id)
    x.check()
    const fresh=vfx(x,10001050).filter(e=>before.get(e.id)!==e.generation)
    assert.equal(fresh.length,1,'expected one click effect for '+id+' player '+x.id)
    assert(fresh[0].playSoundEffect)
  }
  const soundCount=(x,id)=>x.c.playGet().audio.recent.filter(e=>Number(e.audioId)===id).length
  const exists=(x,id)=>ctl(x,'quick.'+id)
  // Wait for an actual piece in the current control tree. At 30 Hz the preview is 24 frames.
  const readyPiece=(x,step=(n)=>x.step(n),budget=30)=>{
    for(let i=0;i<=budget;i+=3){
      if(ctl(x,'g1_piece1'))return i
      if(exists(x,'again'))return -1
      step(3)
    }
    x.check()
    assert.fail('no active player piece after preview '+x.id+' '+x.logs().slice(-5))
  }
  const vfx=(x,id)=>x.c.playGet().effects.filter(e=>e.animationId===id)
  function checkVfx(x,id,count){
    const list=vfx(x,id)
    assert.equal(list.length,count,JSON.stringify([id,list,x.logs().filter(m=>/pulse|platform fail/.test(m))]))
    for(const e of list)assert(e.playSoundEffect&&e.layer==='AboveAllControls'&&e.kind==='animation')
    return list
  }
  assert(!test||quickSuites.includes(test),'unknown quick-play suite')
  if(test==='handbook')return handbook({client,frame,ctl,has,click,exists,readyPiece})
  if(test==='pause')return pauseTrial({client,frame,ctl,has,click,exists,readyPiece})
  const keys={left:'A',right:'D',rot:'W',soft:'S',hold:'F',hold2:'G',hard:'X',skill:'Z'}
  function checkKeys(x,desktop){
    const scene=x.scene()
    for(const [k,key] of Object.entries(keys)){
      const label=scene.find(n=>n.name==='key_'+k+'Letter')
      const present=desktop&&exists(x,k)
      assert.equal(label?.text,present?key:undefined,`player ${x.id} ${k} key`)
    }
  }
  const cleanPad=x=>{
    const visible=x.scene().filter(n=>['角色','回主页','◀','▶','存取'].includes(n.text))
    assert.deepEqual(visible.map(n=>n.name),[],'legacy pad visible')
    for(const [label,names] of [['存取一',['savetag']],['存取二',['save2tag']],['存入',['holdLabel']],
      ['存满可换',['holdWait']],['旋转',['rotLabel']],['直落',['hardLabel']]]) {
      const n=x.scene().filter(v=>v.text===label)
      assert.deepEqual(n.map(v=>v.name).sort(),names)
    }
    assert(exists(x,'slot1')&&!exists(x,'slot2')&&!exists(x,'hold2'),'only the first empty slot is active')
  }
  if(test==='lone'){
    for(const canvas of [mobile,pc]){
      const x=client(1,canvas)
      const leaveSignals=()=>x.recv().filter(v=>[44,50,51].includes(v[2])).map(v=>v.slice(2,4))
      frame([x],{})
      assert(exists(x,'start')&&!exists(x,'online'),'no multiplayer entry for a lone player')
      frame([x],{roster:[1,5]})
      click(x,'versus')
      assert(!exists(x,'leaveVote'),'OPEN has no confirmed seat yet')
      frame([x],{stage:1,players:[1],watch:[5],roster:[1,5]})
      assert(!exists(x,'leaveVote'),'a watcher is still in the room')
      x.key(22)
      assert.deepEqual(leaveSignals(),[])
      frame([x],{stage:1,players:[1]})
      assert(has(x,'回主页')&&exists(x,'leaveVote')&&!has(x,'等人加入'))
      click(x,'rules');click(x,'rule2')
      assert(exists(x,'leaveVote')&&has(x,'已投 限时 · 比消行'))
      const boxes=new Map(x.controls().map(n=>[n.name,n.box]))
      const clear=(left,right)=>{
        const a=boxes.get(left),b=boxes.get(right)
        assert(a&&b&&a.left+a.width<b.left,left+' should clear '+right)
      }
      clear('leaveVotetip1o','myPickborderL')
      clear('myPickborderR','flourish-1wire')
      x.shot('lone-vote')
      if(canvas===pc)x.key(22)
      else click(x,'leaveVote')
      assert.deepEqual(leaveSignals(),[[44,1]])
      frame([x],{stage:1,players:[1]}) // Old snapshot pending server acknowledgement.
      assert(has(x,'正在退出')&&!exists(x,'start')&&!exists(x,'versus'))
      frame([x],{})
      frame([x],{})
      assert(exists(x,'start')&&!exists(x,'versus')&&!exists(x,'online'))
      assert(!x.c.playGet().server.inbound.some(s=>s.name==='tetris_settle'))
      x.shot('lone-home')
      x.c.playStop()
    }
    return
  }
  if(test==='settle'){
    const host=client(1,mobile),visitor=client(5,pc)
    const label=u=>u.scene().find(n=>n.name==='stageLabel')?.text
    const sends=u=>u.c.playGet().server.inbound.filter(s=>s.name==='tetris_settle')
    const q=u=>{u.c.playKey('KeyboardCharacterSkill2KeyDown',{observe:false});u.step(2)}
    const advance=u=>{for(let i=0;i<64;i++)u.c.playStep(1,{observe:false});u.step(2);u.check()}
    assert(ctl(host,'stageLockPlate')&&label(host)==='结算')
    click(host,'settle')
    assert.match(label(host),/^还需 \d+ 秒$/)
    assert(!ctl(host,'stageLockPlate'))
    host.shot('60-countdown')
    for(const u of [host,visitor]){advance(u);assert.equal(label(u),'结算');assert(!ctl(u,'stageLockPlate'));assert.equal(sends(u).length,0)}
    click(host,'settle');click(host,'settle')
    assert.equal(label(host),'同步座位中')
    assert.equal(sends(host).length,0,'an absent room frame is not a single-player room')
    frame([host,visitor],{players:[1],watch:[5],stage:3,mode:0})
    click(host,'settle');assert.equal(label(host),'同意全房结算')
    host.shot('61-confirm')
    click(host,'settle')
    const relay=(x,y)=>{
      for(const p of x.recv())if(p[2]===54&&p[3]>=0x40000000)y.send([x.id,0,70,x.id,p[3],p[4],0,0,0,0])
      y.step(3)
    }
    relay(host,visitor)
    assert.equal(label(visitor),'结算 1/2')
    visitor.shot('62-watching')
    q(visitor);q(visitor);relay(visitor,host)
    assert.equal(label(host),'撤回 2/2')
    assert.equal(sends(host).length,0)
    host.step(36);host.check()
    assert.equal(sends(host).length,1)
    assert.deepEqual(sends(visitor),[])
    assert.equal(label(host),'已提交结算')
    click(host,'settle');assert.equal(sends(host).length,1)
    for(const u of [host,visitor])u.c.playStop()
    const one=client(1,pc)
    frame([one],{})
    click(one,'more')
    advance(one)
    q(one);assert.equal(label(one),'确认结算')
    one.shot('63-solo')
    click(one,'settle')
    q(one)
    assert.equal(sends(one).length,1)
    assert.deepEqual(sends(one)[0].values.map(Number),[1])
    // No server acknowledgement in the simulator. A lost request must leave a
    // way to retry, while the timeout itself must never submit another signal.
    for(let i=0;i<6;i++)one.c.playStep(1,{observe:false})
    one.step(2);one.check()
    assert.equal(label(one),'结算可重试')
    assert.equal(sends(one).length,1)
    q(one);assert.equal(label(one),'确认结算')
    assert.equal(sends(one).length,1)
    click(one,'settle')
    assert.equal(label(one),'已提交结算')
    assert.equal(sends(one).length,2)
    assert.deepEqual(sends(one)[1].values.map(Number),[1])
    one.c.playStop()
    return
  }
  if(test==='audio'){
    const x=client(1,pc)
    const sounds=()=>x.c.playGet().audio.recent.map(e=>Number(e.audioId))
    assert.deepEqual(x.c.playGet().effects,[])
    click(x,'start')
    console.log('start pulse',checkVfx(x,10001050,1)[0].matrix)
    x.key(36);x.key(39);x.key(41);x.step(5)
    const rows=checkVfx(x,10001148,4)
    console.log('opening rows',rows.map(e=>e.matrix.ty))
    assert.equal(new Set(rows.map(e=>e.matrix.ty)).size,4)
    x.step(3)
    assert.deepEqual(checkVfx(x,10001148,4).map(e=>e.generation),rows.map(e=>e.generation))
    x.step(20)
    checkVfx(x,10001148,0)
    checkVfx(x,10001050,0)
    assert(exists(x,'hold'))
    x.key(12)
    assert.equal(soundCount(x,50931),1,'missing failed cast')
    const before=sounds().length
    x.c.playKey('KeyboardCharacterSkill4KeyDown',{observe:false})
    x.step();x.c.playKey('KeyboardCharacterSkill4KeyUp',{observe:false})
    x.key(41);x.step(5)
    assert(ctl(x,'pollen1core'),'no flight after double')
    x.shot('charge-flight')
    x.step(5);x.check()
    const drop=sounds().slice(before)
    console.log('double rows',checkVfx(x,10001148,2).map(e=>e.matrix.ty))
    console.log('double clear',drop)
    assert.deepEqual(drop.filter(id=>[50941,30119,50938,40001].includes(id)),[50941,30119,50938])
    x.step(5)
    assert(x.scene().some(n=>n.name==='gain'&&n.text==='+35'),'actual award includes the lock')
    x.shot('charge-receipt')
    x.key(27);x.key(27);x.key(27)
    assert.equal(soundCount(x,50416),1,'repeated charge')
    const ring=checkVfx(x,10001012,1)[0]
    console.log('charged pulse',ring.matrix)
    x.step(2)
    assert.equal(checkVfx(x,10001012,1)[0].generation,ring.generation)
    x.key(12);x.step(4);x.key(38)
    checkVfx(x,10001012,0)
    assert.equal(soundCount(x,50072),1)
    x.key(27);x.key(27)
    assert.equal(soundCount(x,50416),2,'recharge after cast')
    assert.equal(soundCount(x,50939),0)
    x.step(397)
    assert(ctl(x,'coolTimer')&&ctl(x,'coolArc'))
    x.shot('cooldown')
    x.step(173);x.check()
    console.log('skill cycle',sounds().join(','))
    assert.equal(soundCount(x,50939),1,'one ready sound on cooldown end')
    assert(checkVfx(x,10001012,1)[0].generation>ring.generation)
    assert.deepEqual(x.logs().filter(m=>m.includes('platform fail')),[])
    x.c.playStop()
    return
  }
  if(test==='rewards'){
    const x=client(1,mobile)
    // The title demo now spends runes instead of sending a stone garbage row.
    // Both opening reactions must actually play without claiming the player's rewards.
    const demo=new Set()
    for(let i=0;i<31;i++){
      x.step(4)
      for(const n of x.scene())if(/^demo[12]reactname$/.test(n.name))demo.add(n.text)
    }
    assert(demo.has('融化')&&demo.has('感电'),'missing live exhibition reactions')
    assert(!x.logs().some(m=>m.includes('ach sent id=')),'attract mode awarded a player achievement')
    assert(!ctl(x,'achName'))
    x.shot('14-exhibition')
    const reads=()=>x.c.playGet().server.inbound.filter(s=>s.name==='tetris_ach'&&Number(s.values[0])===6).length
    click(x,'more')
    click(x,'help')
    click(x,'dismiss')
    assert.equal(reads(),0,'closing the directory must not grant a reading achievement')
    click(x,'help');click(x,'forward');click(x,'previous')
    assert.equal(reads(),0,'paging the directory must not count as reading')
    click(x,'read1')
    assert(has(x,'消行')&&exists(x,'catalog'))
    assert.equal(reads(),1,'opening a handbook entry must count')
    click(x,'forward')
    assert.equal(reads(),1,'a second entry must not repeat the award')
    click(x,'dismiss');click(x,'close')
    click(x,'start');click(x,'rot');click(x,'right');click(x,'hard')
    x.step(30)
    assert(exists(x,'hold'))
    cleanPad(x)
    // Emulate the targeted server reply, never grant a trophy in production Lua.
    const signal=id=>x.c.playServerSend('tetris_ach_toast',[id])
    signal(4);signal(4)
    x.step(10)
    assert.equal(soundCount(x,50298),1)
    assert.equal(soundCount(x,40001),0,'achievement played the level-up sound')
    assert(has(x,'四行归元')&&has(x,'星银'),x.logs().filter(s=>s.includes('toast')))
    x.shot('14-silver')
    signal(5);signal(1)
    assert.equal(soundCount(x,50298),1,'queued toast played early')
    for(const [name,tag] of [['小草神的援手','bronze'],['提瓦特之巅','gold']]){
      x.step(93);assert(has(x,name))
      assert.equal(soundCount(x,50298),tag==='bronze'?2:3)
      x.shot('14-'+tag)
    }
    x.step(96)
    assert.equal(soundCount(x,50298),3)
    assert(!ctl(x,'achName'))
    console.log('exhibition',Array.from(demo),x.logs().filter(s=>s.includes('toast show')||s.includes('art ready')))
    x.c.playStop()
    return
  }
  if(test==='switch'){
    const x=client(1,process.argv.includes('--standard')?pc:'pc-21-9')
    const shots=[], sound=()=>x.c.playGet().audio.recent.map(v=>Number(v.audioId))
    const take=id=>{x.shot(id);shots.push(id)}
    x.step(42)
    take('home')
    const b=x.controls().find(n=>n.name==='quick.start').box
    for(const phase of ['move','down','up']){
      x.c.playPointer(phase,b.left+b.width/2,b.bottom+b.height/2,{observe:false})
      x.step()
      if(phase!=='up'){
        assert(ctl(x,'react_startstar1'),phase)
        take('start-'+phase)
      }
    }
    x.step(5)
    x.key(36);x.key(39);x.key(41)
    assert(has(x,'四消'))
    x.step(29)
    assert(exists(x,'hold'))
    take('solo')
    x.key(38);x.key(36);x.key(37);x.key(41)
    take('lock')
    assert(x.scene().some(n=>n.name.startsWith('impactaef')),'missing landing flash')
    assert(ctl(x,'hardhintRight'),'missing press halo')
    const drops=()=>x.logs().filter(l=>l.includes('harddrop rows=')).length
    const first=drops()
    assert(first>0)
    for(const id of [50942,50879,50949,50883,50941,30119,40054])assert(sound().includes(id),'missing cue '+id+' in '+sound())
    x.key(41)
    assert.equal(drops(),first,'double tap locked next piece')
    x.step(6);x.key(41)
    assert.equal(drops(),first,'queued an attack in the preview interval')
    assert(ctl(x,'previewshine')&&!ctl(x,'g1_piece1'))
    readyPiece(x)
    x.key(41)
    assert.equal(drops(),first+1,'drop lock did not expire')
    console.log('sound',sound().join(','))
    x.step(10)
    click(x,'back');click(x,'quit')
    x.step(4)
    assert(exists(x,'start'))
    take('return')
    click(x,'start')
    x.step(5)
    assert(exists(x,'hold'))
    click(x,'back');click(x,'quit')
    x.step(5)
    assert(exists(x,'start'))
    const logs=x.logs().filter(m=>/session screen=|art ready|art switch|mode menu/.test(m))
    const changes=logs.filter(m=>m.includes('art switch'))
    const ready=logs.filter(m=>m.includes('art ready sheets='))
    assert.equal(ready.length,1)
    const [,sheets,cells]=ready[0].match(/sheets=(\d+) cells=(\d+)/)
    assert.equal(Number(sheets),21)
    assert.equal(Number(cells)+Number(sheets),3000,ready[0])
    assert(changes.length>=6&&changes.every(m=>m.endsWith('new=0')),changes)
    assert(!logs.some(l=>l.includes('session screen=local')),logs)
    console.log('transitions',logs.join(' | '))
    x.check()
    x.c.playStop()
    return
  }
  if(test==='folio'){
    const x=client(1,mobile)
    click(x,'more')
    click(x,'roster')
    x.shot('10-roster')
    assert(has(x,'所闻遍计')&&has(x,'接管 10 秒')&&has(x,'冷却 18 秒'))
    click(x,'details')
    x.shot('10-detail')
    for(const [i,name] of ['刻晴','少女','甘雨'].entries()){
      click(x,'pick'+(i+2))
      assert(has(x,name)&&has(x,'敬请期待'))
      x.shot('10-role-'+(i+2))
    }
    click(x,'dismiss')
    assert(exists(x,'help'))
    click(x,'help')
    assert(has(x,'11 条未读')&&exists(x,'read1'))
    x.shot('11-catalog')
    click(x,'read1')
    for(let i=1;i<=3;i++){
      x.shot('11-guide-'+i)
      assert(has(x,['消行','存取','配合'][i-1]))
      click(x,'forward')
    }
    click(x,'previous')
    assert(has(x,'配合'))
    click(x,'pick1')
    assert(has(x,'消行'))
    click(x,'catalog')
    assert(has(x,'7 条未读')&&!exists(x,'read1'))
    click(x,'dismiss')
    click(x,'ai')
    x.step(34)
    click(x,'rot');click(x,'right');click(x,'hard')
    x.step(31)
    click(x,'hold')
    x.shot('12-ai')
    checkKeys(x,false)
    x.c.playStop()
    return
  }
  if(test==='keys'){
    const x=client(1,pc)
    const press=action=>{
      for(const phase of ['Down','Up']){
        x.c.playKey('Keyboard'+action+'Key'+phase,{observe:false})
        x.step(2)
        x.check()
      }
    }
    click(x,'more');click(x,'ai')
    x.step(35)
    x.shot('12-first')
    checkKeys(x,true)
    press('MoveForward');press('MoveRight');press('Drop')
    assert(has(x,'四消'))
    x.step(27)
    press('Interact')
    assert(ctl(x,'savetet4'))
    for(const action of ['MoveLeft','Drop','MoveRight','MoveBackward','Drop','MoveLeft','Drop'])press(action)
    x.step(8)
    x.shot('12-keys')
    checkKeys(x,true)
    x.key(27);x.key(27)
    assert.equal(soundCount(x,50416),1,'one full charge sound for the player')
    assert.equal(soundCount(x,50939),0,'full and ready played together')
    checkVfx(x,10001012,1)
    x.step(15) // the surface catches up after contact
    x.shot('13-ready')
    assert(!ctl(x,'bloomName')&&ctl(x,'readyLight1'))
    x.key(12)
    x.step(6)
    assert.equal(soundCount(x,50072),1,'one cast sound')
    console.log('charge/cast',x.c.playGet().audio.recent.map(e=>e.audioId).join(','))
    x.shot('13-castAI')
    assert(ctl(x,'bloomName'))
    press('MoveLeft')
    assert(ctl(x,'efx_cast')&&ctl(x,'vine1_line1'),'do not reclaim controls during burst freeze')
    x.step(12)
    assert(!ctl(x,'efx_cast')&&ctl(x,'vine1_line1'),'the vine survives the freeze')
    press('MoveLeft')
    assert(!ctl(x,'bloomName')&&!ctl(x,'vine1_line1'))
    click(x,'back');click(x,'quit')
    click(x,'start')
    x.step(10)
    x.shot('12-solo')
    x.key(15)
    assert(has(x,'玩法说明'))
    x.key(15)
    assert(exists(x,'hold'))
    x.key(16)
    assert(has(x,'角色技能'))
    x.key(16)
    assert(exists(x,'hold'))
    x.c.playStop()
    return
  }
  // Mirror room relay 54 → 70 before anyone presses a button. Inspecting the
  // actual inbound packet keeps the per-client cursor for ballot checks intact.
  function portrait(x,k) {
    const anchor=x.controls().find(n=>n.name?.startsWith(k+'Portrait@avatar'))
    assert(anchor,'missing '+k+' on '+x.id)
    const art=anchor.name.split('@')[1]+'p'
    return x.scene().filter(n=>n.name.startsWith(art)).map(n=>[n.name.slice(art.length),n.imageColor]).sort()
  }
  const syncPortraits=list=>{
    const leader=list[0]
    const share=leader.c.playGet().server.inbound.map(p=>p.values.map(Number))
      .findLast(v=>v[2]===54&&v[3]===15108)
    assert(share,'missing portrait seed')
    for(const x of list.slice(1)){
      x.send([leader.id,0,70,leader.id,share[3],share[4],0,0,0,0])
      x.step(2);x.check()
    }
    const faces=x=>x.controls().filter(n=>/^member\d+Portrait@avatar\d$/.test(n.name))
      .map(n=>n.name).sort()
    const reference=faces(leader)
    assert(reference.length>=list.length)
    for(const x of list.slice(1))assert.deepEqual(faces(x),reference,'ballot portraits diverged')
    console.log('portrait colors agree across',list.length,'clients')
  }
  if(test==='chat'){
    // Probe the real pixel and cursor masks at several physical aspect ratios.
    // All views exercise the same in-memory build as live multiplayer.
    for(const canvas of ['pc-16-9','pc-21-9','pc-3440-1440','mobile-16-9','mobile-4-3','mobile-19.5-9','mobile-2400-1080']){
      const x=client(1,canvas),room={players:[1,5,3,6],mode:0}
      x.shot('chat-home')
      frame([x],{roster:room.players});x.step(6)
      click(x,'rules')
      x.shot('chat-choices')
      click(x,'rule6');click(x,'coop')
      frame([x],{...room,stage:2});x.step(5)
      assert(exists(x,'left')&&exists(x,'hard'))
      x.shot('chat-practice')
      frame([x],{...room,stage:3});x.step(33)
      assert(exists(x,'hard')&&exists(x,'settle'))
      x.shot('chat-players')
      click(x,'hard');x.step(31)
      x.shot('chat-ingame')
      x.c.playStop()
    }
    return
  }
  if(test==='return'){
    // A v9 device log ends eight seconds after returning to the title. Exercise
    // the same late frames and full menu round trips, without releasing the app.
    const x=client(1,mobile),homes=[]
    for(let i=0;i<6;i++){
      if(i%2===0)click(x,'start')
      else {click(x,'more');click(x,'ai')}
      if(!i)for(const k of [36,39,41])x.key(k)
      x.step(i?10:48);x.check()
      click(x,'hard');x.step(3)
      click(x,'back');click(x,'quit')
      x.step(10);x.check()
      assert(exists(x,'start')&&!exists(x,'hard'))
      homes.push(x.controls().length)
      if(i===0||i===5){
        x.step(258);x.check()
        assert(exists(x,'start')&&ctl(x,'demo1v1')&&ctl(x,'demo2v1'))
        x.shot('return-'+(i+1))
      }
    }
    console.log('home after returns',homes.join(','))
    assert(Math.max(...homes)-Math.min(...homes)<15,'title controls kept growing '+homes)
    assert(!x.logs().some(t=>/platform fail inst/.test(t)))
    x.c.playStop()
  }
  if(test==='demo'){
    const x=client(1,mobile)
    const cues=()=>x.c.playGet().audio.recent.map(v=>Number(v.audioId))
    const events=new Set(),cleared=new Set(),reactions=new Set(),runes=new Set()
    const mark=()=>{
      for(const v of cues())events.add(v)
      for(const n of x.scene()){
        if(/^demo[12]reactname$/.test(n.name))reactions.add(n.text)
        if(/^demo[12]rune/.test(n.name))runes.add(n.imageId)
      }
      for(const v of vfx(x,10001148))cleared.add(v.matrix.tx)
    }
    for(let i=0;i<32;i++){
      x.step(4);x.check()
      mark()
      if(i%4===2){
        const nodes=x.scene()
        const front=nodes.find(n=>n.name==='startshade1')
        const blocks=nodes.filter(n=>/^demo[12]/.test(n.name))
        // Studio lists the front of the sibling stack first (smaller z).
        const backButton=nodes.find(n=>n.name==='moreborderC')
        assert(front&&backButton&&blocks.length>100&&blocks.every(n=>n.z>Math.max(front.z,backButton.z)),
          'title buttons covered by dynamic blocks')
        x.shot('demo-'+i)
      }
    }
    console.log('exhibition events',Array.from(events).join(','),'reactions',[...reactions],'runes',[...runes])
    assert(reactions.has('融化')&&reactions.has('感电')&&runes.size>=2,'live elemental title exhibition')
    for(const id of [50883,30119,40054,40017,50928,50949,20004])assert(events.has(id),'missing sound '+id)
    assert.equal(cleared.size,2,'both demo boards should clear')
    const audioBefore=cues()
    click(x,'more')
    checkVfx(x,10001148,0)
    assert(!ctl(x,'demo1bodya')&&!ctl(x,'demo2bodya'))
    const after=cues()
    x.step(60)
    assert.deepEqual(cues(),after,'audio continued in More')
    assert(audioBefore.length>0)
    const y=()=>x.controls().find(n=>n.name==='actor.square').box.bottom
    click(x,'motion');assert(has(x,'角色动画　关'))
    x.shot('motion-off')
    click(x,'close')
    const rest=y()
    x.step(15);assert.equal(y(),rest,'static comparison must stay still')
    click(x,'more');click(x,'motion');click(x,'close')
    const first=y()
    x.step(12)
    assert.notEqual(y(),first,'actor motion must resume')
    x.check()
    x.c.playStop()
    return
  }
  if(test==='crowd'){
    // Six isolated Lua VMs. The only server substitutes are the v14 room snapshot
    // and the relay fan-out. Don't synthesize any player's ready or game input.
    const players=[1,5,3,4,6,7]
    const clients=players.map((id,i)=>client(id,i%2?pc:mobile))
    const h=clients[0]
    const requirePacket=(x,k)=>{
      const packet=x.recv().findLast(p=>p[2]===k)
      assert(packet,'player '+x.id+' missing '+k)
      return packet
    }
    frame(clients,{})
    syncPortraits(clients)
    click(h,'coop')
    requirePacket(h,42)
    frame(clients,{players:[1],stage:1})
    for(const x of clients.slice(1)){click(x,'coop');requirePacket(x,43)}
    frame(clients,{players,stage:1})
    for(const x of clients){
      x.step(41)
      assert.equal(requirePacket(x,47)[4],0)
    }
    frame(clients,{players,stage:1,coop:6})
    h.step(37)
    requirePacket(h,49)
    frame(clients,{players,stage:2})
    const forward=x=>{
      const v=requirePacket(x,53)
      for(const y of clients)if(y!==x){
        y.send([x.id,0,69,x.id,v[3],v[4],v[5],v[6],0,0])
        y.step(1)
      }
    }
    for(let i=0;i<6;i+=2){
      const a=clients[i],b=clients[i+1]
      assert(!exists(a,'rot')&&!exists(b,'right'))
      click(b,'rot');forward(b)
      click(a,'right');click(a,'hard');forward(a)
      assert(has(a,'四消')&&has(b,'四消'))
      for(const y of clients.slice(i+2))assert(!has(y,'四消'),'cross-pair leak')
    }
    for(const x of clients){x.step(35);assert.equal(requirePacket(x,48)[4],1)}
    console.log('six actual ballots, three independent clears, six ready packets')
    const relay=(list,n)=>{
      for(let j=0;j<n;j++){
        for(const x of list.slice(1))for(const v of x.recv())if([30,31].includes(v[2]))h.send(v)
        h.step()
        for(const v of h.recv())if([32,33,36].includes(v[2]))for(const y of list.slice(1))y.send(v)
        for(const x of list.slice(1))x.step()
      }
    }
    frame(clients,{players,stage:3})
    relay(clients,42)
    for(let i=0;i<6;i++)click(clients[i],i%2?'rot':'hard')
    relay(clients,30)
    for(let n=0;n<3;n++){
      for(const i of [0,2,4])click(clients[i],'hard')
      relay(clients,30)
    }
    clients.forEach((x,i)=>{x.check();assert(has(x,'我'));checkKeys(x,i%2===1)})
    h.shot('six-coop')
    let round=1
    for(const size of [4,5,6]){
      const group=clients.slice(0,size)
      const list=players.slice(0,size)
      frame(group,{players:list,mode:1,stage:3,round:++round})
      relay(group,29)
      const split=group.map(x=>[exists(x,'left'),exists(x,'rot')])
      assert(split.every(([a,r])=>a||r))
      const singles=split.filter(([a,r])=>a&&r).length
      assert.equal(singles,8-size,'solo roles in '+size)
      for(let i=0;i<size;++i){const x=group[i];click(x,split[i][0]?'hard':'rot');x.check()}
      relay(group,19)
      console.log('pvp',size,'solo',singles,'clients',group.map(x=>x.id))
      group.forEach((x,i)=>checkKeys(x,i%2===1))
      group[size-1].shot('versus-'+size)
    }
    for(const x of clients){x.check();x.c.playStop()}
  }
  if(!test||test==='solo'){
    const x=client(1,mobile)
    x.step(8)
    x.shot('01-home')
    click(x,'more')
    x.shot('03-more')
    click(x,'close')
    click(x,'start')
    x.step(35)
    x.shot('05-open')
    click(x,'rot')
    click(x,'right')
    click(x,'hard')
    assert(has(x,'四消'))
    x.shot('05-clear')
    x.step(26)
    cleanPad(x)
    x.shot('02-solo')
    assert(!ctl(x,'savetet1'),'slot starts empty')
    click(x,'hold')
    assert(ctl(x,'savetet1'),'hold must draw the current piece')
    for(const dx of [0,3,-3,1,-2,3,-3,2,0,-2,2,3,-1]){
      for(let i=0;i<Math.abs(dx);i++)click(x,dx>0?'right':'left')
      click(x,'hard')
      readyPiece(x)
    }
    x.step(10)
    x.shot('02-locked')
    const energy=()=>x.scene().find(v=>v.name==='activeSkillwater')
    const start=energy()
    assert(start&&!ctl(x,'energyValue'))
    assert.equal(start.fillType,'Vertical')
    assert.equal(start.fillVerticalType,'Bottom')
    assert(start.fillAmount>0&&start.fillAmount<1)
    x.key(27)
    assert.equal(energy().fillAmount,start.fillAmount,'water rose before contact')
    x.step(15)
    assert(energy().fillAmount>start.fillAmount)
    console.log('charge level',start.fillAmount,energy().fillAmount)
    x.shot('02-charge')
    x.key(27)
    x.step(15)
    assert.equal(energy().fillAmount,1)
    assert(ctl(x,'readyLight1')&&!ctl(x,'bloomName'))
    assert.equal(soundCount(x,50416),1)
    click(x,'skill')
    assert.equal(soundCount(x,50072),1)
    for(let i=1;i<=8;i++){
      x.step(5)
      assert(ctl(x,'bloomName')&&ctl(x,'vine1_line1')&&ctl(x,'activeTimer')&&ctl(x,'activeArc'))
      x.shot('13-cast-'+i)
    }
    assert(x.logs().some(t=>t.includes('skill cast slot=1')&&t.includes('ok=true')))
    x.step(18)
    assert(ctl(x,'vine1_line1')&&!ctl(x,'bloomName'))
    x.shot('13-sustain')
    click(x,'left')
    assert(!ctl(x,'vine1_line1')&&x.logs().some(t=>t.includes('skill giveback')))
    click(x,'back')
    click(x,'quit')
    assert(exists(x,'start'))
    click(x,'more'); click(x,'ai')
    x.step(6)
    assert(exists(x,'hard')&&has(x,'AI'))
    cleanPad(x)
    x.shot('03-ai')
    click(x,'back');click(x,'quit')
    assert(exists(x,'start'))
    click(x,'start')
    for(let i=0; i<30&&exists(x,'hard'); ++i){if(readyPiece(x)<0)break;x.key(41);x.step(5)}
    x.step(14)
    assert(exists(x,'again'),'local top-out did not produce the results screen')
    x.shot('09-local')
    click(x,'again')
    x.step(6)
    assert(exists(x,'hard')&&exists(x,'back'))
    x.c.playStop()
  }
  if(['mixed','fresh','shield'].includes(test))pairTrial({client,frame,ctl,has},test)
  if(test==='volts'||test==='combo')voltTrial({client,frame,ctl,has},test==='combo')
  if(test==='gift')giftTrial({client,frame,ctl,has})
  if(test==='last')finishMatch({client,frame,ctl,has},true,true)
  if(test==='finish')for(const versus of [true,false])finishMatch({client,frame,ctl,has},versus)
  if(test==='ice')for(const touch of [false,true])challengeIce({client,ctl,has},touch)
  if(['hyper','burgeon','grow','quicken'].includes(test))exerciseTactics({client,frame,ctl,has},false,test)
  if(test==='active'||test==='waiting')exerciseTactics({client,frame,ctl,has},test==='waiting')
  if(test==='together')together({client,frame,ctl,has})
  if(test==='burst'){
    const h=client(1,mobile),r=client(5,pc),w=client(8,mobile),clients=[h,r,w]
    const players=[1,5,3,4],roster=[1,5,3,4,8],watch=[8]
    frame(clients,{roster,players,watch,stage:3})
    let messages=0
    const tick=(n=1)=>{
      for(let j=0;j<n;j++){
        for(const u of [r,w])for(const v of u.recv())if([30,31].includes(v[2]))h.send(v)
        h.step()
        for(const v of h.recv())if([32,33,36,20].includes(v[2])){
          messages++
          for(const u of [r,w])u.send(v)
        }
        r.step();w.step()
      }
    }
    const key=(x,k)=>{
      const b='KeyboardCraftspersonKey'+k
      x.c.playKey(b+'Down',{observe:false});tick()
      x.c.playKey(b+'Up',{observe:false});tick(5)
    }
    tick(30)
    for(const x of clients)x.check()
    assert(exists(h,'hard')&&!exists(h,'rot')&&exists(r,'rot')&&!exists(r,'hard'))
    let contact
    // Play the opening bag, without setting energy, board or skill state on any client.
    for(const [idx,actions] of ['','','w','wa','','wwwddd','wdd','wdd','d','','','wwwddd','dd'].entries()){
      for(const k of actions)key(k==='w'?r:h,({w:36,a:38,d:39})[k])
      key(h,41)
      if(!contact){
        contact=['结晶','超导','蒸发','融化','感电','扩散','激化','燃烧','绽放','冻结','超载'].find(label=>clients.every(x=>has(x,label)))
        if(contact){console.log('shared contact',idx,contact);h.shot('23-contact')}
      }
      if(idx===5)r.shot('24-partner')
      if(idx===7)w.shot('25-spectator')
      assert(!ctl(h,'g1_piece1')&&ctl(h,'previewshine'),'did not lock piece '+idx)
      readyPiece(h,tick)
    }
    tick(18)
    for(const x of clients)x.check()
    assert(contact,'all three clients showed the same live reaction')
    // The special slot rotates once per bag. Finish charging from real locks
    // even when an early clear has become a contact-only reaction.
    for(let i=0;i<12&&!ctl(r,'readyLight1');i++){
      for(let n=0;n<3;n++)key(h,i%2?39:38)
      key(h,41)
      readyPiece(h,tick)
      tick(12)
    }
    assert(ctl(r,'readyLight1'),'charge from play')
    key(r,12)
    const pose=x=>{
      const parts=x.controls().filter(n=>/^g[1-4]_piece[1-6]$/.test(n.name))
      assert(parts.length>=8,'active pieces visible on '+x.id)
      for(const group of [1,2,3])assert(parts.some(n=>n.name==='g'+group+'_piece1'),'coop group '+group)
      for(const p of parts)assert(Number.isFinite(p.box?.left)&&Number.isFinite(p.box?.bottom))
      const time=x.scene().find(n=>n.name==='remaining')?.text
      assert.match(time,/^\d:\d\d$/)
      return [time,...parts.map(n=>[n.name,n.box.left,n.box.bottom])]
    }
    const start=clients.map(pose)
    for(const x of clients){
      assert(ctl(x,'efx_cast')&&ctl(x,'efx_s1_1')&&ctl(x,'efx_v1_stem1'),'freeze, spheres & vine '+x.id)
      x.shot('26-freeze-'+x.id)
    }
    key(h,41)
    assert.deepEqual(clients.map(pose),start,'freeze all views')
    tick(19)
    for(const x of [h,r])assert(exists(x,'left')&&exists(x,'rot')&&exists(x,'skill'))
    assert(!exists(w,'left')&&!exists(w,'rot'))
    key(r,39)
    key(h,36)
    tick(28)
    for(const x of clients){
      assert(!ctl(x,'efx_cast')&&ctl(x,'efx_v1_stem1'),'vine remains on '+x.id)
      assert.notEqual(x.scene().find(n=>n.name==='remaining')?.text,start[clients.indexOf(x)][0],'clock resumed on '+x.id)
      x.shot('27-sustain-'+x.id)
    }
    tick(190)
    for(const x of clients){
      assert(ctl(x,'efx_v1_stem1')&&!ctl(x,'efx_s1_1'),'after automatic fills '+x.id)
    }
    tick(68)
    assert(!exists(h,'rot')&&!exists(r,'left'),'split controls after cast')
    console.log('13 real locks to charge, role swap, freeze and recovery, relayed',messages)
    for(const x of clients){x.check();assert(!ctl(x,'efx_v1_stem1'));x.c.playStop()}
  }
  if(test==='lessons'){
    const h=client(1,pc),x=client(5,mobile),pair=[h,x],players=[1,5]
    frame(pair,{players,stage:3,mode:1})
    let seq=0
    for(let i=0;i<28;i++){
      for(const v of x.recv())if([30,31].includes(v[2]))h.send(v)
      for(const v of h.recv())if([32,33].includes(v[2])){seq=v[1];x.send(v)}
      h.step();x.step()
    }
    x.check()
    assert(seq&&ctl(x,'usheart')&&!exists(x,'lesson'))
    // Replay real sub-11 payloads on the guest. No extra in-game buttons or save variables.
    let serial=200
    const fire=word=>{x.send([1,++seq,32,1,1,11|(1<<4)|(++serial<<7),word,0,0,0]);x.step(2);x.check()}
    const react=(icon,variant=0)=>fire(2|8|(2<<4)|(5<<7)|(12<<11)|(((icon-103016)&31)<<16)|(variant<<21)|(1<<23))
    react(103024)
    assert(has(x,'融化')&&!ctl(x,'lessonText'))
    x.shot('20-trigger')
    x.step(26);assert(x.scene().some(n=>n.name==='lessonText'&&n.text?.includes('融化')))
    x.shot('21-found')
    for(const id of [103027,103030,103028,103019,103025,103021,103022,103020,103015,103026])react(id)
    for(const [id,v] of [[103022,1],[103025,1],[103025,2],[103026,1],[103026,2]])react(id,v)
    fire(1|(3<<4)|(4<<7)|(15<<11)|(4<<16)|(19<<20))
    fire(5|8|(350<<7))
    frame(pair,{players,stage:4,mode:1})
    x.step(3);click(x,'help')
    // Six entries per page, with the most recent discovery first.
    assert(has(x,'29 条未读')&&exists(x,'read29')&&has(x,'刚刚'))
    x.shot('21-recent')
    // Keep the catalog open across a minute and at least one subsequent time-bucket update.
    for(let i=0;i<72;++i)x.c.playStep(1,{observe:false})
    assert(x.scene().some(n=>n.name==='read29Time'&&n.text==='1 分钟前'))
    x.shot('21-minute')
    click(x,'forward');click(x,'forward')
    click(x,'read12')
    for(const [j,name] of ['融化','蒸发','扩散','超导','结晶','激化','超载','冻结','感电','燃烧','绽放','碎冰','超激化','蔓激化','超绽放','烈绽放','同列飞出','消耗生命'].entries()){
      if(j)click(x,'pick'+(j+12))
      assert(has(x,name),name)
      assert(has(x,(j+12)+' / 29'))
      x.shot('22-'+(j+4))
    }
    click(x,'forward');assert(has(x,'消行'))
    click(x,'catalog')
    assert(has(x,'10 条未读')&&has(x,'3 / 5'))
    click(x,'dismiss');assert(exists(x,'again'))
    for(const u of pair)u.c.playStop()
  }
  if(test==='rounds'){
    // Home to natural elimination to a rematch. Keep the challenge mode on restart.
    for(const mode of ['solo','ai','deathmatch']){
      const x=client(1,mode==='solo'?pc:mobile)
      const button=k=>x.click('quick.'+k)
      const holdKey=(k,frames)=>{
        const key='KeyboardCraftspersonKey'+k
        x.c.playKey(key+'Down',{observe:false});x.step(frames)
        x.c.playKey(key+'Up',{observe:false});x.step(3)
      }
      const tutorial=()=>{
        for(const k of [36,39,41])x.key(k)
        assert(has(x,'四消'))
        x.step(48)
        assert(exists(x,'hard')&&!ctl(x,'duelOpen'))
      }
      if(mode==='deathmatch'){
        button('start');tutorial()
        button('hard');x.step(3)
        assert(ctl(x,'duelOpen'))
        button('back');button('quit')
        button('deathmatch')
      }else{
        if(mode==='solo')button('start')
        else {button('more');button('goal');button('ai')}
        tutorial()
      }
      const inGame=()=>{
        x.check()
        assert(ctl(x,'g1_piece1')&&exists(x,'hard')&&exists(x,'hold'))
        if(mode==='ai')assert(has(x,'比消行')&&has(x,'2000'))
        if(mode==='deathmatch')assert(has(x,'死斗')&&!has(x,'比消行'))
      }
      x.step(8);inGame()
      button('hold')
      assert(ctl(x,'savetet1'))
      const position=()=>x.controls().find(n=>n.name==='g1_piece1').box
      let p=position()
      holdKey(38,21);assert(position().left<p.left)
      p=position();holdKey(37,13);assert(position().bottom<p.bottom)
      x.key(36);x.key(41);x.step(5)
      assert(!ctl(x,'g1_piece1')&&ctl(x,'previewshine'))
      x.shot(mode+'-wait')
      x.key(41)
      for(let i=1;i<=52&&!exists(x,'again');i++){
        if(readyPiece(x,undefined,210)<0)break
        if(i%7===2)x.key(36)
        if(i===5)holdKey(39,11)
        x.key(41);x.step(6)
        if(i===8||i===15)x.shot(mode+'-move-'+i)
      }
      x.step(6);x.check()
      assert(exists(x,'again')&&exists(x,'exit'))
      if(mode!=='solo'){
        for(const label of ['剩余生命','消除行数','控制时长','造成伤害','恢复生命','生命耗尽'])assert(has(x,label),label)
        if(mode==='ai')assert(has(x,'本局比消行'))
      }
      x.shot(mode+'-end')
      button('help');assert(exists(x,'dismiss'))
      button('dismiss');button('again');x.step(7);inGame()
      x.shot(mode+'-again')
      button('back');button('quit')
      assert(exists(x,'start'))
      if(mode!=='ai')assert(!ctl(x,'lockPlate'),'casual progress must survive a rematch')
      x.check();x.c.playStop()
    }
  }
  if(test==='goals'){
    const labels=['生命','消行','控制','伤害','治疗']
    const a=client(1,mobile),b=client(5,pc),w=client(8,mobile),all=[a,b,w]
    const room={mode:1,roster:[1,5,8],players:[1,5],watch:[8]}
    frame(all,{})
    syncPortraits(all)
    click(a,'rules')
    assert(has(a,'比消行')&&has(a,'深渊死斗')&&exists(a,'rule10'))
    click(a,'rule2')
    assert(has(a,'4 分钟 · 比消行'))
    click(a,'versus')
    frame(all,{stage:1,mode:1,players:[1]})
    click(b,'versus')
    click(w,'watch')
    frame(all,{...room,stage:1})
    let last
    for(const id of [1,2,3,4,0,1]){
      if(last){
        if(id===3)a.key(40)
        else click(a,'rules')
        click(a,'rule'+(id+1))
      }
      const preview=a.recv().findLast(p=>p[2]===54&&p[3]===693)
      assert(preview&&(preview[4]>>>26)===id,'missing host goal '+id+' '+JSON.stringify(preview))
      assert(has(a,'4 分钟 · 比'+labels[id]))
      for(const x of [b,w]){
        assert(exists(x,'rules'),'missing guest rules')
        const deliver=v=>x.send([1,0,70,1,v[3],v[4],0,0,0,0])
        deliver(preview)
        if(last)deliver(last)
        x.step(2);x.check()
        assert(has(x,'4 分钟 · 比'+labels[id]),'preview '+x.id+' '+labels[id])
      }
      last=preview
    }
    // The relay rewrites sender id. A guest and a spectator outvote the host.
    const copy=(source,others)=>{
      const packets=source.recv().filter(p=>p[2]===54&&[693,694].includes(p[3]))
      for(const other of others){
        for(const v of packets)other.send([source.id,0,70,source.id,v[3],v[4],0,0,0,0])
        other.step(2);other.check()
      }
      return packets
    }
    click(b,'rules');b.shot('52-options');click(b,'rule7')
    const old=copy(b,[a,w])
    assert.equal(old.filter(p=>p[3]===694).length,2)
    assert(has(a,'4 分钟 · 比消行'),'tied vote should use menu order')
    click(w,'rules');click(w,'rule7')
    copy(w,[a,b]);copy(a,[b,w])
    for(const x of all)assert(has(x,'死斗 · 比消行'),'watcher vote counted on '+x.id)
    click(b,'rules');b.shot('52-mine');click(b,'rule2')
    copy(b,[a,w])
    for(const p of old)a.send([5,0,70,5,p[3],p[4],0,0,0,0])
    a.step(2);copy(a,[b,w])
    for(const x of all)assert(has(x,'4 分钟 · 比消行'),'old vote rejected '+x.id)
    a.shot('52-host-goal')
    b.shot('52-guest-goal')
    frame(all,{...room,stage:3})
    for(let i=0;i<30;i++){
      for(const u of [b,w])for(const p of u.recv())if([30,31].includes(p[2]))a.send(p)
      a.step()
      for(const p of a.recv())if([32,33,36].includes(p[2]))for(const u of [b,w])u.send(p)
      b.step();w.step()
    }
    for(const x of all){
      x.check()
      assert.equal(x.scene().find(n=>n.name==='uslife')?.text,'2000')
      assert.equal(x.scene().find(n=>n.name==='themlife')?.text,'2000')
      assert(has(x,'比消行')&&has(x,'0行')&&ctl(x,'uslife')&&ctl(x,'themlife'),'HUD '+x.id+' '+x.scene().map(n=>n.text).filter(Boolean))
      x.shot('53-lines-'+x.id)
      x.c.playStop()
    }
    const x=client(1,pc)
    click(x,'more')
    for(const [i,label] of labels.entries()){
      if(i===2)x.key(36)
      else if(i)click(x,'goal')
      assert(has(x,'目标 · 比'+label))
    }
    x.shot('54-solo-heal')
    click(x,'ai')
    for(const key of [36,39,41])x.key(key)
    x.step(48);x.check()
    assert(has(x,'比治疗')&&ctl(x,'uslife')&&exists(x,'hard'))
    x.shot('55-heal')
    x.c.playStop()
  }
  if(test==='elements'){
    const x=client(1,mobile)
    assert(has(x,'休闲模式')&&has(x,'AI 对决')&&exists(x,'deathmatch'))
    x.shot('12-locked')
    click(x,'deathmatch')
    assert(exists(x,'start')&&has(x,'先去休闲模式落一块吧'))
    click(x,'more')
    x.shot('14-challenges')
    click(x,'deathmatch')
    assert(exists(x,'ai')&&!exists(x,'hard'),'lock applies to all single abyss shortcuts')
    click(x,'close');click(x,'start')
    for(const k of [36,39,41])x.key(k)
    x.step(48)
    assert(exists(x,'hard')&&!ctl(x,'duelOpen'),'tutorial is not a casual lock')
    click(x,'back');click(x,'quit')
    assert(ctl(x,'lockPlate'),'early exit without placing a piece must not unlock')
    click(x,'start');x.step(10);click(x,'hard');x.step(3)
    assert(ctl(x,'duelOpen'),'first real casual lock')
    x.shot('13-unlock-notice')
    click(x,'back');click(x,'quit')
    assert(!ctl(x,'lockPlate')&&has(x,'深渊追击 · 不限时'))
    x.shot('13-unlocked')
    click(x,'deathmatch')
    x.step(5)
    x.check()
    assert(has(x,'死斗')&&exists(x,'hard')&&x.controls().some(n=>/^g1_el[234]?$/.test(n.name)),'local survival match')
    cleanPad(x)
    click(x,'hard')
    assert(!ctl(x,'g1_piece1')&&ctl(x,'previewshine'),'real entry interval')
    x.step(9);x.key(41);assert(!ctl(x,'g1_piece1'),'no key buffer')
    readyPiece(x);x.key(41);readyPiece(x);x.step(10)
    assert(ctl(x,'efx_dark1'),'third piece tracked')
    x.shot('15-chase')
    x.key(36);x.key(39);x.step(36)
    assert(ctl(x,'g1_rim5'),'attached to moving piece')
    x.shot('16-attached')
    click(x,'back');click(x,'quit')
    assert(exists(x,'start'))
    x.c.playStop()
    const a=client(1,mobile),b=client(5,pc),pair=[a,b],players=[1,5]
    frame(pair,{})
    syncPortraits(pair)
    assert(exists(a,'rules')&&has(a,'4 分钟 · 比生命'))
    click(a,'rules')
    click(a,'rule7')
    click(a,'versus')
    frame(pair,{players:[1],stage:1,mode:1})
    assert(exists(b,'rules'),'guest can vote on match setting')
    click(b,'versus')
    frame(pair,{players,stage:1,mode:1})
    const preview=a.recv().findLast(p=>p[2]===54&&p[3]===693)
    assert(preview&&(preview[4]&1024),'host pace preview')
    b.send([1,0,70,1,preview[3],preview[4],0,0,0,0])
    for(const u of pair){u.step(3);u.check();assert(has(u,'死斗 · 比消行'));u.shot('17-vote-'+u.id)}
    frame(pair,{players,stage:3,mode:1})
    for(let i=0;i<24;i++){
      for(const v of b.recv())if([30,31].includes(v[2]))a.send(v)
      for(const v of a.recv())if([32,33,36].includes(v[2]))b.send(v)
      for(const u of pair)u.step()
    }
    for(const u of pair){
      u.check()
      assert(has(u,'死斗')&&has(u,'比消行')&&ctl(u,'usheart')&&ctl(u,'themheart'),'host and mirror health, no clock '+u.id)
      u.shot('18-duel-'+u.id)
    }
    // SETTLE alone survives a lost final STATE. The team with fewer points wins on health.
    frame(pair,{players,stage:4,mode:1})
    b.send([1,2,20,1,1,(1<<27)|(123<<7)|(2<<5)|(5<<2)|1,5,710,1210,1234])
    b.step(3);b.check()
    assert(has(b,'对方获胜')&&has(b,'123')&&has(b,'0')&&has(b,'得分 1,210'),'HP beats score '+JSON.stringify(b.scene().map(n=>n.text).filter(Boolean)))
    b.shot('19-health')
    for(const u of pair)u.c.playStop()
  }
  if(!test||test==='multi'){
    const a=client(1,mobile),b=client(5,pc),pair=[a,b],players=[1,5,3,4]
    // First pair in a four-player room shares one piece. The other two are independent.
    const shared=opts=>frame(pair,{roster:players,...opts})
    const take=(x,k)=>{const v=x.recv();const p=v.findLast(t=>t[2]===k);assert(p,'client '+x.id+' expected '+k+' got '+JSON.stringify(v.slice(-4)));return p}
    const relay=(x,y)=>{const v=take(x,53);y.send([x.id,0,69,x.id,v[3],v[4],v[5],v[6],0,0]);y.step(2);y.check()}
    shared({})
    syncPortraits(pair)
    click(a,'coop')
    assert.equal(take(a,42)[3],0)
    shared({players:[1],stage:1})
    click(b,'coop')
    assert.equal(take(b,43)[4],0)
    shared({players,stage:1})
    for(const x of pair){x.step(42);assert.equal(take(x,47)[4],0)}
    shared({players,stage:1,coop:4})
    a.step(38)
    take(a,49)
    shared({players,stage:2})
    for(const x of pair)x.step(33)
    assert(has(b,'旋转')&&has(a,'直落'))
    assert(has(a,'4 分钟')&&has(b,'比生命')&&has(a,'你来移动')&&has(b,'你来旋转'))
    assert(ctl(a,'firstIce')&&ctl(b,'lessonmark5_9'))
    assert(!exists(a,'skip')&&!exists(b,'skip'),'paired practice cannot be skipped by one partner')
    a.shot('05-action')
    b.shot('05-rotate')
    const face=portrait
    const mine=face(a,'self')
    assert.equal(mine.length,40,'all preloaded portrait strokes reached the paired HUD')
    assert.deepEqual(mine,face(b,'mate'))
    assert.deepEqual(face(a,'mate'),face(b,'self'))
    assert(!exists(a,'rot')&&!exists(b,'left'))
    click(b,'rot');relay(b,a)
    a.step(34)
    assert(exists(a,'left')&&exists(a,'right')&&exists(a,'hard'))
    a.shot('05-align')
    click(a,'right');relay(a,b) // Deliver the move before the final pose to exercise both sounds.
    click(a,'hard');relay(a,b)
    for(const x of pair)assert(has(x,'默契四消')&&has(x,'融化'))
    a.step(4);a.shot('05-joint')
    b.step(4)
    for(const x of pair)checkVfx(x,10001148,4)
    for(const x of pair){
      x.step(35);take(x,48)
      for(const id of [50949,50883,40054])assert(soundCount(x,id)>0,'missing shared sound '+id+' on '+x.id)
    }
    shared({players,stage:3})
    for(const x of pair)x.step(5)
    a.shot('06-action')
    b.shot('06-rotate')
    assert(exists(a,'left')&&!exists(a,'rot')&&exists(b,'rot')&&!exists(b,'left'))
    click(b,'rot')
    click(a,'hard')
    shared({players,stage:4})
    b.send([1,1,20,1,2,5,1,999,111,123]);b.step(2)
    assert(!has(b,'999'),'reject the next round')
    b.send([1,2,20,1,1,5,1,258,45,123]);b.step(2)
    assert(has(b,'258'),'authoritative late scores')
    b.shot('09-pair')
    click(a,'again');take(a,51)
    click(b,'exit');take(b,44)
    frame(pair,{})
    assert(exists(a,'coop')&&exists(b,'start'))
    for(const x of pair)x.c.playStop()
  }
  if(!test||test==='six'){
    const h=client(1,mobile),r=client(5,pc),w=client(8,mobile),clients=[h,r,w]
    const players=[1,5,3,4,6,7],roster=[...players,8],watch=[8]
    let sent=0,skillFixture=false,skillCommitted=false
    const patched=new Set()
    const tick=(n=1)=>{for(let i=0;i<n;i++){
      for(const x of clients){
        for(const v of x.recv()){
          if([30,31].includes(v[2])&&x!==h)h.send(v)
          if(v[2]>=32&&v[2]<=37&&x===h){
            r.send(v)
            // Synthetic simultaneous 6 s effects in A on the left and B on the right.
            const group=v[2]===32&&(v[5]&15)===3&&[1,4].includes((v[5]>>>24)&63)
            if(skillFixture&&patched.size===2&&v[2]===32&&(v[5]&15)===6)skillCommitted=true
            if(group&&skillFixture){patched.add((v[5]>>>24)&63);v[8]=(60<<9)|60;v[5]|=1<<14}
            w.send(v)
          }
          if(v[2]===54&&v[3]===15109&&x===w){
            sent++
            for(const y of [h,r])y.send([8,0,70,8,v[3],v[4],0,0,0,0])
          }
          if(v[2]===54&&v[3]===15108&&x===h)for(const y of [r,w])y.send([1,0,70,1,v[3],v[4],0,0,0,0])
        }
        x.step()
      }
    }}
    frame(clients,{roster})
    syncPortraits(clients)
    tick(3)
    click(h,'versus')
    click(w,'watch')
    frame(clients,{roster,players,watch,stage:1,mode:1,coop:1,pvp:5})
    const mockNames={1:'阿白',5:'小雨',3:'阿青',4:'小满',6:'桃子',7:'木木',8:'小鹿'}
    assert(has(h,'P5') && has(w,'P1'))
    const oldFaces=h.controls().filter(n=>n.name.includes('Portrait@')).map(n=>n.name).sort()
    for(const x of clients){
      const req=x.c.playGet().server.inbound.filter(p=>p.name==='tetris_mp_msg'&&Number(p.values[2])===39)
      assert(req.length>0 && req.length<=2,JSON.stringify(req))
      for(const id of roster.slice().reverse()) x.c.playServerSend('tetris_lobby_name',[id,mockNames[id]])
      x.c.playServerSend('tetris_lobby_name',[5,''])
      x.step(3)
    }
    assert(has(h,'小雨')&&has(r,'阿白')&&has(w,'小雨'),'name visible on vote')
    assert.deepEqual(h.controls().filter(n=>n.name.includes('Portrait@')).map(n=>n.name).sort(),oldFaces)
    console.log('nickname vote: typed string, empty ignored, placeholder replaced with same portrait')
    h.shot('04-vote')
    frame(clients,{roster,players,watch,stage:3,mode:1})
    tick(39)
    for(const x of clients)x.check()
    assert(exists(h,'left')&&!exists(h,'rot'))
    assert(exists(r,'rot')&&!exists(r,'left'))
    assert(exists(w,'next')&&!exists(w,'left')&&!exists(w,'rot'))
    checkKeys(w,false);checkKeys(r,true);checkKeys(h,false)
    click(r,'hold')
    tick(12)
    assert(ctl(r,'savetet1')&&ctl(r,'savetet4'),'replicated storage')
    click(r,'rot')
    tick(5)
    for(const dir of ['right','left','left','right','right','left']){
      click(h,dir)
      click(h,'hard')
      tick(28)
    }
    tick(20)
    h.shot('07-six')
    r.shot('07-partner')
    w.shot('08-watch')
    for(const id of players)assert(w.scene().some(n=>n.name==='pname'+id&&n.text===mockNames[id]),'watch pid '+id)
    assert(has(h,'小雨')&&has(r,'阿白'))
    console.log('nickname coop pair: 2 perspectives, watch 6/6')
    w.c.playServerSend('tetris_lobby_name',[5,'星海'])
    w.step(2)
    assert(has(w,'星海')&&!has(w,'小雨'))
    console.log('late change while watching: passed')
    assert(!exists(w,'cheer'))
    click(w,'follow4')
    assert(exists(w,'cheer'))
    click(w,'focus1')
    click(w,'cheer')
    tick(3)
    assert.equal(sent,1)
    for(const x of [h,r])assert(has(x,'小鹿为你加油'),'target pair '+x.id)
    h.shot('cheer-received')
    click(w,'cheer')
    tick(3)
    assert.equal(sent,1)
    skillFixture=true
    tick(104)
    assert(has(h,'小鹿为你加油')&&has(r,'小鹿为你加油'))
    tick(50)
    assert(!has(h,'小鹿为你加油')&&!has(r,'小鹿为你加油'))
    console.log('cheer: pair received, cooldown, expired')
    // Unchanged groups need not send a delta. Ask for one real FULL before checking the spectator fixture.
    patched.clear()
    h.send([8,511,31,1,1,4,0,0,0,0])
    for(let j=0;j<90&&!skillCommitted;j++)tick()
    assert(skillCommitted,'GROUP is staged until the full state commits')
    assert.deepEqual([...patched].sort(),[1,4])
    tick(5)
    w.shot('watch-skills')
    assert(ctl(w,'fan1time')&&ctl(w,'fan4time'),'two concurrent skill states '+JSON.stringify(w.scene().filter(n=>/^fan.*(time|role|name)/.test(n.name)).map(n=>[n.name,n.text])))
    assert(!ctl(w,'fan1role1'),'no divided roles during shared control')

    assert(has(h,'我')&&has(r,'我')&&has(w,'观战中'))
    click(w,'next')
    assert(has(w,'已预约'))
    frame(clients,{roster,players,watch,stage:4,mode:1})
    // Late END from the v14 fixture. Check the design's grouped totals separately
    // from the live board values and ensure the previous round cannot leak in.
    h.send([1,2,20,1,1,5,1,2760,2140,123])
    h.step(2)
    assert(has(h,'2,760')&&has(h,'2,140'))
    h.shot('09-result')
    assert(!has(h,'—'))
    frame(clients,{roster:[...roster,2],players:[...players,2,8],stage:1,round:2})
    const portraits=h.controls().filter(node=>/^member\d+Portrait@avatar\d$/.test(node.name))
    assert.equal(portraits.length,8,'all 8 fitted portraits')
    h.shot('04-eight')
    frame(clients,{roster,players,watch,stage:3,round:3})
    tick(27)
    h.shot('06-coop')
    for(const x of clients){x.check();x.c.playStop()}
  }
}
