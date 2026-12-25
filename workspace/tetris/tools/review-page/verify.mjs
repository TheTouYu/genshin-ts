// Local CDP acceptance for the packaged page only. All exports go to a fresh directory.
import {resolve,join} from 'node:path'
import {pathToFileURL} from 'node:url'
import {mkdtempSync,mkdirSync,readFileSync,writeFileSync,readdirSync,existsSync} from 'node:fs'
import {tmpdir} from 'node:os'
import assert from 'node:assert/strict'
import {setTimeout as pause} from 'node:timers/promises'
import {createHash} from 'node:crypto'
import {resolveSimRoot,simUrl} from '../../../../frameworks/qxqy-ui/tooling/paths.mjs'
import {parseBrief} from '../../../../frameworks/qxqy-ui/tooling/game-brief.mjs'
import {customTask} from './brief.mjs'

if(!process.argv[3])throw Error('node tools/review-page/verify.mjs <showcase.html> <new evidence directory>')
const file=resolve(process.argv[2]),dest=resolve(process.argv[3])
const sim=resolveSimRoot(process.env.QXQY_SIMULATOR).root
const {startTestBrowser}=await import(simUrl(sim,'web/test/browser-helper.mjs'))
process.env.QXQY_BROWSER||=['C:/Program Files/Google/Chrome/Application/chrome.exe',
  'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe','/usr/bin/chromium','/usr/bin/google-chrome'].find(existsSync)
