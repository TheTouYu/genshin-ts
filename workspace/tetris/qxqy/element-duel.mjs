import assert from 'node:assert/strict'

// Only feed room frames and relay client packets. All decisions stay in the live game scripts.
function roomTrial(client,frame,mode,swap=false,practice=false,last=false) {
  const host=client(1,swap?'pc-16-9':'mobile-16-9')
  const guest=client(5,swap?'mobile-16-9':'pc-16-9')
  const watcher=client(8,'mobile-16-9')
  const clients=[host,guest,watcher]
  const room={roster:[1,5,8],players:[1,5],watch:[8],mode}
  const trace={packets:0}
  if(last){
    frame(clients,{...room,stage:1})
    host.click('quick.rules')
    host.click('quick.rule7')
    const preview=host.recv().findLast(p=>p[2]===54&&p[3]===693)
    assert(preview,'deathmatch vote not published')
    for(const u of [guest,watcher]){
      u.send([1,0,70,1,preview[3],preview[4],0,0,0,0])
      u.step(2);u.check()
    }
  }
  if(practice){
    frame(clients,{...room,stage:2})
    for(const x of [host,guest]){
      assert(x.scene().some(n=>n.name==='practiceHands'&&n.text.includes('各控一块')))
      x.shot('10-ready-'+x.id)
    }
  }
  frame(clients,{...room,stage:3})
  const run=(n=1)=>{
    for(let j=0;j<n;j++){
      for(const u of [guest,watcher])for(const v of u.recv())if([30,31].includes(v[2]))host.send(v)
      host.step()
      for(const v of host.recv())if([32,33,36,20].includes(v[2])){
        trace.packets++
        if(v[2]===20)trace.end=v
        for(const u of [guest,watcher])u.send(v)
      }
      guest.step();watcher.step()
    }
  }
  const press=(x,ch,settle=5)=>{
    const key='KeyboardCraftspersonKey'+({f:40,g:14,a:38,d:39,w:36,x:41,s:37}[ch])
    x.c.playKey(key+'Down',{observe:false});run()
    x.c.playKey(key+'Up',{observe:false});run(settle)
  }
  const check=()=>clients.forEach(x=>x.check())
  return {clients,host,guest,watcher,room,trace,run,press,check}
}

// Two real opening pieces. Turn the second player's T toward the first player's O.
// The thunder is spent. A partial geo charge remains after crystallization.
export function together({client,frame,ctl,has}){
  const {clients,host,guest,watcher,run,press,check}=roomTrial(client,frame,0,false,true)
  run(30)
  for(const x of [host,guest]){
    for(const name of ['left','right','rot','hard','hold','skill'])assert(ctl(x,'quick.'+name),name+' for '+x.id)
  }
  assert(!ctl(watcher,'quick.left')&&!ctl(watcher,'quick.rot'))
  for(const key of 'ddww')press(host,key)
  for(const key of 'www')press(guest,key)
  check()
  assert(!has(host,'结晶')&&ctl(host,'g1_el')&&ctl(host,'g2_el'))
  host.shot('11-align')
  press(guest,'a')
  run(5);check()
  for(const x of clients){
    const labels=x.scene().filter(n=>/^efx_|guardValue$/.test(n.name)&&n.text).map(n=>[n.name,n.text])
    assert(has(x,'结晶')&&has(x,'空中连携')&&has(x,'76'),JSON.stringify(labels))
    assert(!ctl(x,'g2_el')&&ctl(x,'g1_el'),'only geo remains')
    assert(ctl(x,'g1_piece1')&&ctl(x,'g2_piece1')&&!ctl(x,'b1c1_20'))
    x.shot('12-air-'+x.id)
  }
  press(host,'a');press(host,'d')
  run(61);check()
  for(const x of clients){
    const remaining=x.scene().find(n=>n.name==='usguardValue')?.text
    assert(!x.scene().some(n=>/^efx_\d+_name$/.test(n.name)&&n.text==='结晶')&&Number(remaining)<76,
      'moving back and forth must not refresh a shield '+x.id+' '+remaining)
  }
  guest.shot('13-shield')
  for(const x of clients)x.c.playStop()
}

