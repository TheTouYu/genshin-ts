// Open a separate simulator. Never attach tests to the player's session or progress file.
import assert from 'node:assert/strict'
import {join} from 'node:path'
import {readFileSync,writeFileSync} from 'node:fs'
import {open} from './session.mjs'
const work='route-'+process.pid
const routes=readFileSync(new URL('./routes.txt',import.meta.url),'utf8').trimEnd().split(/\r?\n/)
assert.equal(routes.length,10)
for(const seq of routes) assert.match(seq,/^[mM1234XADSWFGEQK]+$/)
const p=await open({work})
const getLogs=async()=> (await p.get()).logs.map(l=>l.text)
const last=async key=>(await getLogs()).filter(l=>l.startsWith(key)).at(-1)
const shot=async k=>{
 const m=await p.shot(join(p.workspace,k+'.png'))
 assert.deepEqual(m.bad,[],k+' paint')
}
const tap=async()=>p.click(800,335)
const play=async(seq,lv)=>{
 for(const ch of seq){
  if(ch==='m')await tap()
  else if(ch==='M'){
   await p.down(785,329);await p.step(34)
   if(lv===6)await shot('charge')
   await p.up();await p.step(2)
  }else{
   await p.press(ch)
   if(ch==='X')await p.step(13)
  }
 }
}
console.log(p.fp,p.workspace)
try{
 await p.step(3)
 await shot('start')
 assert(!(await p.find('skill')),'locked E is visible')
 await p.press('3')
 assert.match(await last('bud/input'),/ok=0.*第 6 关/)
 await shot('locked')
 await p.click('help');await shot('help');await p.click('map')
 await p.click('stage6')
 assert.match(await last('adv/page'),/map lv=1/)
 await shot('map')
 await p.click('back');await p.press('H')
 await p.press('R')
 for(const [i,seq] of routes.entries()){
  const lv=i+1
  assert.equal(await last('adv/page'),'adv/page battle lv='+lv)
  if(lv>1)await shot('start'+lv)
  if(lv===2)assert(await p.find('skill'),'new E missing')
  if(lv===1){
   await tap();await p.step(4);await shot('first')
   await play(seq.slice(1),lv)
  }else await play(seq,lv)
  await p.step(53)
  const result=await last('bud/result')
  console.log(lv,result)
  assert.match(result||'',new RegExp('lv='+lv+' .*教学完成'))
  assert.equal(await last('bud/unlocked'),'bud/unlocked '+(lv+1))
  await shot('win'+lv)
  if(i%2===0)await p.click('next')
  else await p.press('X')
 }
 assert.equal(await last('adv/page'),'adv/page battle lv=11')
 await play('3MMX',11);await p.down(800,333);await p.step(34);await p.up();await p.step(2)
 await p.down(800,333);await p.step(34);await shot('short')
 await p.up();await p.step(3)
 assert.match(await last('bud/input'),/ok=0.*tier=2.*sp=32 uses=1.*重击需 40/)
 console.log(await last('bud/input'))
 await shot('reject')
 await p.press('H');await p.click('map');await p.click('stage1')
 await play('X'.repeat(9),1);await shot('rescue');await play('X'.repeat(5),1);await p.step(55)
 assert.match(await last('adv/end'),/loss/)
 assert.match(await last('bud/result'),/堆到顶端/)
 await shot('loss')
 await p.click('teach')
 assert.equal(await last('adv/page'),'adv/page pause lv=1')
 await p.click('resume');await p.press('H');await p.click('map');await p.click('stage11')
 assert.equal(await last('adv/page'),'adv/page battle lv=11')
 console.log('OK',p.fp)
}finally{
 const logs=await getLogs()
 writeFileSync(join(p.workspace,'logs.json'),JSON.stringify(logs,null,2))
 console.log(logs.slice(-5))
 await p.close()
}
