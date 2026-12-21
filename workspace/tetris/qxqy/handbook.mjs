import assert from 'node:assert/strict'

// Real client controls and room frames. The relay never sets the client's tutorial flags.
export function handbook({client,frame,ctl,has,click,exists,readyPiece}) {
  const pc=client(1,'pc-16-9')
  const value=(x,name)=>x.scene().find(n=>n.name===name)?.text
  const rows=x=>x.controls().filter(n=>/^quick\.read\d+$/.test(n.name))
  assert(ctl(pc,'moreUnread'))
  click(pc,'more');assert(ctl(pc,'helpUnread'))
  click(pc,'help')
  assert.equal(rows(pc).length,6)
  assert(has(pc,'11 条未读')&&has(pc,'1 / 2')&&ctl(pc,'read1Unread'))
  pc.shot('01-handbook')
  click(pc,'forward')
  assert.equal(rows(pc).length,5)
  assert(exists(pc,'read11')&&!exists(pc,'read1')&&has(pc,'2 / 2'))
  pc.shot('02-advanced')
  click(pc,'previous')
  pc.key(37);pc.key(41) // S, X select and open the second entry.
  assert(has(pc,'按 G 换第二槽')&&has(pc,'2 / 11'))
  pc.shot('03-slots')
  pc.key(22) // V goes back one level.
  assert(has(pc,'10 条未读')&&!exists(pc,'read2'))
  click(pc,'read1')
  for(const [i,label] of ['旋转','存取','配合','找到图标','同列飞出','收集微粒','两格留雷',
    '新鲜水格','深渊追击','自己冻结','空中贴边'].entries()){
    if(i)click(pc,'forward')
    assert(has(pc,label)&&has(pc,(i+1)+' / 11'),label)
    if(i>=3){
      assert(value(pc,'folioDetail')?.length>0)
      pc.shot('04-lesson-'+(i+1))
    }
  }
  click(pc,'catalog')
  assert(has(pc,'全部已读')&&!ctl(pc,'read1Unread'))
  pc.shot('05-read')
  click(pc,'dismiss');assert(!ctl(pc,'helpUnread'))
  click(pc,'close');assert(!ctl(pc,'moreUnread'))
  click(pc,'start')
  assert(ctl(pc,'practiceAttach')&&ctl(pc,'practiceTransfer')&&ctl(pc,'practiceContactTip'))
  pc.shot('06-practice')
  pc.step(330)
  assert(exists(pc,'skip')&&ctl(pc,'firstIce'),'single practice must not expire after 10 seconds')
  click(pc,'skip')
  assert(exists(pc,'hard')&&!exists(pc,'skip')&&!ctl(pc,'firstIce'))
  // Follow the actual F / G lesson. The pieces in this first bag have distinct colors.
  const color=name=>pc.scene().find(n=>n.name===name)?.imageColor
  const nextPiece=()=>{pc.key(41);assert(readyPiece(pc)>=0)}
  const first=color('g1_piece1')
  assert(first)
  pc.key(40)
  assert.equal(color('savetet1'),first)
  pc.key(14);pc.key(40)
  assert(!ctl(pc,'save2tet1')&&!exists(pc,'hold2'),'one store per turn')
  nextPiece()
  const second=color('g1_piece1')
  assert(second&&second!==first)
  pc.key(40)
  assert.equal(color('save2tet1'),second)
  nextPiece()
  assert(exists(pc,'slot1')&&exists(pc,'slot2')&&value(pc,'key_hold2Letter')==='G')
  pc.shot('06-two-slots')
  const before=color('g1_piece1')
  pc.key(14)
  assert.equal(color('g1_piece1'),second)
  assert.equal(color('save2tet1'),before)
  pc.key(40)
  assert.equal(color('g1_piece1'),second,'cannot swap twice before locking')
  nextPiece();pc.key(40)
  assert.equal(color('g1_piece1'),first)
  pc.shot('06-swapped')
  pc.check();pc.c.playStop()

  const host=client(1,'mobile-16-9'),guest=client(5,'pc-16-9')
  const pair=[host,guest],players=[1,5]
  const prepare=left=>frame(pair,{players,stage:2,mode:1,left})
  prepare(36)
  assert(exists(host,'skip')&&exists(guest,'skip'))
  host.shot('07-online-practice')
  click(host,'skip')
  assert(host.recv().some(p=>p[2]===48),'independent player sent READY')
  assert(exists(host,'help')&&has(host,'还剩 36 秒'))
  host.shot('08-wait')
  click(host,'help')
  assert.equal(rows(host).length,6)
  prepare(24)
  assert.equal(value(host,'waitTime'),'还剩 24 秒')
  host.shot('09-wait-list')
  click(host,'read4')
  prepare(2)
  assert(exists(host,'catalog')&&has(host,'还剩 2 秒')&&has(host,'贴边反应'))
  assert(!guest.recv().some(p=>p[2]===48)&&exists(guest,'skip'))
  host.shot('10-wait-detail')
  prepare(1)
  assert(guest.recv().some(p=>p[2]===48)&&exists(guest,'help'),'last second readies the other player')
  guest.key(15) // H opens the same book while waiting.
  assert.equal(rows(guest).length,6)
  frame(pair,{players,stage:3,mode:1})
  for(const x of pair){
    x.step(3);x.check()
    assert(!exists(x,'catalog')&&!exists(x,'dismiss')&&!ctl(x,'waitTime')&&!rows(x).length)
    assert(exists(x,'hard'),'RUN must close both list and detail on '+x.id)
    x.shot('11-live')
    x.c.playStop()
  }
  console.log('Handbook: 11 entries, all read, solo skip, READY at 1s, list and detail closed on RUN')
}
