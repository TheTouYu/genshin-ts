// Record only the live game renderer. No added pixels on the board, no gameplay patches on disk.
import {open} from './session.mjs'
import assert from 'node:assert/strict'
import {join} from 'node:path'
import {mkdirSync,writeFileSync} from 'node:fs'
const p=await open({main:'swing.lua',modules:['rules','ui','strike'],work:'strike-'+process.pid})
const out=p.workspace
console.log(out,p.fp)
const cases=[
 ['great',1,1],['great-far',1,0],['combo',1,3],['frost',1,1],
 ['sword',2,3],['sword-far',2,0],['lance',3,3],['lance-far',3,0],
 ['leaf',4,1],['leaf-far',4,0],['forest',4,2,16],['bloom',4,1],
 ['bow',5,1],['bow-far',5,0],['ice',5,1,22],['ice-far',5,0,22]
]
const printshot=async file=>{
 const meta=await p.shot(join(out,file+'.png'))
 assert.deepEqual(meta.bad,[])
}
const grab=async(file)=>{
 const frame=await p.browser.evaluate(`(async()=>{
   const res=await fetch('/api/play',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({action:'get',args:{view:true}})})
   const {value:v}=await res.json()
   if(v.mountError)throw Error(v.mountError)
   const r=window.r
   await r.applyScene(v.scene,v.canvasWidth,v.canvasHeight)
   await Promise.all([...r.imageTextures.values()].map(e=>e.promise))
   r.app.render()
   const c=window.clip??=document.createElement('canvas')
   c.width=400;c.height=840
   const g=c.getContext('2d')
   g.drawImage(r.canvas,600,60,400,840,0,0,400,840)
   const data=c.toDataURL().split(',')[1]
   return {data,n:v.frame,invalid:v.scene.nodes.filter(n=>n.primitive==='missing'||n.visible!==false&&n.textLayout?.fits===false).map(n=>n.name)}
 })()`)
 assert.deepEqual(frame.invalid,[])
 const raw=Buffer.from(frame.data,'base64')
 assert(raw.length>8000,'blank '+file)
 writeFileSync(join(out,file+'.png'),raw)
 return frame.n
}
const report={fp:p.fp,shots:{},fps:30}
try{
 await p.step(3)
 await printshot('base')
 for(const [name,w,hits,hold] of cases){
  const start=(await p.get()).logs.length
  const dir=join(out,name)
  mkdirSync(dir,{recursive:true})
  await p.press(String(w))
  if(name.endsWith('far'))await p.press('G')
  if(name==='frost')await p.press('H')
  if(name==='bloom')await p.press('E')
  if(name==='combo'){await p.click(800,335);await p.step(16)}
  let frames=[]
  const cap=async n=>frames.push([n,await grab(name+'/'+n)])
  await cap(-1)
  await p.down(800,335)
  if(hold){
   for(let i=0;i<hold;i+=2){await p.step(2);await cap(i-hold-1)}
  }else await p.step(2)
  await p.up()
  for(let j=1;j<=25;j++){
   await p.step(1)
   if(j<=16||j%2===1)await cap(j)
   if(j===({great:6,combo:8,sword:4,lance:5,leaf:8,forest:9,bow:6,ice:6,'ice-far':11})[name])await printshot(name+'-cast')
   if(j===({great:11,combo:12,sword:9,lance:8,leaf:15,forest:15,bow:10,ice:15,'leaf-far':13})[name])await printshot(name+'-land')
  }
  const lines=(await p.get()).logs.map(l=>l.text)
  const log=lines.filter(l=>l?.includes('blade/hit')).at(-1)
  const peak=Math.max(...lines.slice(start).filter(l=>l?.startsWith('blade/fx ')).map(l=>+l.split(' ')[1]))
  console.log(name,log,peak)
  assert(log?.includes('w='+w+' ')&&log.includes('hits='+hits+' ')&&log.includes('charged='+(hold?1:0)),log)
  if(name==='combo')assert(log.includes('chain=2')&&log.includes('break=3'))
  assert(peak>0&&peak<=22,'primitive budget '+peak)
  if(name==='forest')assert(log.includes('附草')&&log.includes('sp=60'))
  if(name==='frost')assert(log.includes('ice=1'))
  if(name==='ice')assert(log.includes('冻结'))
  if(name==='bloom')assert(log.includes('绽放'))
  report.shots[name]={frames,log,peak,hold}
  writeFileSync(join(out,'shots.json'),JSON.stringify(report,null,2))
 }
 await p.press('4')
 await p.down(800,360);await p.step(15);await p.up();await p.step(23)
 await p.press('K',1);await p.press('K',1);await p.press('S',1);await p.press('S',15)
 await p.step(3)
 const logs=(await p.get()).logs.map(l=>l.text).filter(l=>l?.startsWith('blade/'))
 console.log(logs.slice(-9))
 writeFileSync(join(out,'events.json'),JSON.stringify(logs,null,1))
 assert(logs.some(l=>l.includes('切换至弓 sp=60')))
 assert(logs.some(l=>l.includes('切换冷却中 sp=60')))
 assert(logs.some(l=>l.includes('下移 3 格 sp=45 locks=0')))
 assert(logs.some(l=>l.includes('直接落定 sp=30 locks=1')))
}finally{await p.close()}
