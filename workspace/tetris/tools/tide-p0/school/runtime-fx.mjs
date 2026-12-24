import {writeFileSync,mkdirSync,existsSync} from 'node:fs'
import {join,dirname,resolve} from 'node:path'
import {createHash} from 'node:crypto'
import {fileURLToPath,pathToFileURL} from 'node:url'
import assert from 'node:assert/strict'
export const dir=dirname(fileURLToPath(import.meta.url))
process.env.QXQY_SIMULATOR ??= 'H:/@home/h/miliastra-beyond-simulator'
process.env.QXQY_PLAY_TIMEOUT_MS='60000'
process.env.QXQY_BROWSER ??= ['C:/Program Files/Google/Chrome/Application/chrome.exe','C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe'].find(existsSync)
export const via=f=>import(pathToFileURL(join(process.env.QXQY_SIMULATOR,f)).href)
const {createWebServer}=await via('web/server.js')
const {startTestBrowser}=await via('web/test/browser-helper.mjs')
const {UIVfxAssetStore}=await via('studio/host/ui-vfx-assets.js')
// Play the platform's built-in UI animation indices via the normal simulator service.
export const uiVfxAssets=new UIVfxAssetStore()
export const hash=data=>createHash('sha256').update(data).digest('hex')
export async function session({archive,scale=1,imageAssets,work='run',start=true}){
  const workspace=join(dir,work)
  mkdirSync(workspace,{recursive:true})
  const initialPath='probe.save.json'
  writeFileSync(join(workspace,initialPath),JSON.stringify(archive))
  const app=await createWebServer({workspace,port:0,initialPath,imageAssets,uiVfxAssets,watchIntervalMs:0})
  const handler=app.server.listeners('request')[0]
  app.server.removeListener('request',handler)
  app.server.on('request',(req,res)=>{
    if(req.url==='/fixture'){res.setHeader('content-type','text/html');res.end('<!doctype html><style>body{margin:0;overflow:hidden;background:#102934}main{position:relative;width:1600px;height:900px;overflow:hidden}#frame{display:block;width:100%!important;height:100%!important}[data-ui-vfx-status]{display:none!important}</style><body><main><canvas id="frame"></canvas></main></body>')}
    else void handler(req,res)
  })
  let browser
  const play=async(action,args={})=>{
    const response=await fetch(app.url+'/api/play',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({action,args})})
    const json=await response.json()
    if(!json.ok)throw Error(JSON.stringify(json))
    return json.value
  }
  const close=async()=>{await browser?.close(); await app.close()}
  const step=async n=>{for(let j=0;j<n;j++)await play('step',{dt:1/30,light:true})}
  const init=async()=>{
    const status=await play('start',{canvasId:'pc-16-9',clockMode:'manual',light:true})
    assert(!status.mountError,status.mountError)
  }
  const shot=async out=>{
    const meta=await browser.evaluate(`(async()=>{
      const response=await fetch('/api/play',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({action:'get',args:{view:true}})})
      const result=await response.json()
      if(!result.ok)throw Error(result.error)
      const {scene,canvasWidth,canvasHeight,frame,mountError}=result.value
      if(mountError)throw Error(mountError)
      const r=window.r
      if(!Array.isArray(result.value.effects))throw Error('Simulator returned no effects channel')
      if(result.value.clockMode!=='manual')throw Error('Capture requires a manual simulation clock')
      r.syncEffects(result.value)
      await r.applyScene(scene,canvasWidth,canvasHeight)
      await Promise.all([...r.imageTextures.values()].map(e=>e.promise))
      await document.fonts.ready
      if(r.app.renderer.resolution!==window.devicePixelRatio){
        r.__applyResolution(window.devicePixelRatio)
        r.__renderPending=true
        await r.applyScene(scene,canvasWidth,canvasHeight)
      }
      r.app.render()
      const entries=[...r.effects.entries.values()]
      const until=performance.now()+12000
      while(true){
        const pending=entries.filter(e=>!e.failed&&(!e.ready||e.video.seeking||e.video.readyState<2||e.planes.some(p=>p.style.display==='none')))
        if(!pending.length)break
        if(performance.now()>until)throw Error('UI effect frame timeout: '+pending.map(e=>e.asset.id).join(','))
        await new Promise(requestAnimationFrame)
      }
      const effects=result.value.effects.map(row=>{
        const id=String(row.id),entry=r.effects.entries.get(id)
        const error=r.effects.errors.get(id)||null
        const rendered=Boolean(!error&&entry?.ready&&!entry.failed)
        return {...row,rendered,error,status:rendered?'rendered':error?'unavailable':'inactive',
          time:rendered?entry.video.currentTime:null,
          box:rendered?entry.planes[0].getBoundingClientRect().toJSON():null,
          planes:rendered?entry.planes.map(p=>p.style.mixBlendMode):[]}
      })
      if(effects.some(e=>e.rendered))await new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve)))
      const images=[...r.imageTextures].map(([id,d])=>[id,d.image?.naturalWidth,d.image?.naturalHeight,d.error])
      const texts=scene.nodes.filter(n=>n.kind==='textbox'&&n.text&&n.visible!==false)
      const bad=texts.filter(n=>n.textLayout?.fits===false||n.textLayout?.lines?.length>n.text.split(String.fromCharCode(10)).length).map(n=>[n.name,n.text,n.textLayout])
      return {canvasWidth,canvasHeight,frame,effects,width:r.canvas.width,height:r.canvas.height,nodes:scene.nodes.length,texts:texts.length,bad,images,missing:scene.nodes.filter(n=>n.primitive==='missing').map(n=>[n.name,n.imageId]),font:r.fontFamily}
    })()`)
    assert.deepEqual(meta.missing,[])
    assert.deepEqual(meta.images.filter(e=>e[3]||!e[1]),[])
    assert.equal(meta.width,1600*scale)
    assert.equal(meta.height,900*scale)
    // Browser compositor includes both video planes alongside the Pixi surface.
    const {data:base64}=await browser.send('Page.captureScreenshot',{format:'png',fromSurface:true,captureBeyondViewport:false,optimizeForSpeed:true},browser.sessionId)
    const buf=Buffer.from(base64,'base64')
    meta.sha256=hash(buf)
    assert.equal(buf.readUInt32BE(16),meta.width)
    assert.equal(buf.readUInt32BE(20),meta.height)
    mkdirSync(dirname(resolve(out)),{recursive:true})
    writeFileSync(out,buf)
    return meta
  }
  try{
    browser=await startTestBrowser(workspace,['--disable-background-networking','--disable-extensions'])
    await browser.send('Emulation.setDeviceMetricsOverride',{width:1600,height:900,deviceScaleFactor:scale,mobile:false},browser.sessionId)
    await browser.navigate(app.url+'/fixture')
    await browser.wait('Boolean(document.querySelector("#frame"))')
    await browser.evaluate(`(async()=>{const {PixiPlayRenderer,loadBrowserFont}=await import('/play-renderer.js');window.r=new PixiPlayRenderer(document.querySelector('#frame'),{fontReady:loadBrowserFont()});await window.r.ready;return true})()`)
    if(start)await init()
    return {play,step,shot,close,browser,workspace,app,init}
  }catch(err){await close();throw err}
}