const soundIds=x=>x.c.playGet().audio.recent.map(v=>Number(v.audioId))
const rune=(x,g=2)=>x.scene().find(n=>new RegExp('^g'+g+'_el[234]?$').test(n.name))?.imageId
const aim=(x,g=2)=>x.scene().some(n=>new RegExp('^g'+g+'_aim[234]?edgeX1$').test(n.name))
// T at the centre, I/O against the right wall, hold S and turn water over the T.
// There is no state injection. Frame 180 is counted from the first thunder hit.
export function voltTrial({client,frame,ctl,has},interrupt=false){
  const {clients,host,guest,watcher,trace,run,press,check}=roomTrial(client,frame,1)
  const nodes=(x,re)=>x.scene().filter(n=>re.test(n.name))
  const active=()=>rune(guest)
  const marks=x=>nodes(x,/^b2mark/).map(n=>[n.name,n.imageId]).sort()
  const feedback=x=>nodes(x,/^efx_.*(value|effect|name)$|^gain$/).map(n=>[n.name,n.text])
  // The guest attacks board one. Its HP drops at contact while the previous
  // endpoint holds, then closes in, on both player views and the spectator.
  const health=x=>{
    const k=x===guest?'them':'us',scene=x.scene()
    const find=s=>scene.find(n=>n.name===k+s)
    const hp=find('hpR'),loss=find('lossR')
    return [find('score')?.text,hp?.matrix.tx,loss?.matrix.tx,loss?.imageColor]
  }
  const lock=(keys,id)=>{
    for(const key of keys)press(guest,key)
    assert.equal(active(),id)
    press(guest,'x')
    assert(!ctl(guest,'g2_piece1'))
    run(21)
  }
  run(30);check()
  lock('',103008)
  lock('ddd',103010)
  lock('ddd',103012)
  for(const key of 'fww')press(guest,key)
  assert.equal(active(),103013)
  assert(aim(guest),'forecast charged')
  const before=clients.map(health)
  press(guest,'x')
  check()
  const hit=clients.map(health)
  for(const x of clients){
    console.log('charged',x.id,JSON.stringify(marks(x)),JSON.stringify(feedback(x)))
    assert(has(x,'感电'))
    assert(nodes(x,/^efx_\d+_volt\dgem$/).length>=2,'particles '+x.id)
    assert(nodes(x,/^efx_\d+_value$/).some(n=>n.text==='-28'),'electro damage on a single target')
    assert(nodes(x,/^efx_\d+_localValue$/).some(n=>n.text==='-28'),'local damage on '+x.id)
    assert(marks(x).some(([name,id])=>id===103013&&marks(x).some(([k,j])=>k===name+'_2'&&j===103008)),'coexistence '+x.id)
    x.shot('46-charged-'+x.id)
  }
  run(7)
  const closing=clients.map(health)
  assert.equal(nodes(guest,/^gain$/)[0]?.text,'+10','lock and electro both credited')
  guest.shot('47-collect')
  run(18)
  check()
  for(const [i,x] of clients.entries()){
    const end=health(x)
    console.log('HP trail',x.id,JSON.stringify([before[i],hit[i],closing[i],end]))
    assert.equal(before[i][0],'1000 / 1000')
    assert.equal(hit[i][0],'972 / 1000')
    assert(hit[i][1]<before[i][1] && hit[i][3] && closing[i][3],'missing loss segment '+x.id)
    assert(hit[i][2]>closing[i][2] && closing[i][2]>hit[i][1],'trailing endpoint '+x.id)
    assert.equal(end[1],hit[i][1],'current HP must not drift')
    assert.equal(end[3],0,'expired trail '+x.id)
  }
  for(const x of clients)assert.equal(soundIds(x).filter(id=>id===40386).length,1,'charged cue '+x.id)
  if(!interrupt){
    run(143)
    assert(marks(guest).some(([_,id])=>id===103013),'time for next piece')
    run(12)
    for(const x of clients){
      assert(has(x,'再放电')&&nodes(x,/^efx_\d+_value$/).some(n=>n.text==='-16'),'second hit '+x.id+' '+JSON.stringify(feedback(x)))
      assert(nodes(x,/^efx_\d+_localValue$/).some(n=>n.text==='-16'))
      assert(!marks(x).some(([_,id])=>id===103013),'spent pair')
      assert.deepEqual(marks(x).filter(([_,id])=>id===103008),[],'spent thunder')
    }
    watcher.shot('48-pulse')
  } else {
    assert.equal(active(),103009)
    for(const key of 'wwa')press(guest,key)
    assert(aim(guest),'fire can reach charged pair')
    guest.shot('49-aim-fire')
    press(guest,'x');run(4);check()
    for(const x of clients){
      console.log('chain',x.id,JSON.stringify(marks(x)),JSON.stringify(feedback(x)))
      const labels=nodes(x,/^efx_\d+_name$/).sort((a,b)=>Number(a.name.split('_')[1])-Number(b.name.split('_')[1])).map(n=>n.text)
      assert.deepEqual(labels,['超载','蒸发'])
      assert.deepEqual(marks(x).filter(([_,id])=>id===103008),[])
      assert(!marks(x).some(([_,id])=>id===103013),'center is also ejected after vapor')
      assert.equal(nodes(x,/^efx_\d+_head$/).length,7)
      assert(nodes(x,/^efx_\d+_value$/).some(n=>n.text==='-37'))
      assert.deepEqual(nodes(x,/^efx_\d+_localValue$/).map(n=>n.text).sort(),['-13','-24'])
      x.shot('50-chain-'+x.id)
    }
    run(17)
    for(const x of clients){
      assert.equal(nodes(x,/^b1c\d+_\d+$/).length,4)
      assert.deepEqual(soundIds(x).filter(id=>id===40140||id===10033),[40140,10033],'reaction chain '+x.id)
    }
    host.shot('51-landed')
    run(135)
    for(const x of clients)assert(!has(x,'再放电'),'consumed thunder cannot pulse')
  }
  console.log('electro trial',interrupt,trace.packets,'packets')
  check()
  for(const x of clients)x.c.playStop()
}

