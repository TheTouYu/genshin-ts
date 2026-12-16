import assert from 'node:assert/strict'
export function run({client,frame,ctl,has}) {
  const test=process.argv.find(x=>x.startsWith('--suite='))?.slice(8)
  const mobile='mobile-16-9', pc='pc-16-9'
  const click=(x,id)=>{x.check();x.click('quick.'+id);x.check()}
  const exists=(x,id)=>ctl(x,'quick.'+id)
  assert(!test||['solo','multi','six','crowd'].includes(test),'unknown quick-play suite')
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
    for(const x of clients){x.step(24);assert.equal(requirePacket(x,48)[4],1)}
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
    for(const x of clients){x.check();assert(has(x,'我'))}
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
      assert.equal(singles,size-4,'solo roles in '+size)
      for(let i=0;i<size;++i){const x=group[i];click(x,split[i][0]?'hard':'rot');x.check()}
      relay(group,19)
      console.log('pvp',size,'solo',singles,'clients',group.map(x=>x.id))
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
    x.shot('02-solo')
    for(const key of ['hard','right','hard','left','hard'])click(x,key)
    x.step(10)
    x.shot('02-locked')
    x.key(27);x.key(27)
    assert(has(x,'技能'))
    click(x,'skill')
    x.step(6)
    assert(x.logs().some(t=>t.includes('skill cast slot=1')&&t.includes('ok=true')))
    click(x,'back')
    click(x,'quit')
    assert(exists(x,'start'))
    click(x,'more'); click(x,'ai')
    x.step(6)
    assert(exists(x,'hard')&&has(x,'AI'))
    x.shot('03-ai')
    click(x,'back');click(x,'quit')
    assert(exists(x,'start'))
    click(x,'start')
    for(let i=0; i<18&&exists(x,'hard'); ++i){x.key(41);x.step(5)}
    x.step(14)
    assert(exists(x,'again'),'local top-out did not produce the results screen')
    x.shot('09-local')
    click(x,'again')
    x.step(6)
    assert(exists(x,'hard')&&exists(x,'back'))
    x.c.playStop()
  }
  if(!test||test==='multi'){
    const a=client(1,mobile),b=client(5,pc),pair=[a,b],players=[1,5]
    const take=(x,k)=>{const v=x.recv();const p=v.findLast(t=>t[2]===k);assert(p,'client '+x.id+' expected '+k+' got '+JSON.stringify(v.slice(-4)));return p}
    const relay=(x,y)=>{const v=take(x,53);y.send([x.id,0,69,x.id,v[3],v[4],v[5],v[6],0,0]);y.step(2);y.check()}
    frame(pair,{})
    click(a,'coop')
    assert.equal(take(a,42)[3],0)
    frame(pair,{players:[1],stage:1})
    click(b,'coop')
    assert.equal(take(b,43)[4],0)
    frame(pair,{players,stage:1})
    for(const x of pair){x.step(42);assert.equal(take(x,47)[4],0)}
    frame(pair,{players,stage:1,coop:2})
    a.step(38)
    take(a,49)
    frame(pair,{players,stage:2})
    for(const x of pair)x.step(33)
    assert(has(b,'旋转')&&has(a,'直落'))
    a.shot('05-action')
    b.shot('05-rotate')
    assert(!exists(a,'rot')&&!exists(b,'left'))
    click(b,'rot');relay(b,a)
    click(a,'right');click(a,'hard');relay(a,b)
    for(const x of pair){assert(has(x,'四消'));x.step(24);take(x,48)}
    frame(pair,{players,stage:3})
    for(const x of pair)x.step(5)
    a.shot('06-action')
    b.shot('06-rotate')
    assert(exists(a,'left')&&!exists(a,'rot')&&exists(b,'rot')&&!exists(b,'left'))
    click(b,'rot')
    click(a,'hard')
    frame(pair,{players,stage:4})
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
    const tick=(n=1)=>{for(let i=0;i<n;i++){
      for(const x of clients){
        for(const v of x.recv()){
          if([30,31].includes(v[2])&&x!==h)h.send(v)
          if(v[2]>=32&&v[2]<=37&&x===h){r.send(v);w.send(v)}
          if(v[2]===54&&v[3]===15108&&x===h)for(const y of [r,w])y.send([1,0,70,1,v[3],v[4],0,0,0,0])
        }
        x.step()
      }
    }}
    frame(clients,{roster})
    tick(3)
    click(h,'versus')
    click(w,'watch')
    frame(clients,{roster,players,watch,stage:1,mode:1,coop:1,pvp:5})
    h.shot('04-vote')
    frame(clients,{roster,players,watch,stage:3,mode:1})
    tick(39)
    for(const x of clients)x.check()
    assert(exists(h,'left')&&!exists(h,'rot'))
    assert(exists(r,'rot')&&!exists(r,'left'))
    assert(exists(w,'next')&&!exists(w,'left')&&!exists(w,'rot'))
    click(r,'rot')
    tick(5)
    click(h,'hard')
    tick(26)
    h.shot('07-six')
    r.shot('07-partner')
    w.shot('08-watch')
    assert(has(h,'我')&&has(r,'我')&&has(w,'观战中'))
    click(w,'next')
    assert(has(w,'已预约'))
    frame(clients,{roster,players,watch,stage:4,mode:1})
    h.shot('09-result')
    assert(!has(h,'—'))
    frame(clients,{roster:[...roster,2],players:[...players,2,8],stage:1,round:2})
    h.shot('04-eight')
    frame(clients,{roster,players,watch,stage:3,round:3})
    tick(27)
    h.shot('06-coop')
    for(const x of clients){x.check();x.c.playStop()}
  }
}
