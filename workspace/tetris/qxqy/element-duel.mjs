import assert from 'node:assert/strict'

// Real direct-play controls. Round 1, group two has T I O S J Z L. No board or skill edits.
export function exerciseTactics({client,frame,ctl,has},pending,branch) {
  const host=client(1,'mobile-16-9')
  const guest=client(5,'pc-16-9')
  const watcher=client(8,'mobile-16-9')
  const clients=[host,guest,watcher]
  frame(clients,{roster:[1,5,8],players:[1,5],watch:[8],mode:1,stage:3})
  let packets=0
  const run=(n=1)=>{
    for(let j=0;j<n;j++){
      for(const u of [guest,watcher])for(const v of u.recv())if([30,31].includes(v[2]))host.send(v)
      host.step()
      for(const v of host.recv())if([32,33,36,20].includes(v[2])){
        packets++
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
    console.log(branch,'confirmed from real inputs, packets',packets)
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
  console.log('freeze '+label+' verified on three clients. packets',packets)
  for(const x of clients)x.c.playStop()
}