// No scripted board or injected HP. The guest stores water in column 10.
// The host clears a line containing ice. Its owner changes at the receiving board.
export function giftTrial({client,frame,ctl,has}) {
  const {clients,host,guest,watcher,trace,run,press,check}=roomTrial(client,frame,1)
  const lock=(x,keys)=>{
    for(const k of keys)press(x,k)
    press(x,'x')
    assert(!ctl(x,x===host?'g1_piece1':'g2_piece1'),'not placed '+x.id+' '+keys)
    run(21)
  }
  const life=x=>{
    const scene=x.scene()
    return ['us','them'].map(k=>scene.find(n=>n.name===k+'life')?.text??
      scene.find(n=>n.name===k+'score')?.text?.match(/^(\d+) \/ 1000$/)?.[1])
  }
  const checkLife=target=>{
    for(const x of clients)assert.deepEqual(life(x),x===guest?[target,'1000']:['1000',target],'life after sending ice '+x.id)
  }
  run(30)
  for(const seq of ['aaa','aaa','aa','fwdddd'])lock(guest,seq)
  for(const seq of ['aaaa','fwwddd','d'])lock(host,seq)
  for(const k of 'waa')press(host,k)
  checkLife('1000')
  assert.equal(guest.scene().find(n=>n.name==='b2mark10_18')?.imageId,103013,'exposed water')
  host.shot('60-before')
  press(host,'x')
  checkLife('990')
  assert(!has(host,'冻结'))
  host.shot('61-out')
  run(10);check()
  for(const x of clients){
    console.log('gift',x.id,life(x),x.scene().filter(n=>n.text&&n.name.startsWith('efx_')).map(n=>[n.name,n.text]))
    x.shot('62-ice-'+x.id)
    assert(has(x,'受赠')&&has(x,'冻结'),'who gained the freeze? '+x.id)
    assert(ctl(x,'efx_ice1_veil')&&!ctl(x,'efx_ice2_veil'),'sender must freeze')
    assert.equal(!!ctl(x,'efx_key_left_crystal'),x===host,'only the sender sees frozen keys')
  }
  checkLife('990')
  run(127)
  assert(ctl(host,'efx_ice1_veil'),'five second window')
  checkLife('990')
  run(34);check()
  for(const x of clients)assert(!ctl(x,'efx_ice1_veil'),'ice must lift '+x.id)
  checkLife('990')
  watcher.shot('63-over')
  console.log('line 10 HP only, gifted freeze, then free again',trace.packets,'packets')
  for(const x of clients)x.c.playStop()
}

