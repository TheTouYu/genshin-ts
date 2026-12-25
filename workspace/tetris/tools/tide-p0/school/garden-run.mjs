// Recorded inputs in the real simulator. Use day zero so the expected puzzle is reproducible.
import {open} from './session.mjs'
import assert from 'node:assert/strict'
import {join} from 'node:path'
import {writeFileSync} from 'node:fs'
const p=await open({study:true,day:0,work:'garden-'+process.pid+'-'+Date.now()})
const logs=async()=> (await p.get()).logs.map(x=>x.text)
const last=async k=>(await logs()).filter(x=>x.startsWith(k)).at(-1)
const shot=async k=>{
 const m=await p.shot(join(p.workspace,k+'.png'))
 assert.deepEqual(m.bad,[],k)
}
const press=async seq=>{
 for(const k of seq){
  if(k==='m')await p.click(800,335)
  else await p.press(k)
  if(k==='X')await p.step(13)
 }
}
const finish=async(n,path,award,suffix='')=>{
 await press(path);await p.step(59)
 const result=await last('bud/result')
 assert(result?.startsWith('bud/result lv='+n+' '),JSON.stringify((await logs()).slice(-9)))
 assert.match(await last('adv/end'),/adv\/end win/)
 if(award!=null)assert((await last('study/award')).includes('earned='+award+' '),await last('study/award'))
 console.log(n,path,award,result)
 if(n>=5)await shot('win'+n+suffix)
}
console.log(p.fp,p.workspace)
try{
 await p.step(10)
 for(const [i,path] of ['mAAm','AE','DXAAX','DmDDm','AAAE','mAAAE','AAAmDDE'].entries()){
  const n=i+1
  assert.equal(await last('adv/page'),'adv/page battle lv='+n)
  if(n===4||n===5){
   assert(!await p.find('focusPlate'),'showed the answer on return')
   assert(!await p.find('focush1'))
  }
  if(n>=3)await shot('lesson'+n)
  await finish(n,path,[2,2,null,2,2,0,2][i])
  if(n===4||n===5)assert.equal(await last('garden/recall'),'garden/recall '+n+' hint=false skip=false retries=0')
  if(n===6){
   await p.click('restart')
   await finish(n,'EAAAm',2,'b')
  }
  if(n<7){
   await p.click('next')
   await p.step(30)
  }
 }
 await p.click('next');await p.step(9);await shot('earned')
 await p.click('chooseSkin');await p.step(3);await shot('normal')
 assert.equal(await last('garden/look'),'garden/look false')
 await finish(7,'AAAmDDE',2,'b')
 assert.equal((await logs()).filter(v=>v.startsWith('garden/reward ')).length,1)
 await p.click('home');await p.step(8)
 assert.equal(await last('adv/page'),'adv/page battle lv=1')
 console.log('PASS',p.fp,'recall, recombination, daily, cosmetic only')
}finally{
 try{writeFileSync(join(p.workspace,'garden.json'),JSON.stringify(await logs(),null,2))}finally{await p.close()}
}
