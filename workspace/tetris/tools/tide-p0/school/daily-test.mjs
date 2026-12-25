import assert from 'node:assert/strict'
import {launch} from './run.mjs'
import {via} from './runtime-fx.mjs'
import {join,resolve} from 'node:path'
import fs from 'node:fs'
const {startTestBrowser}=await via('web/test/browser-helper.mjs')
const stampDir=resolve('.scratch/daily-test-'+Date.now()),stamp=join(stampDir,'0.stamp')
async function run(start,day=0){
 const app=await launch({study:true,day,unlocked:7,stampDir})
 let b
 try{
  b=await startTestBrowser(app.workspace,['--disable-background-networking','--disable-extensions'])
  const send=(op,args)=>b.send(op,args,b.sessionId)
  await send('Emulation.setDeviceMetricsOverride',{width:1280,height:720,deviceScaleFactor:1,mobile:false})
  const api=async a=>(await(await fetch(app.url.replace('/adventure','')+'/api/play',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({action:'get',args:a})})).json()).value
  const logs=async()=> (await api({compact:true})).logs.map(l=>l.text)
  const wait=async phrase=>{
    for(let i=0;i<100;i++){
      const m=(await logs()).find(v=>v.includes(phrase))
      if(m)return console.log(m)
      await new Promise(r=>setTimeout(r,100))
    }
    throw Error('missing '+phrase+JSON.stringify((await logs()).slice(-9)))
  }
  const key=async code=>{for(const type of ['keyDown','keyUp'])await send('Input.dispatchKeyEvent',{type,code:'Key'+code,key:code.toLowerCase(),windowsVirtualKeyCode:code.charCodeAt(0)})}
  const click=async(x,y)=>{for(const type of ['mouseMoved','mousePressed','mouseReleased'])await send('Input.dispatchMouseEvent',{type,x,y,button:type==='mouseMoved'?'none':'left',buttons:type==='mousePressed'?1:0,clickCount:1})}
  await b.navigate(app.url)
  await b.wait('window.__qxqySession?.snapshot?.frame>3')
  await wait('garden/deal')
  if(!start){
   await wait('stamps=1 today='+(day===0))
   await click(916,213);await wait('garden/look false');return
  }
  const status=await b.evaluate("fetch('/daily-stamp',{method:'POST'}).then(r=>r.status)")
  assert.equal(status,409)
  for(let x=3;x>=1;x--){await key('A');await wait('key=left ok=1 target='+x)}
  await click(632,258);await wait('study/verified 7 progress=1')
  for(let x=2;x<=3;x++){await key('D');await wait('key=right ok=1 target='+x)}
  await key('E');await wait('study/award 7 earned=2')
  await wait('garden/reward 0')
  for(let i=0;i<100&&!fs.existsSync(stamp);i++)await new Promise(r=>setTimeout(r,100))
  assert.equal(fs.readFileSync(stamp,'utf8').trim(),'露珠星徽')
  const time=fs.statSync(stamp).mtimeMs
  assert.equal(await b.evaluate("fetch('/daily-stamp',{method:'POST'}).then(r=>r.status)"),204)
  assert.equal(fs.statSync(stamp).mtimeMs,time)
  console.log('PASS reward persisted, early gift refused, no repeat write')
 }finally{await b?.close();await app.close()}
}
await run(true);await run(false);await run(false,2);console.log('PASS re-open collected cosmetic',stampDir)