// The same J reaches Cryo and Dendro in column seven. Waiting changes the remaining units.
export function pairTrial({client,frame,ctl,has},branch){
  const {clients,guest,trace,run,press,check}=roomTrial(client,frame,1)
  const lock=(keys,el)=>{
    for(const k of keys)press(guest,k)
    assert.equal(rune(guest),el)
    press(guest,'x')
    assert(!ctl(guest,'g2_piece1'))
    run(21)
  }
  const labels=x=>x.scene().filter(n=>/^efx_\d+_name$/.test(n.name)).sort((a,b)=>Number(a.name.split('_')[1])-Number(b.name.split('_')[1])).map(n=>n.text)
  run(30)
  if(branch==='shield'){
    lock('',103008)
    for(const k of 'fwwa')press(guest,k)
    assert(aim(guest),'geo on electro')
    press(guest,'x')
    for(const x of clients){
      const key=(x===guest?'us':'them')+'guardValue'
      assert.equal(x.scene().find(n=>n.name===key)?.text,'76')
      assert(has(x,'结晶')&&has(x,'护盾 76'))
      x.shot('56-shield-'+x.id)
    }
  } else {
    lock('aaa',103008)
    lock('ddd',103010)
    lock('aaa',103012)
    lock('d',103011)
    for(const k of 'wwd')press(guest,k)
    assert(aim(guest),'water on the dendro side')
    const late=branch==='mixed'
    if(late)run(235)
    const marks=x=>x.scene().filter(n=>/^b2mark/.test(n.name)).map(n=>[n.name,n.imageId])
    console.log('ice and grass',JSON.stringify(marks(guest)))
    assert(ctl(guest,'b2mark7_20')&&ctl(guest,'b2mark7_19'))
    guest.shot('57-aim-'+branch)
    press(guest,'x');run(5);check()
    for(const x of clients){
      console.log('mixed',x.id,labels(x),JSON.stringify(marks(x)))
      assert.deepEqual(labels(x),late?['冻结','绽放']:['冻结'])
      assert(ctl(x,(x===guest?'them':'us')+'iced'))
      assert.equal(x.scene().filter(n=>/^b2zoneB\d+icon$/.test(n.name)&&n.imageId===103026).length,late?1:0)
      assert.equal(x.scene().filter(n=>/^b2zoneB\d+_\d+glow$/.test(n.name)).length,late?4:0)
      x.shot('58-'+branch+'-'+x.id)
    }
  }
  check()
  console.log('contact trial',branch,trace.packets,'packets')
  for(const x of clients)x.c.playStop()
}

