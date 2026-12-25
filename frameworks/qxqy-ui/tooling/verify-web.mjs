// @status: active (2026-12-25; exercise the exported file and online tabs via real input)
import assert from 'node:assert/strict'
import {spawn} from 'node:child_process'
import {once} from 'node:events'
import {createInterface} from 'node:readline'
import {join,resolve} from 'node:path'
import {pathToFileURL} from 'node:url'
import {mkdirSync,writeFileSync,existsSync,mkdtempSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {resolveSimRoot,simUrl,isMain} from './paths.mjs'
import {moduleFingerprint} from './buildtag.mjs'

export async function verifyWeb(project,out) {
  const root=resolve(project), dest=resolve(out), sim=resolveSimRoot(process.env.QXQY_SIMULATOR).root
  const {fp}=moduleFingerprint(root)
  const {startTestBrowser}=await import(simUrl(sim,'web/test/browser-helper.mjs'))
  if(!process.env.QXQY_BROWSER){
    const browser=['C:/Program Files/Google/Chrome/Application/chrome.exe',
      'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',
      '/usr/bin/chromium','/usr/bin/google-chrome'].find(existsSync)
    if(!browser)throw Error('Set QXQY_BROWSER to a local Chrome or Edge executable')
    process.env.QXQY_BROWSER=browser
  }
  const clients=[],record={fp,states:[],images:[],navigation:[]}
  mkdirSync(dest,{recursive:true})
  async function open(name){
    const profile=mkdtempSync(join(tmpdir(),'qxqy-lantern-'+name+'-'))
    // Separate, disposable browser profiles. Avoid running three software GL
    // compositors for an entirely 2D scene on a Windows machine without a GPU.
    const b=await startTestBrowser(profile,['--disable-gpu','--disable-background-networking','--disable-extensions',
      '--disable-renderer-backgrounding','--disable-background-timer-throttling'])
    clients.push(b)
    const cdp=(method,params)=>b.send(method,params,b.sessionId)
    const resize=(width,height)=>cdp('Emulation.setDeviceMetricsOverride',{width,height,deviceScaleFactor:1,mobile:false})
    await resize(1600,900)
    const state=()=>b.evaluate('({...document.querySelector("#game").dataset})')
    async function wait(conditions){
      try{
        const all=Object.entries(conditions).map(([k,v])=>'d.'+k+'==='+JSON.stringify(String(v)))
        await b.wait('(()=>{const d=document.getElementById("game").dataset;return '+all.join('&&')+'})()')
      }catch(err){throw Error(name+' waiting for '+JSON.stringify(conditions)+' saw '+JSON.stringify(await state())+' '+err.message)}
      assert(await b.evaluate('document.getElementById("alert").hidden'))
      record.states.push({name,...await state()})
    }
    async function click(x,y){
      for(const type of ['mouseMoved','mousePressed','mouseReleased'])
        await cdp('Input.dispatchMouseEvent',{type,x,y,button:'left',clickCount:1})
    }
    async function press(op){
      const key=JSON.stringify(op)
      const coords=await b.evaluate('Array.from(document.querySelectorAll("button")).find(b=>b.dataset.op==='+key+')?.dataset.center')
      assert(coords,'missing target '+op)
      await click(...coords.split(',').map(Number))
      assert.equal((await state()).click,op+'/'+op)
    }
    async function shot(label){
      const file=name+'-'+label+'.png'
      const {data}=await cdp('Page.captureScreenshot',{format:'png',fromSurface:true})
      writeFileSync(join(dest,file),Buffer.from(data,'base64'))
      record.images.push(file)
    }
    async function visit(url) {
      const start=Date.now(),entry={name,where:url.startsWith('file:')?'offline':'loopback'}
      record.navigation.push(entry)
      const response=await b.navigate(url)
      if(response?.errorText)throw Error(name+' navigation '+response.errorText)
      await b.wait('document.readyState==="complete"&&!!document.querySelector("#game")?.dataset.phase')
      assert.equal(await b.evaluate('document.querySelector("meta[name=lua-fp]").content'),fp)
      assert(await b.evaluate('document.getElementById("alert").hidden'))
      entry.loadMs=Date.now()-start
    }
    async function step(){
      const {steps}=await state()
      await press('hint')
      await b.wait('Number(document.querySelector("#game").dataset.hint)>0')
      const {hint}=await state(),i=Number(hint)-1
      await press('tile'+hint)
      await wait({steps:Number(steps)+1})
      return i+1
    }
    return {b,wait,visit,state,click,press,shot,step,resize}
  }
  let server,exit,errors=''
  try{
    const a=await open('P1')
    await a.visit(pathToFileURL(join(root,'index.html')).href)
    await a.wait({phase:'play',mode:'solo',steps:0})
    await a.shot('offline')
    await a.step()
    await a.press('undo')
    await a.wait({steps:0})
    await a.b.send('Input.dispatchKeyEvent',{type:'keyDown',key:'h',code:'KeyH'},a.b.sessionId)
    await a.b.wait('Number(document.querySelector("#game").dataset.hint)>0')
    await a.resize(720,1280)
    // Keep one explicit coordinate probe for the rotated portrait transform.
    await a.click((1-69/900)*720,1388/1600*1280)
    await a.wait({dialog:'menu'})
    assert.equal(await a.b.evaluate('!!document.querySelector("[data-op=host]")'),false)
    await a.shot('portrait')
    await a.resize(1600,900)
    await a.press('level1')
    await a.wait({level:1,dialog:'',assisted:false})
    const solution=[]
    while((await a.state()).phase==='play'&&solution.length<8)solution.push(await a.step())
    await a.wait({phase:'end',medal:1,assisted:true,outcome:'win'})
    await a.press('again')
    await a.wait({steps:0,assisted:false})
    for(let i=0;i<solution.length;i++){
      await a.press('tile'+solution[i])
      await a.wait({steps:i+1})
    }
    await a.wait({phase:'end',medal:3,assisted:false,outcome:'win'})
    await a.shot('three-stars')
    await a.visit(pathToFileURL(join(root,'index.html')).href+'?reload=1')
    await a.wait({phase:'play',steps:0,medal:3})
    await a.press('hint');await a.wait({audio:'mark',assisted:true})
    await a.press('menu');await a.wait({dialog:'menu'})
    await a.press('sound');await a.wait({sound:false})
    const heard=(await a.state()).sounds
    assert(Number(heard)>0)
    await a.press('close');await a.wait({dialog:''})
    await a.press('hint')
    await a.b.wait('Number(document.querySelector("#game").dataset.hint)>0')
    assert.equal((await a.state()).sounds,heard,'muted cue')
    await a.press('menu');await a.wait({dialog:'menu'})
    await a.press('sound');await a.wait({sound:true,audio:'lit'})
    await a.press('level3');await a.wait({level:3})
    await a.shot('linked')
    server=spawn(process.execPath,[join(root,'room.cjs')],{windowsHide:true,stdio:['ignore','pipe','pipe']})
    exit=once(server,'exit')
    server.stderr.on('data',v=>errors+=v)
    const [url]=await Promise.race([once(createInterface({input:server.stdout}),'line'),
      exit.then(()=>{throw Error('room failed '+errors.slice(-700))}),
      new Promise((_,reject)=>{setTimeout(()=>reject(Error('Room startup timeout')),15000).unref()})])
    assert.match(url,/^http:\/\/127\.0\.0\.1:\d+\/$/)
    // Bring up the two blank profiles before starting any live room clock.
    const b=await open('P2')
    const c=await open('P3')
    await a.visit(url)
    await a.press('menu');await a.wait({dialog:'menu'})
    await a.press('host');await a.wait({phase:'lobby',seat:1,rev:1})
    const invite=await a.b.evaluate('location.href')
    assert.match(invite,/\?room=[0-9a-f]{8}$/)
    await b.visit(invite)
    await b.wait({phase:'lobby',seat:2,rev:2})
    await a.wait({rev:2})
    await a.press('coop');await b.wait({rev:3})
    await b.press('coop');await a.wait({rev:4})
    await a.shot('vote')
    await a.press('start')
    await b.wait({phase:'play',mode:'coop',turn:1,rev:5})
    await a.wait({phase:'play',mode:'coop',turn:1,rev:5})
    assert(!await b.b.evaluate('document.querySelector("[data-op=tile1]")!==null'))
    await b.shot('waiting')
    assert(await b.b.evaluate('!!document.querySelector("[data-op=mark1]")'))
    await b.press('mark1')
    await a.wait({turn:1,steps:0,rev:6})
    await b.wait({turn:1,steps:0,rev:6})
    assert(!await b.b.evaluate('!!document.querySelector("[data-op=mark1]")'))
    await a.shot('suggestion')
    for(let i=1;i<=7;i++){
      const [who,other]=i%2?[a,b]:[b,a]
      await who.step()
      await other.wait({steps:i,rev:6+i})
      if((await who.state()).phase==='end')break
      await other.wait({turn:i%2+1})
    }
    await a.wait({phase:'end'});await b.wait({phase:'end'})
    await b.shot('won')
    await a.press('next')
    await b.wait({phase:'lobby',level:2})
    await a.wait({phase:'lobby',level:2})
    let rev=Number((await a.state()).rev)
    await a.press('race');await b.wait({rev:++rev})
    assert.equal(JSON.parse((await b.state()).wire).at(-1)[4],'race')
    await b.press('race');await a.wait({rev:++rev})
    assert.equal(JSON.parse((await a.state()).wire).at(-1)[4],'race')
    await a.press('start')
    await b.wait({phase:'play',mode:'race',turn:1,rev:++rev})
    await c.visit(invite)
    await c.wait({phase:'play',mode:'race',seat:3,rev:++rev})
    assert(!await c.b.evaluate('!!document.querySelector("[data-op^=tile],[data-op^=mark]")'))
    await c.shot('late')
    await a.wait({rev})
    await a.press('tile2')
    await b.wait({turn:2,rev:++rev})
    await b.press('tile2')
    await a.wait({turn:1,rev:++rev})
    await a.press('leave');await a.wait({phase:'play',mode:'solo'})
    await b.wait({phase:'end',host:2,rev:++rev})
    await b.shot('incomplete')
    assert(!await b.b.evaluate('!!document.querySelector("[data-op=next]")'))
    await b.press('again')
    await c.wait({phase:'lobby',host:2,rev:++rev})
    await c.press('leave');await c.wait({mode:'solo'})
    await b.wait({phase:'lobby',host:2,rev:++rev})
    await b.press('leave');await b.wait({phase:'play',mode:'solo'})
    assert.equal(errors,'')
    writeFileSync(join(dest,'web.json'),JSON.stringify(record,null,2)+'\n')
    console.log('PASS browser',fp,record.states.length,'states; offline, portrait, three clients, mark, coop, race, late watch, incomplete, migration')
    return record
  }catch(err){
    const observed=await Promise.all(clients.map(async(b,i)=>{
      try{
        const shot=await b.send('Page.captureScreenshot',{format:'png',fromSurface:true},b.sessionId)
        writeFileSync(join(dest,'P'+(i+1)+'-stop.png'),Buffer.from(shot.data,'base64'))
        return await b.evaluate('({...document.querySelector("#game").dataset})')
      }catch{return null}
    }))
    writeFileSync(join(dest,'failure.json'),JSON.stringify({observed,record,errors,error:err.message},null,2)+'\n')
    throw err
  }finally{
    await Promise.all(clients.map(b=>b.close()))
    if(server){if(server.exitCode===null&&server.signalCode===null)server.kill();await exit}
  }
}
if(isMain(import.meta.url)){
  const [project,out]=process.argv.slice(2)
  if(!project||!out)throw Error('node verify-web.mjs <project> <evidence dir>')
  await verifyWeb(project,out)
}