mkdirSync(dest)
const b=await startTestBrowser(mkdtempSync(join(tmpdir(),'qxqy-review-page-')),['--disable-gpu','--disable-background-networking','--disable-extensions'])
const cdp=(method,params)=>b.send(method,params,b.sessionId)
const state=expr=>b.evaluate(expr)
const checks=[]
async function resize(width,height){
  await cdp('Emulation.setDeviceMetricsOverride',{width,height,deviceScaleFactor:1,mobile:false})
  await b.wait('window.innerWidth==='+width)
}
async function point(x,y){
  for(const type of ['mouseMoved','mousePressed','mouseReleased'])
    await cdp('Input.dispatchMouseEvent',{type,x,y,button:'left',clickCount:1})
}
async function press(sel){
  const q=JSON.stringify(sel)
  const r=await state('(()=>{const el=document.querySelector('+q+');el.scrollIntoView({block:"nearest"});const p=el.getBoundingClientRect();const x=p.x+p.width/2,y=p.y+p.height/2;return {x,y,hit:el.contains(document.elementFromPoint(x,y))}})()')
  assert(r.hit,'hit '+sel)
  await point(r.x,r.y)
}
async function capture(name){
  await state('Promise.allSettled(document.getAnimations().filter(a=>a.effect.getComputedTiming().iterations!==Infinity).map(a=>a.finished)).then(()=>true)')
  const metrics=await state('({width:document.documentElement.clientWidth,scroll:document.documentElement.scrollWidth,height:innerHeight})')
  assert.equal(metrics.width,metrics.scroll,'horizontal overflow '+name)
  checks.push({name,...metrics})
  const {data}=await cdp('Page.captureScreenshot',{format:'png',fromSurface:true})
  writeFileSync(join(dest,name+'.png'),Buffer.from(data,'base64'))
}
async function until(fn,condition,label){
  const stop=Date.now()+14000
  let last
  do{
    try{last=await fn();if(condition(last))return last}catch(error){last=error.message}
    await pause(70)
  }while(Date.now()<stop)
  throw Error(label+': '+JSON.stringify(last)?.slice(-450))
}
async function inspectFrame(){
  const child=(await cdp('Page.getFrameTree')).frameTree.childFrames?.[0]?.frame
  const options={returnByValue:true,
    expression:'({fp:document.querySelector("meta[name=lua-fp]")?.content,info:{...document.querySelector("#game")?.dataset},ok:document.querySelector("#alert")?.hidden,error:document.querySelector("#alert")?.textContent,targets:Object.fromEntries(Array.from(document.querySelectorAll("button[data-op]"),b=>[b.dataset.op,b.dataset.center]))})'}
  if(child){
    const {executionContextId}=await cdp('Page.createIsolatedWorld',{frameId:child.id,worldName:'game-status-check'})
    return (await cdp('Runtime.evaluate',{...options,contextId:executionContextId})).result.value
  }
  // Site isolation can give the sandboxed preview its own CDP target.
  const targets=(await b.send('Target.getTargets')).targetInfos.filter(t=>t.type==='iframe'&&t.url==='about:srcdoc')
  if(targets.length!==1)return null
  const {sessionId}=await b.send('Target.attachToTarget',{targetId:targets[0].targetId,flatten:true})
  try{return (await b.send('Runtime.evaluate',options,sessionId)).result.value}
  finally{await b.send('Target.detachFromTarget',{sessionId})}
}
async function frame(fp,steps=0){
  return until(inspectFrame,r=>r?.fp===fp&&r.ok&&r.info.phase==='play'&&Number(r.info.steps)===steps,'frame '+fp)
}
async function move(op){
  const scene=await inspectFrame()
  const target=scene.targets[op]
  assert(target,op+' missing')
  const [x,y]=target.split(',').map(Number)
  const r=await state('document.querySelector("#game").getBoundingClientRect().toJSON()')
  await point(r.x+r.width*x/1600,r.y+r.height*y/900)
}
async function record(fp){
  const logState=s=>b.wait('document.querySelector("#logOpen").dataset.state==='+JSON.stringify(s))
  await logState('off')
  await press('#logOpen')
  await capture('enroll')
  await press('#logStart')
  await logState('playing')
  await frame(fp)
  await move('hint')
  await until(inspectFrame,r=>Number(r?.info.hint)>0,'request hint')
  await move('tile1')
  await frame(fp,1)
  await move('undo')
  await frame(fp)
  for(let n=1;n<=7;n++){
    await move('tile1')
    if(n<7)await frame(fp,n)
  }
  await until(inspectFrame,r=>r?.info.outcome==='loss','expected loss')
  await logState('loss')
  await press('#logOpen')
  const readout=await state('document.querySelector("#logNumbers").textContent')
  assert(readout.includes('落子 8 次')&&readout.includes('撤回 1 次')&&readout.includes('主动提示 1 次'),readout)
  await press('#logNote')
  await cdp('Input.insertText',{text:'自动验收样本。连续点同一格，让步数耗尽。'})
  await capture('feedback')
  const loss=await download('#logDownload','observation-'+fp+'-L1.zip')
  await state('document.getElementById("logLevel").value="3"')
  await press('#logStart')
  await logState('playing')
  assert.equal((await frame(fp)).info.level,'3')
  await move('hint')
  const s=await until(inspectFrame,r=>Number(r?.info.hint)>0,'level 3 hint')
  await move('tile'+s.info.hint)
  await frame(fp,1)
  await press('#logOpen')
  await press('#logStop')
  await logState('stopped')
  assert.equal(await state('document.getElementById("logNote").value'),'')
  const stopped=await download('#logDownload','observation-'+fp+'-L3.zip')
  await press('#logBook [data-close]')
  return {loss,stopped}
}
async function assess(){
  await press('nav a[href="#compare"]')
  await b.wait('!document.querySelector("#compare").hidden&&document.getElementById("toTask").disabled')
  const loaded=()=>b.wait('["viewLeft","viewRight"].every(k=>{const im=document.getElementById(k);return im.complete&&im.naturalWidth>=1200})')
  for(let game=1;game<=2;game++){
    await press('#whichGame button:nth-child('+game+')')
    for(let i=1;i<=7;i++){
      await press('#dimensions button:nth-child('+i+')')
      await loaded()
      assert((await state('document.getElementById("sourceLeft").textContent')).includes('917fab84'))
      assert((await state('document.getElementById("sourceRight").textContent')).includes(game===1?'496f4387':'15714024'))
      const count=i===2?2:i===3?3:0
      assert.equal(await state('document.getElementById("stages").children.length'),count)
      for(let j=1;j<=count;j++){
        await press('#stages button:nth-child('+j+')')
        await loaded()
      }
      if(game===1&&i===1)await capture('compare')
      if(game===2&&i===3){
        await capture('reaction')
        await press('#bigLeft')
        await b.wait('document.getElementById("photo").open')
        await press('#photo [data-close]')
        await press('#verdicts [data-verdict="gap"]')
        await press('#why')
        await cdp('Input.insertText',{text:'自动测试，非真人意见。保留三帧的先后关系。'})
      }
      if(game===1&&i===5)await press('#verdicts [data-verdict="retest"]')
    }
  }
  await press('#dimensions button:nth-child(3)')
  assert((await state('document.getElementById("why").value')).startsWith('自动测试'))
  assert.equal(await state('document.getElementById("judged").textContent'),'两款共填 2 / 14 项')
  await download('#toTask','next-round.zip')
  await resize(390,844)
  await state('window.scrollTo(0,0)')
  await capture('compare-mobile')
  await resize(1536,960)
  await state('window.scrollTo(0,0)')
}
async function enter(text){
  const s=JSON.stringify(text)
  await state('(()=>{const f=document.getElementById("sentence");f.focus();f.select()})()')
  await cdp('Input.insertText',{text})
  await b.wait('document.getElementById("sentence").value==='+s)
  await press('#go')
}
async function download(sel,suffix){
  await press(sel)
  return until(async()=>readdirSync(dest).find(p=>p.endsWith(suffix)&&readFileSync(join(dest,p)).length>0),
    x=>!!x,'download '+suffix)
}
try{
  await resize(1536,960)
  await b.navigate(pathToFileURL(file).href)
  await b.wait('document.querySelector("#game")?.dataset.fingerprint==="496f4387"')
  await frame('496f4387')
  await capture('workbench')
  const r=await state('document.querySelector("#game").getBoundingClientRect().toJSON()')
  await point(r.x+r.width*728/1600,r.y+r.height*522/900)
  await frame('496f4387',1)
  const samples=JSON.parse(readFileSync(new URL('../../docs/review-3.0/batches.json',import.meta.url))).samples
  for(const [i,s] of samples.entries()){
    await press('#presets button:nth-child('+(i+1)+')')
    await frame(s.fp)
    assert.equal(await state('document.getElementById("name").textContent'),s.title)
  }
  await press('#expand')
  await b.wait('document.body.classList.contains("theater")')
  await press('#expand')
  await b.send('Browser.setDownloadBehavior',{behavior:'allow',downloadPath:dest})
  const before=await state('document.getElementById("game").dataset.fingerprint')
  const idea='做一款《风筝邮局》，两位玩家一位收线一位借风，穿过雨幕把信送到亮灯的窗口。'
  await enter(idea)
  await b.wait('!document.getElementById("error").hidden&&document.getElementById("html").disabled&&document.getElementById("zip").disabled')
  assert.match(await state('document.getElementById("variant").textContent'),/^上次预览/)
  assert.equal(await state('document.getElementById("game").dataset.fingerprint'),before)
  const task=await download('#custom','定制游戏制作任务.md')
  const guide=readFileSync(new URL('../../../../frameworks/qxqy-ui/templates/one-line.md',import.meta.url),'utf8')
  assert.equal(readFileSync(join(dest,task),'utf8'),customTask(idea,guide))
  await b.wait('!document.getElementById("handoff").hidden')
  await capture('handoff')
  const custom='做一款《星幕来信》，在森林接通光路，支持合作和对决。'
  await enter(custom)
  await b.wait('document.getElementById("name").textContent==="星幕来信"&&document.getElementById("handoff").hidden&&document.getElementById("error").hidden')
  assert.doesNotMatch(await state('document.getElementById("variant").textContent'),/上次预览/)
  const fp=await state('document.getElementById("game").dataset.fingerprint')
  await frame(fp)
  const html=await download('#html','.html')
  const zip=await download('#zip',fp+'.zip')
  const title=parseBrief(custom).title
  assert(readFileSync(join(dest,html),'utf8').includes('<title>'+title+'</title>'))
  const observations=await record(fp)
  await press('nav a[href="#review"]')
  await b.wait('!document.querySelector("#review").hidden')
  for(const seed of [0,1]){
    await press('[data-seed="'+seed+'"]')
    for(const key of ['wait','W','Q','D']){
      await press('[data-key="'+key+'"]')
      const safe=key===(seed===0?'Q':'D')
      assert.equal(await state('document.getElementById("caseState").textContent'),
        (safe?'存活':'失败')+'　'+(seed?(safe?330:0):1000)+' 血')
      const details=await state('document.getElementById("afterMove").textContent')
      if(seed===1&&(key==='D'||key==='W'))assert(details.includes('5 → 6')&&details.includes(key==='D'?'5 行':'0 行'))
      if(safe)assert((await state('document.getElementById("caseAfter").textContent')).includes(seed?'724':'650'))
      assert.equal(await state('document.getElementById("spaceReadout").children.length'),10)
    }
  }
  await capture('case')
  await press('#read')
  await b.wait('document.getElementById("reader").open')
  assert.equal(await state('document.querySelectorAll("#chapter option").length'),6)
  assert(await state('document.querySelectorAll("#article table").length')>=3)
  await capture('reader')
  await press('#reader [data-close]')
  await download('#notes','review-3.0.zip')
  await download('#brief','一句话制作任务.md')
  await assess()
  await press('nav a[href="#proof"]')
  await b.wait('document.querySelector("#shot").naturalWidth>0')
  for(let n=1;n<=2;n++){
    await press('#gallerytabs button:nth-child('+n+')')
    for(let i=1;i<=7;i++){
      await press('#frameTabs button:nth-child('+i+')')
      await b.wait('document.querySelector("#shot").complete&&document.querySelector("#shot").naturalWidth>=1200')
    }
  }
  await press('#largeShot')
  await b.wait('document.querySelector("#photo").open')
  await press('#photo [data-close]')
  await capture('proof')
  await resize(390,844)
  await capture('proof-mobile')
  await press('nav a[href="#make"]')
  await b.wait('!document.querySelector("#make").hidden')
  await capture('mobile')
  await press('#expand')
  assert.equal((await frame(fp,1)).info.level,'3')
  await capture('mobile-expanded')
  await press('#expand')
  await resize(1024,768)
  await state('window.scrollTo(0,0)')
  await capture('tablet')
  await resize(1366,768)
  await capture('laptop')
  await b.navigate(pathToFileURL(join(dest,html)).href)
  await b.wait('document.querySelector("#game")?.dataset.phase==="play"')
  await b.key('h','KeyH')
  await b.wait('Number(document.querySelector("#game").dataset.hint)>0')
  await capture('export')
  writeFileSync(join(dest,'acceptance.json'),JSON.stringify({custom,fp,html,zip,idea,task,observations,checks,
    source:createHash('sha256').update(readFileSync(file)).digest('hex')},null,2)+'\n')
  console.log('PASS',checks.length,'frames',fp,html,zip)
}catch(err){
  try{await capture('stopped')}catch{}
  throw err
}finally{
  await b.close()
}
