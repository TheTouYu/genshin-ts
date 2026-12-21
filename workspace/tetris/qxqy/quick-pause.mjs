import assert from 'node:assert/strict'

// Use the real cursor and key streams, including a held direction across the
// practice → game boundary. No injected game state or modified client clock.
export function pauseTrial({client,frame,ctl,has,click,exists,readyPiece}) {
  const label=(u,k)=>u.scene().find(n=>n.name===k)?.text
  const box=(u,k)=>u.controls().find(n=>n.name===k)?.box
  const remaining=u=>{
    const value=label(u,'remaining')
    assert.match(value,/^\d+:\d{2}$/)
    const [m,s]=value.split(':').map(Number)
    return m*60+s
  }
  const stageEnded=u=>u.c.playGet().server.inbound.some(p=>p.name==='tetris_settle')
  const wait=u=>{for(let i=0;i<4;i++)u.c.playStep(1,{observe:false});u.check()}
  const paused=u=>{
    assert(has(u,'已暂停')&&exists(u,'resume')&&exists(u,'help')&&exists(u,'quit')&&exists(u,'ghost'))
    assert(exists(u,'settle')&&!exists(u,'hard')&&!exists(u,'left')&&!exists(u,'skill'))
  }
  const x=client(1,'mobile-4-3')
  click(x,'start')
  assert(has(x,'新手练习')&&has(x,'填满四行即过关'))
  click(x,'exit')
  assert(exists(x,'start')&&!stageEnded(x))
  click(x,'more');click(x,'goal');click(x,'ai')
  assert(has(x,'新手练习')&&has(x,'4 分钟 · 比消行')&&exists(x,'skip'))
  x.shot('practice')
  const left=()=>box(x,'moving1').left
  const start=left()
  let first,held
  x.click('quick.left',()=>{first=left();x.step(22);held=left()})
  assert(held<first&&first<start,'touch must act on Down and repeat while held')
  x.step(10)
  assert.equal(left(),held,'pointer release must not add a click')
  click(x,'right')
  assert(Math.abs(left()-held-(start-first))<.1,'tap must move one cell')
  x.c.playKey('KeyboardCraftspersonKey39Down',{observe:false})
  click(x,'skip')
  readyPiece(x)
  const piece=()=>box(x,'g1_piece1')
  const born=piece().left
  x.step(15)
  assert.equal(piece().left,born,'practice hold must not escape into the match')
  x.c.playKey('KeyboardCraftspersonKey39Up',{observe:false})
  assert(has(x,'暂停')&&ctl(x,'g1_ghost1fill'))
  x.shot('live')
  const before=remaining(x),column=piece().left
  click(x,'back');paused(x)
  click(x,'ghost')
  assert(has(x,'落点虚影　关'))
  x.shot('paused')
  click(x,'settle')
  assert(has(x,'还需')&&!stageEnded(x))
  click(x,'help');assert(exists(x,'dismiss'))
  wait(x);click(x,'dismiss');paused(x)
  x.key(41);x.key(38);wait(x);paused(x)
  click(x,'resume')
  const after=remaining(x)
  assert(before-after>=0&&before-after<=1,'local AI timer advanced during pause')
  assert.equal(piece().left,column,'paused input leaked into gameplay')
  assert(!ctl(x,'g1_ghost1fill'))
  x.shot('no-ghost')
  x.step(36);assert(remaining(x)<after,'resume must restart the timer')
  click(x,'back');assert(has(x,'落点虚影　关'))
  click(x,'quit');assert(exists(x,'start')&&!stageEnded(x))
  click(x,'start');click(x,'skip');readyPiece(x)
  assert(!ctl(x,'g1_ghost1fill'),'local setting persists in this session')
  click(x,'back');click(x,'ghost');click(x,'resume')
  assert(ctl(x,'g1_ghost1fill'))
  x.check();x.c.playStop()

  const pc=client(1,'pc-16-9')
  click(pc,'start');pc.key(22)
  assert(exists(pc,'start')&&!stageEnded(pc))
  click(pc,'start')
  for(const k of [36,39,41])pc.key(k)
  pc.step(30)
  click(pc,'hard');pc.step(5)
  click(pc,'back');click(pc,'quit')
  click(pc,'deathmatch');readyPiece(pc)
  const col=box(pc,'g1_piece1').left
  pc.key(22);paused(pc)
  pc.key(2);assert(has(pc,'落点虚影　关'))
  pc.shot('paused')
  pc.key(15);pc.key(22);paused(pc)
  wait(pc);pc.key(22)
  assert.equal(box(pc,'g1_piece1').left,col)
  assert(!ctl(pc,'g1_ghost1fill'))
  pc.key(22);pc.key(1)
  assert(exists(pc,'start')&&!stageEnded(pc))
  pc.check();pc.c.playStop()

  const h=client(1,'mobile-16-9')
  frame([h],{roster:[1,5],players:[1,5],stage:3,mode:1})
  h.step(6)
  assert(has(h,'退局')&&!exists(h,'resume'))
  click(h,'back')
  assert(has(h,'确认退局')&&has(h,'取消')&&exists(h,'hard')&&exists(h,'settle'))
  const online=remaining(h)
  h.step(36)
  assert(remaining(h)<online,'online exit confirmation must not pause the match')
  h.shot('online')
  click(h,'back');assert(!exists(h,'quit')&&exists(h,'hard'))
  click(h,'back');click(h,'quit')
  assert(h.recv().some(p=>p[2]===44)&&!stageEnded(h))
  h.check();h.c.playStop()
  console.log('practice Down/hold/release',start,first,held,'local AI seconds',before,after,'online continued')
}