// Real direct-play controls. Round 1, group two has T I O S J Z L. No board or skill edits.
export function exerciseTactics({client,frame,ctl,has},pending,branch) {
  const {clients,host,guest,trace,run,press,check}=roomTrial(client,frame,1)
  const element=()=>rune(guest)
  const pose=x=>x.controls().filter(n=>/^g1_piece[1-4]$/.test(n.name)).map(p=>[p.name,p.box.left,p.box.bottom])
  const timer=x=>x.scene().find(n=>n.name==='remaining')?.text
  const lock=(ch,expected)=>{
    for(const command of ch)press(guest,command)
    assert.equal(element(),expected)
    press(guest,'x')
    assert(!ctl(guest,'g2_piece1')&&ctl(guest,'previewshine'))
    run(21)
    assert(ctl(guest,'g2_piece1'))
  }
  run(30);check()
  assert.equal(element(),103008)
  if(branch==='quicken'){
    lock('',103008)
    lock('ddd',103010)
    lock('ddd',103012)
    lock('aa',103011)
    for(const u of clients){
      const marks=u.scene().filter(n=>/^b2zoneQ\d+_\d+glow$/.test(n.name))
      assert.deepEqual(marks.map(n=>+n.name.split('_')[1].replace('glow','')).sort(),[611,612,642,643])
      assert.equal(u.scene().filter(n=>/^b2zoneQ\d+icon$/.test(n.name)).length,1)
    }
    guest.shot('40-quicken')
    for(const el of [103013,103009,103014,103013])lock('ddd',el)
    const follow=(keys,label,trigger)=>{
      for(const key of keys)press(guest,key)
      assert(aim(guest))
      assert.equal(element(),trigger)
      guest.shot('41-aim-'+trigger)
      press(guest,'x',5);check()
      for(const u of clients){
        const name=u.scene().find(n=>/^efx_\d+_name$/.test(n.name)&&n.text===label)
        assert(name,label+' missing on '+u.id)
        assert(u.scene().some(n=>n.name===name.name.replace(/name$/,'trigger')&&n.imageId===trigger))
      }
      guest.shot('42-react-'+trigger)
      run(21)
    }
    follow('aaa','蔓激化',103011)
    lock('ddd',103012)
    follow('wwaa','超激化',103008)
    for(const u of clients)u.c.playStop()
    return
  }
  if(branch){
    const fire=branch==='burgeon'
    lock('faaa',103010)
    lock('ddd',103012)
    lock('',103011)
    const guided=branch==='hyper'
    const cores=u=>u.scene().filter(n=>/^b2zoneB\d+icon$/.test(n.name)&&n.imageId===103026)
    for(const k of guided?'ww':'wwd')press(guest,k)
    assert.equal(element(),103013)
    press(guest,'x');check()
    assert(has(guest,'绽放'))
    run(20)
    for(const x of clients){
      assert.equal(soundIds(x).filter(id=>id===40450).length,1,'water + grass cue '+x.id)
      assert.equal(cores(x).length,1,'one shared core '+x.id)
      const footprint=u=>u.scene().filter(n=>/^b2zoneB\d+_\d+glow$/.test(n.name)).map(n=>n.name).sort()
      assert.equal(footprint(x).length,4,'four cells '+x.id)
      assert.deepEqual(footprint(x),footprint(guest))
    }
    if(branch==='grow'){
      // Slower gravity keeps Z in flight. Compare to the state
      // immediately before growth to distinguish the one new cell.
      const cells=u=>u.scene().filter(p=>/^b2c\d+_\d+$/.test(p.name)).map(p=>p.name).sort()
      const exposed=u=>cores(u).length===1
      const initial=cells(guest)
      assert.equal(initial.length,16)
      run(425);check()
      assert(exposed(guest))
      guest.shot('37-linger')
      run(68)
      const near=cells(guest)
      assert.deepEqual(near,initial)
      assert(ctl(guest,'g2_piece1'))
      for(const u of clients){
        assert(exposed(u),'expired before 17s on '+u.id)
        assert.deepEqual(cells(u),near)
      }
      guest.shot('37-ready')
      let t=0
      for(;t<=50&&exposed(guest);t++)run()
      assert(Math.abs((26+493+t)/30-18)<.1,'core age on guest')
      run(5);guest.shot('38-growing')
      run(14);check()
      for(const u of clients){
        assert(!exposed(u))
        assert.deepEqual(cells(u),[...near,'b2c5_20'].sort(),'maturity should only add bottom 5 on '+u.id)
      }
      guest.shot('39-grown')
      console.log('mature core, +1 at column 5 in 3 views, packets',trace.packets)
      for(const u of clients)u.c.playStop()
      return
    }
    if(fire)guest.shot('33-core')
    if(guided)lock('faaa',103014) // bank the second piece before recalling slot one
    for(const k of fire?'ww':'fwwdd')press(guest,k)
    assert(aim(guest),'forecast second reaction')
    assert.equal(element(),fire?103009:103008)
    // Optional 15 fps recording of the same input and relay, including the
    // initial damage and the three projectiles. Never inject health values.
    const preview=fire && process.argv.includes('--hp-preview')
    let frameNo=0
    const capture=()=>guest.shot('hp-'+String(frameNo++).padStart(2,'0'))
    const advance=n=>{
      if(!preview)return run(n)
      for(let j=0;j<n;j+=2){run(2);capture()}
    }
    if(preview)capture()
    press(guest,'x',4)
    if(preview)capture()
    for(const x of clients){
      assert(has(x,fire?'烈绽放':'超绽放'))
      assert(!cores(x).length&&!x.scene().some(n=>n.name.startsWith('b2zoneB')),'core must be spent')
      assert(x.scene().some(n=>/^efx_\d+_trigger$/.test(n.name)&&n.imageId===(fire?103009:103008)))
      const shots=x.scene().filter(n=>/^efx_\d+_head$/.test(n.name)&&n.imageId===103011)
      assert.equal(shots.length,fire?3:1,'grass shots '+x.id)
      if(fire){
        const rows=x.controls().filter(n=>shots.some(s=>s.name===n.name)).map(n=>n.box.bottom).sort((a,b)=>a-b)
        assert(rows[2]-rows[1]>25&&rows[1]-rows[0]>25,'volley must fan out '+rows.join(','))
      }
    }
    guest.shot('34-'+branch)
    advance(10);check()
    for(const x of clients){
      assert.equal(soundIds(x).filter(id=>id===(fire?40248:30130)).length,1,'core reaction cue '+x.id)
      assert(x.scene().some(n=>/^efx_\d+_localValue$/.test(n.name)&&n.text===(fire?'-92':'-96')),'confirmed pursuit damage '+x.id)
    }
    guest.shot('34-impact-'+branch)
    advance(12)
    if(preview)advance(24)
    if(!fire){
      const dropHost=cmd=>{
        for(const k of cmd)press(host,k)
        press(host,'x')
        assert(!ctl(host,'g1_piece1'))
        run(21)
        assert(ctl(host,'g1_piece1'))
      }
      for(const cmd of ['ddd','','fdddd','dddd'])dropHost(cmd)
      for(const k of 'wwa')press(host,k)
      const dest=host.scene().filter(n=>/^b2c5_\d+$/.test(n.name)).length
      assert(aim(host,1))
      press(host,'x')
      for(const x of clients){
        assert(has(x,'超载'))
        assert(x.scene().some(n=>/^efx_\d+_head$/.test(n.name)),'no flying block on '+x.id)
      }
      host.shot('35-launch')
      run(22)
      for(const x of clients){
        const after=x.scene().filter(n=>/^b2c5_\d+$/.test(n.name)).length
        assert.equal(after,dest+1,'missing landed shard on '+x.id)
      }
      guest.shot('36-landed')
    }
    check()
    console.log(branch,'confirmed from real inputs, packets',trace.packets)
    for(const x of clients)x.c.playStop()
    return
  }
  lock('f',103010)
  lock('ddd',103012)
  lock('dddd',103011)
  for(const command of 'wwaa')press(guest,command)
  assert.equal(element(),103013)
  assert(aim(guest),'water projection adjacent to ice')
  const label=pending?'waiting':'active'
  guest.shot('30-aim-'+label)
  if(pending){
    press(host,'x')
    assert(ctl(host,'previewshine')&&!rune(host,1))
  }
  const clock=timer(host)
  press(guest,'x');check()
  const start=clients.map(pose)
  for(const [i,x] of clients.entries()){
    assert(ctl(x,(i===1?'them':'us')+'iced'),'missing ice countdown '+x.id)
    assert(ctl(x,'efx_ice1_veil')&&!ctl(x,'efx_ice2_veil'))
    assert.equal(!!ctl(x,'efx_ice1_count'),x===host,'only the frozen player sees full window frost')
    assert(ctl(x,'efx_ice1_1c1glint'))
    assert.equal(!!ctl(x,'efx_ice1_timer'),x===host)
    assert.equal(!!ctl(x,'efx_ice1_1shelf1'),x===host)
    for(const key of ['left','right','rot','soft','hard','hold']){
      assert.equal(!!ctl(x,'efx_key_'+key+'_crystal'),x===host,'frozen button '+x.id+' '+key)
    }
    assert(!ctl(x,'efx_key_skill_crystal')&&!ctl(x,'efx_key_back_crystal'))
    assert.equal(start[i].length,pending?0:4,'missing target')
    assert(has(x,'冻结'))
    x.shot('31-'+label+'-'+x.id)
  }
  for(const command of 'awdsfx')press(host,command)
  check()
  assert.deepEqual(clients.map(pose),start,'frozen movement or queued drop')
  assert.notEqual(timer(host),clock,'countdown stops during freeze')
  assert(ctl(guest,'g2_piece1'),'attacker is free')
  const enemy=guest.controls().find(n=>n.name==='g2_piece1').box.left
  press(guest,'d')
  assert(guest.controls().find(n=>n.name==='g2_piece1').box.left>enemy)
  run(98)
  assert.deepEqual(clients.map(pose),start,'frozen too short')
  host.shot('31-melt-'+label)
  run(8);check()
  assert(!ctl(host,'usiced')&&ctl(host,'usward'),'reduced freeze window')
  for(const x of clients)assert(!ctl(x,'efx_ice1_veil')&&!ctl(x,'efx_ice1_count')&&!ctl(x,'efx_ice1_1shelf1')&&!ctl(x,'efx_key_left_crystal'))
  if(pending){
    assert(!ctl(host,'g1_piece1'),'entry interval was consumed while frozen')
    run(22)
  }
  for(const x of clients)assert.equal(pose(x).length,4,'did not resume on '+x.id)
  const before=pose(host)[0][1]
  press(host,'a')
  assert(pose(host)[0][1]<before,'movement did not resume')
  host.shot('32-thaw-'+label)
  check()
  console.log('freeze '+label+' verified on three clients. packets',trace.packets)
  for(const x of clients)x.c.playStop()
}

