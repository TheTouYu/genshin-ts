// Full-screen silent capture at the original 1600x900 canvas, two simulation ticks per sample.
import {open} from './session.mjs'
import assert from 'node:assert/strict'
import {join,resolve} from 'node:path'
import {readFileSync,writeFileSync,mkdirSync} from 'node:fs'
import {homedir} from 'node:os'
import {execFileSync} from 'node:child_process'
const dir=resolve(process.argv[2])
const {fp}=JSON.parse(readFileSync(join(dir,'shots.json'),'utf8'))
const sub=join(dir,'replay-'+process.pid)
mkdirSync(sub,{recursive:true})
const p=await open({main:'swing.lua',modules:['rules','ui','strike'],work:'film-'+process.pid})
let index=0,frames=0
async function record(n=1,pause=0){
 for(let i=0;i<n;i++){
  await p.step(2)
  const data=await p.browser.evaluate(`(async()=>{
   const res=await fetch('/api/play',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({action:'get',args:{view:true}})})
   const {value:v}=await res.json()
   if(v.mountError)throw Error(v.mountError)
   const r=window.r
   await r.applyScene(v.scene,v.canvasWidth,v.canvasHeight)
   await Promise.all([...r.imageTextures.values()].map(e=>e.promise))
   r.app.render()
   return r.canvas.toDataURL('image/jpeg',.97).split(',')[1]
  })()`)
  const img=Buffer.from(data,'base64')
  assert(img.length>100000)
  // Reading pauses only on the frame before an input and after an action.
  const reps=i===n-1?pause+1:1
  for(let j=0;j<reps;j++)writeFileSync(join(sub,String(index++).padStart(4,'0')+'.jpg'),img)
  frames++
 }
}
async function attack(duration=1,wait=8,pause=8){
 await p.down(800,335)
 await record(duration)
 await p.up()
 await record(wait,pause)
}
try{
 assert.equal(p.fp,fp)
 await p.step(3)
 const meta=await p.shot(join(sub,'start.png'))
 assert.deepEqual(meta.bad,[])
 for(const [key,fixture,hold] of [['1'],['1','G'],['2'],['3'],['4'],['4','G'],['4',null,8],['4','E'],['5'],['5',null,11],['5','G',11]]){
  await p.press(key)
  if(fixture)await p.press(fixture)
  await record(1,4)
  if(key==='1'&&!fixture)await attack(1,9,2)
  await attack(hold,key==='4'||fixture==='G'?12:10,9)
  const log=(await p.get()).logs.map(l=>l.text).filter(l=>l?.startsWith('blade/hit')).at(-1)
  assert(log.includes('w='+key+' ')&&log.includes('charged='+(hold?1:0)))
  console.log(index,log)
 }
}finally{await p.close()}
const exe=process.env.FFMPEG||join(homedir(),'.dsh/tools/ffmpeg/bin/ffmpeg.exe')
const dest=join(dir,'review')
mkdirSync(dest,{recursive:true})
execFileSync(exe,['-v','error','-y','-framerate','15','-i',join(sub,'%04d.jpg'),'-an','-c:v','libx264','-crf','15','-pix_fmt','yuv420p','-movflags','+faststart',join(dest,'screen.mp4')],{windowsHide:true})
console.log(frames,'distinct captures,',index,'total frames')
