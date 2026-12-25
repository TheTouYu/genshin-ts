// Exercise the actual pointer, keyboard and renderer. No replay modifies an existing profile.
import {open} from './session.mjs'
import assert from 'node:assert/strict'
import {writeFileSync,mkdirSync} from 'node:fs'
import {join,resolve} from 'node:path'
import {execFileSync} from 'node:child_process'
import {homedir} from 'node:os'
const film=process.argv.includes('--film')
const root=resolve('.scratch','lessons-'+process.pid+'-'+Date.now())
mkdirSync(root)
const p=await open({study:true,work:root,scale:film?.8:1})
let frames=0
const images=[]
const events=[]
const log=async()=> (await p.get()).logs.map(l=>l.text)
const expect=async prefix=>{
 const found=(await log()).find(s=>s.startsWith(prefix))
 assert(found,'missing '+prefix)
 console.log(frames,found)
}
async function capture(label){
 const m=await p.shot(join(root,film?String(frames).padStart(4,'0')+'.png':label+'.png'))
 assert.deepEqual(m.bad,[],label+' text layout')
 assert.equal(m.frame,frames)
 assert(!m.effects.some(v=>v.error))
 images.push({label,frame:m.frame,hash:m.sha256})
}
async function wait(n,label){
 for(let i=0;i<n;i++){
  await p.step(1)
  frames++
  if(film||i+1===n&&label)await capture(i+1===n&&label||'')
 }
}
async function button(k,hold=2){
 events.push([frames,k])
 if(k==='tap')await p.down(800,335)
 else if(k.length>1)await p.down(k)
 else await p.keyDown(k)
 await wait(hold)
 if(k.length>1)await p.up()
 else await p.keyUp(k)
 await wait(1)
}
console.log(p.fp,root)
try{
 await wait(31,'start')
 await button('tap',3);await wait(6,'bloom')
 await expect('study/verified 1 progress=1 left=1')
 await wait(6,'flight');await wait(22,'transfer')
 assert(!await p.find('focush1'),'the second answer must not be highlighted')
 await button('tap');await wait(18,'retry')
 await expect('study/retry attack aim=4 target=2 progress=1 left=1')
 await button('A',1);await wait(6)
 await button('A',1);await wait(12,'aim')
 await button('tap');await wait(41,'panel');await wait(36,'won')
 await expect('study/award 1 earned=2 best=2')
 await button('next');await wait(6,'bridge');await wait(38,'link')
 await button('A');await wait(12,'two-stars')
 await button('A');await wait(20,'one-star')
 await button('E');await wait(71,'one')
 await expect('study/award 2 earned=1 best=1')
 await button('restart');await wait(15)
 await button('A');await wait(16,'ready')
 await button('skill');await wait(75,'two')
 await expect('study/award 2 earned=2 best=2')
 await expect('bud/unlocked 3')
 if(!film){
  await button('restart')
  await button('E')
  await expect('study/retry skill aim=4 target=3 progress=0 left=2')
  for(let i=0;i<3;i++)await button('A')
  await wait(8,'none-preview')
  await button('E');await wait(60,'none')
  await expect('study/award 2 earned=0 best=2')
  await button('map');await wait(8,'map')
  await button('stage1')
  await button('tap');await wait(30)
  await button('help');await wait(11)
  assert(!await p.find('focusPlate'))
  await button('resume');await wait(2)
  assert(!await p.find('focush1'))
  await wait(114,'rescue')
  assert(await p.find('focush1'),'idle hint absent')
  await button('skipStudy');await wait(5,'free')
  await expect('study/skip progress=1')
  assert(!await p.find('focusPlate'))
  assert(await p.find('hard'))
  await button('R')
  await p.down(800,335);await wait(2);await button('D');await p.up();await wait(3)
  assert.match((await log()).filter(v=>v.startsWith('bud/input')).at(-1),/ok=0.*uses=2 progress=0.*取消/)
  await button('R');await wait(9,'reset')
  assert(await p.find('focusPlate'))
  await button('help');await wait(9);await button('map');await wait(10)
  await button('stage3');await wait(10,'original')
  assert(!await p.find('focusPlate')&&await p.find('lessonNow'))
 }
 console.log('PASS',frames,'ticks',images.length,'captures')
}finally{
 try{
  writeFileSync(join(root,'replay.json'),JSON.stringify({fps:30,fp:p.fp,frames,events,images,logs:await log()},null,2))
 }finally{await p.close()}
}
if(film){
 const exe=process.env.FFMPEG||join(homedir(),'.dsh/tools/ffmpeg/bin/ffmpeg.exe')
 execFileSync(exe,['-nostdin','-n','-v','error','-framerate','30','-start_number','1','-i',join(root,'%04d.png'),'-an','-c:v','libx264','-crf','16','-pix_fmt','yuv420p','-movflags','+faststart',join(root,'first.mp4')],{windowsHide:true})
}