// First timed AI game after a fresh boot. Keep water exposed while parking L and Z.
// Exercise the ordinary single-game client, not the room's two-board controller.
export function challengeIce({client,ctl,has},mobile) {
  const x=client(1,mobile?'mobile-16-9':'pc-16-9')
  const opponent=()=>x.controls().filter(n=>/^g2_piece[1-4]$/.test(n.name))
    .map(n=>[n.name,n.box.left,n.box.bottom])
  const timer=()=>x.scene().find(n=>n.name==='remaining')?.text
  const active=()=>rune(x,1)
  const tap=k=>mobile?x.click('quick.'+k):x.key(({right:39,hard:41})[k])
  x.click('quick.more')
  x.click('quick.ai')
  for(const k of ['rot','right','hard'])x.click('quick.'+k)
  assert(has(x,'四消'))
  x.step(32)
  const seq=['','','','dddd','dddd','','']
  let frozen,clock
  for(const [i,c] of seq.entries()){
    for(let z=0;z<=34&&!ctl(x,'g1_piece1');z++)x.step()
    assert(ctl(x,'g1_piece1'),'spawn '+i)
    if(i===0)x.shot('41-first')
    for(const k of c){tap('right');x.step(5)}
    if(i===2)assert.equal(active(),103013,'water')
    if(i===5){
      assert.equal(active(),103010,'ice')
      x.shot('42-aim')
    }
    tap('hard');x.step(3)
    assert(!ctl(x,'g1_piece1'))
    if(i===5){
      assert(ctl(x,'themiced')&&has(x,'冻结'))
      frozen=opponent();clock=timer()
      x.shot('43-freeze')
    }
  }
  assert(has(x,'碎冰'))
  assert(ctl(x,'themiced'))
  assert(x.scene().some(n=>/^efx_\d+_burst_fissure5$/.test(n.name)))
  assert(x.scene().some(n=>/^efx_\d+_localValue$/.test(n.name)&&n.text==='-56'))
  x.shot('44-smash')
  x.step(20);x.check()
  assert.deepEqual(soundIds(x).filter(id=>id===50011||id===40165),[50011,40165],'freeze then shatter')
  assert.deepEqual(opponent(),frozen)
  assert.notEqual(timer(),clock)
  x.step(60);assert(ctl(x,'themiced'),'freeze ended before fifth second')
  x.step(50)
  assert(ctl(x,'themward'))
  x.shot('45-recover')
  x.step(34)
  assert.notDeepEqual(opponent(),frozen,'AI must move again')
  x.check();x.c.playStop()
}

