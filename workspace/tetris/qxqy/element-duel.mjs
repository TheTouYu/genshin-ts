import assert from 'node:assert/strict'

// Only feed room frames and relay client packets. All decisions stay in the live game scripts.
function roomTrial(client,frame,mode,swap=false) {
  const host=client(1,swap?'pc-16-9':'mobile-16-9')
  const guest=client(5,swap?'mobile-16-9':'pc-16-9')
  const watcher=client(8,'mobile-16-9')
  const clients=[host,guest,watcher]
  const room={roster:[1,5,8],players:[1,5],watch:[8],mode}
  const trace={packets:0}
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
    const key='KeyboardCraftspersonKey'+({f:14,a:38,d:39,w:36,x:41,s:37}[ch])
    x.c.playKey(key+'Down',{observe:false});run()
    x.c.playKey(key+'Up',{observe:false});run(settle)
  }
  const check=()=>clients.forEach(x=>x.check())
  return {clients,host,guest,watcher,room,trace,run,press,check}
}

// Real direct-play controls. Round 1, group two has T I O S J Z L. No board or skill edits.
export function exerciseTactics({client,frame,ctl,has},pending,branch) {
  const {clients,host,guest,trace,run,press,check}=roomTrial(client,frame,1)
  const element=()=>guest.scene().find(n=>n.name==='g2_el')?.imageId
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
  if(branch){
    const fire=branch==='burgeon'
    lock('faaa',103010)
    lock('ddd',103012)
    lock('',103011)
    for(const k of 'wwa')press(guest,k)
    assert.equal(element(),103013)
    press(guest,'x');check()
    assert(has(guest,'绽放'))
    run(20)
    for(const x of clients){
      assert(x.scene().some(n=>n.name==='b2mark5_16'&&n.imageId===103026),'exposed core '+x.id)
    }
    if(branch==='grow'){
      // While the core is maturing, Z falls naturally. Compare to the state
      // immediately before growth to distinguish its four cells from the one fill.
      const cells=u=>u.scene().filter(p=>/^b2c\d+_\d+$/.test(p.name)).map(p=>p.name).sort()
      const exposed=u=>u.scene().some(n=>n.name==='b2mark5_16'&&n.imageId===103026)
      const initial=cells(guest)
      assert.equal(initial.length,16)
      run(425);check()
      assert(exposed(guest))
      guest.shot('37-linger')
      run(68)
      const near=cells(guest)
      assert.deepEqual(near.filter(k=>!initial.includes(k)),['b2c4_14','b2c5_14','b2c5_15','b2c6_15'])
      assert.equal(near.length,20)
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
    for(const k of fire?'wwa':'fww')press(guest,k)
    assert(ctl(guest,'g2_aimedgeX1'),'forecast second reaction')
    assert.equal(element(),fire?103009:103008)
    press(guest,'x',4)
    for(const x of clients){
      assert(has(x,fire?'烈绽放':'超绽放'))
      assert(!ctl(x,'b2mark5_16'),'core must be spent')
      const shots=x.scene().filter(n=>/^efx_\d+_head$/.test(n.name)&&n.imageId===103011)
      assert.equal(shots.length,fire?3:1,'grass shots '+x.id)
      if(fire){
        const rows=x.controls().filter(n=>shots.some(s=>s.name===n.name)).map(n=>n.box.bottom).sort((a,b)=>a-b)
        assert(rows[2]-rows[1]>25&&rows[1]-rows[0]>25,'volley must fan out '+rows.join(','))
      }
    }
    guest.shot('34-'+branch)
    run(22)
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
      const dest=host.scene().filter(n=>/^b2c4_\d+$/.test(n.name)).length
      assert(ctl(host,'g1_aimedgeX1'))
      press(host,'x')
      for(const x of clients){
        assert(has(x,'超载'))
        assert(x.scene().some(n=>/^efx_\d+_head$/.test(n.name)),'no flying block on '+x.id)
      }
      host.shot('35-launch')
      run(22)
      for(const x of clients){
        const after=x.scene().filter(n=>/^b2c4_\d+$/.test(n.name)).length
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
  assert(ctl(guest,'g2_aimedgeX1'),'water projection adjacent to ice')
  const label=pending?'waiting':'active'
  guest.shot('30-aim-'+label)
  if(pending){
    press(host,'x')
    assert(ctl(host,'previewshine')&&!ctl(host,'g1_el'))
  }
  const clock=timer(host)
  press(guest,'x');check()
  const start=clients.map(pose)
  for(const [i,x] of clients.entries()){
    assert(ctl(x,(i===1?'them':'us')+'iced'),'missing ice countdown '+x.id)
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
  run(38)
  assert.deepEqual(clients.map(pose),start,'frozen too short')
  run(8);check()
  assert(!ctl(host,'usiced')&&ctl(host,'usward'),'immunity')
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

// First timed AI game after a fresh boot. Only X and F after the tutorial.
// Exercise the ordinary single-game client, not the room's two-board controller.
export function challengeIce({client,ctl,has},mobile) {
  const x=client(1,mobile?'mobile-16-9':'pc-16-9')
  const opponent=()=>x.controls().filter(n=>/^g2_piece[1-4]$/.test(n.name))
    .map(n=>[n.name,n.box.left,n.box.bottom])
  const timer=()=>x.scene().find(n=>n.name==='remaining')?.text
  const active=()=>x.scene().find(n=>n.name==='g1_el')?.imageId
  const tap=k=>mobile?x.click('quick.'+k):x.key(({hold:14,hard:41})[k])
  x.click('quick.more')
  x.click('quick.ai')
  for(const k of ['rot','right','hard'])x.click('quick.'+k)
  assert(has(x,'四消'))
  x.step(32)
  const seq=['x','x','fx','x','fx','fx','x']
  let frozen,clock
  for(const [i,c] of seq.entries()){
    for(let z=0;z<=34&&!ctl(x,'g1_piece1');z++)x.step()
    assert(ctl(x,'g1_piece1'),'spawn '+i)
    if(i===0)x.shot('41-first')
    if(c==='fx')tap('hold')
    if(i===4)assert.equal(active(),103013,'swap water back in')
    if(i===5){
      assert.equal(active(),103010,'ice from hold')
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
  x.shot('44-smash')
  x.step(20);x.check()
  assert.deepEqual(opponent(),frozen)
  assert.notEqual(timer(),clock)
  x.step(50)
  assert(ctl(x,'themward'))
  x.shot('45-recover')
  x.step(34)
  assert.notDeepEqual(opponent(),frozen,'AI must move again')
  x.check();x.c.playStop()
}

// Hold the first piece left, then deliberately stack the centre until the host ends the game.
// Let the normal finish packets supply both teams' scores and remaining life on all three clients.
export function finishMatch({client,frame,ctl,has},versus) {
  const {clients,host,guest,watcher,room,trace,run,press,check}=roomTrial(client,frame,versus?1:0,versus)
  const name=versus?'duel':'coop'
  const button=(u,k)=>ctl(u,'quick.'+k)
  const key=(x,ch)=>press(x,ch,6)
  run(24);check()
  assert(button(host,'hard')&&button(guest,'rot')&&!button(watcher,'hard'))
  assert.equal(button(guest,'hard'),versus)
  host.c.playKey('KeyboardCraftspersonKey38Down',{observe:false});run(19)
  host.c.playKey('KeyboardCraftspersonKey38Up',{observe:false});run(3)
  key(guest,'w')
  key(host,'x')
  for(let i=1;i<=48&&!trace.end;i++){
    for(let z=0;z<60&&!ctl(host,'g1_piece1')&&!trace.end;z++)run(3)
    if(trace.end)break
    assert(ctl(host,'g1_piece1'),'entry wait stalled in '+name)
    if(i%8===2)key(guest,'w')
    if(i===3)key(host,'d')
    if(versus&&i%2===0&&ctl(guest,'g2_piece1'))key(guest,'x')
    key(host,'x')
    if(i%5===0)check()
  }
  const end=trace.end
  assert(end&&end[6]===5,'expected life loss from natural play')
  run(4)
  frame(clients,{...room,stage:4});run(3);check()
  const value=(u,n)=>u.scene().find(v=>v.name===n)?.text
  const report=(u,reverse=false)=>(reverse?[2,1]:[1,2]).map(i=>[value(u,'life'+i),value(u,'total'+i)])
  const actual=report(host)
  for(const u of clients){
    assert(button(u,'exit'))
    if(u!==watcher)assert(button(u,'again'))
    assert.deepEqual(report(u,versus&&u===guest),actual,'winner perspective '+u.id)
    u.shot(name+'-end-'+u.id)
  }
  assert.equal(actual[0][1],'得分 '+end[7])
  assert.equal(actual[1][1],'得分 '+end[8])
  assert.equal(actual[0][0],'0')
  assert(Number(actual[1][0])>0)
  assert(has(host,'对方获胜')&&has(watcher,'紫队获胜'))
  assert(has(guest,versus?'我们赢了':'对方获胜'))
  if(versus)assert(end[7]>end[8],'fixture must cover higher score losing on health')
  console.log('natural end',name,'three reports',actual,'packets',trace.packets)
  guest.click('quick.exit')
  assert(guest.recv().some(v=>v[2]===44))
  frame(clients,{});run(6);check()
  for(const u of clients){
    assert(button(u,u===guest?'start':'coop'),'destination of '+u.id)
    u.c.playStop()
  }
}
