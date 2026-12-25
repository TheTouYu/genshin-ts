// Browser-level smoke. Uses a private progress file and real browser input.
import {launch} from './run.mjs'
import {workRoot} from './session.mjs'
import {via} from './runtime-fx.mjs'
import {join} from 'node:path'
import {readFileSync,existsSync} from 'node:fs'
import assert from 'node:assert/strict'
const {startTestBrowser}=await via('web/test/browser-helper.mjs')
const profile=join(workRoot,'smoke-'+process.pid+'-'+Date.now()+'.txt')
const study=process.argv.includes('--study')
const app=await launch({profile,study})
let b
try{
 b=await startTestBrowser(app.workspace,['--disable-background-networking','--disable-extensions'])
 const send=(op,args)=>b.send(op,args,b.sessionId)
 await send('Emulation.setDeviceMetricsOverride',{width:1280,height:720,deviceScaleFactor:1,mobile:false})
 const state=async()=>{
  const r=await fetch(app.url.replace('/adventure','')+'/api/play',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'get',args:{compact:true}})})
  return (await r.json()).value
 }
 const waitLog=async(needle)=>{
  const t0=Date.now()
  while(Date.now()-t0<8000){
   const s=await state()
   const match=s.logs?.find(l=>l.text.includes(needle))
   if(match){console.log(match.text);return}
   await new Promise(resolve=>setTimeout(resolve,100))
  }
  throw Error('Missing browser event '+needle)
 }
 const nav=async()=>{
  await b.navigate(app.url)
  await b.wait('window.__qxqySession?.snapshot?.frame>3')
 }
 const click=async()=>{
  for(const type of ['mouseMoved','mousePressed','mouseReleased']){
   await send('Input.dispatchMouseEvent',{type,x:632,y:257,button:type==='mouseMoved'?'none':'left',buttons:type==='mousePressed'?1:0,clickCount:1})
  }
 }
 const key=async(code)=>{
  for(const type of ['keyDown','keyUp'])await send('Input.dispatchKeyEvent',{type,code:'Key'+code,key:code.toLowerCase(),windowsVirtualKeyCode:code.charCodeAt(0)})
 }
 console.log(app.fp,app.url)
 await nav()
 if(study)await waitLog('study/start 1 attack')
 await click();await waitLog('progress=1')
 if(study){await click();await waitLog('study/retry attack aim=4 target=2 progress=1 left=1')}
 await key('A');await waitLog('key=left ok=1 target=3')
 await key('A');await waitLog('key=left ok=1 target=2')
 await click();await waitLog('bud/unlocked 2')
 await waitLog('adv/draw result')
 await nav()
 await waitLog('bud/unlocked 2')
 assert(existsSync(profile)&&readFileSync(profile,'utf8')==='2','missing persisted level')
 console.log('browser pass: click, move, win, reload, saved level 2')
}finally{await b?.close();await app.close()}