// Hold the first piece left, then deliberately stack the centre until the host ends the game.
// Let the normal finish packets supply both teams' scores and remaining life on all three clients.
export function finishMatch({client,frame,ctl,has},versus,last=false) {
  const {clients,host,guest,watcher,room,trace,run,press,check}=roomTrial(client,frame,versus?1:0,versus,false,last)
  const name=last?'last':versus?'duel':'coop'
  const button=(u,k)=>ctl(u,'quick.'+k)
  const key=(x,ch)=>press(x,ch,6)
  run(24);check()
  assert(button(host,'hard')&&button(guest,'rot')&&!button(watcher,'hard'))
  assert(button(guest,'hard')&&button(host,'rot'),'two independent player groups')
  if(last){
    for(const u of clients)assert(has(u,'死斗')&&has(u,'比消行'),'goal '+u.id+' '+u.scene().map(n=>n.text).filter(Boolean))
    // Make a complete line with the first O-Z-I-S, then intentionally die.
    for(const seq of ['aaaa','aa','ddd','d']){
      for(const ch of seq)key(host,ch)
      key(host,'x');run(21)
    }
    host.shot('last-line')
  }else{
    host.c.playKey('KeyboardCraftspersonKey38Down',{observe:false});run(19)
    host.c.playKey('KeyboardCraftspersonKey38Up',{observe:false});run(3)
    key(guest,'w')
    key(host,'x')
  }
  for(let i=1;i<=48&&!trace.end;i++){
    for(let z=0;z<60&&!ctl(host,'g1_piece1')&&!trace.end;z++)run(3)
    if(trace.end)break
    assert(ctl(host,'g1_piece1'),'entry wait stalled in '+name)
    if(i%8===2)key(guest,'w')
    if(i===3)key(host,'d')
    if(!last&&versus&&i%2===0&&ctl(guest,'g2_piece1'))key(guest,'x')
    key(host,'x')
    if(i%5===0)check()
  }
  const end=trace.end
  assert(end&&end[6]===5,'expected life loss from natural play')
  run(4)
  frame(clients,{...room,stage:4});run(3);check()
  const value=(u,n)=>u.scene().find(v=>v.name===n)?.text
  const report=(u,reverse=false)=>(reverse?[2,1]:[1,2]).map(i=>[value(u,'life'+i),value(u,'total'+i),...[2,3,4,5].map(j=>value(u,'stat'+j+'_'+i))])
  const actual=report(host)
  for(const u of clients){
    assert(button(u,'exit'))
    assert(button(u,'again'))
    assert(has(u,u===watcher?'返回房间':'再来一局'))
    assert.deepEqual(report(u,versus&&u===guest),actual,'winner perspective '+u.id)
    assert(actual.flat().every(n=>typeof n==='string'&&n.length),'five complete metrics')
    assert(has(u,last?'死斗比消行 · 生命耗尽':'本局比生命 · 生命耗尽'))
    u.shot(name+'-end-'+u.id)
  }
  assert.equal(actual[0][1],'得分 '+end[7])
  assert.equal(actual[1][1],'得分 '+end[8])
  assert.equal(actual[0][0],'0')
  assert(Number(actual[1][0])>0)
  if(last){
    assert(parseInt(actual[0][2])>parseInt(actual[1][2]),'line lead '+JSON.stringify(actual))
    assert(has(host,'我们赢了')&&has(watcher,'青队获胜')&&has(guest,'对方获胜'))
  }else{
    assert(has(host,'对方获胜')&&has(watcher,'紫队获胜'))
    assert(has(guest,versus?'我们赢了':'对方获胜'))
    if(versus)assert(end[7]>end[8],'fixture must cover higher score losing on health')
  }
  console.log('natural end',name,'three reports',actual,'packets',trace.packets)
  guest.click('quick.exit')
  assert(guest.recv().some(v=>v[2]===44))
  frame(clients,{});run(6);check()
  for(const u of clients){
    assert(button(u,u===guest?'start':'coop'),'destination of '+u.id)
    u.c.playStop()
  }
}
