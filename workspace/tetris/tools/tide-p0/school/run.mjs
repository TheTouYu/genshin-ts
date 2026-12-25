// Only a player mount. All screens, hit targets, input handling and rules run in the simulator's Lua VM.
import {assemble,workRoot} from './session.mjs'
import {via,uiVfxAssets} from './runtime-fx.mjs'
import {join,resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import {mkdirSync,writeFileSync,existsSync,readFileSync,readdirSync} from 'node:fs'
import {spawn} from 'node:child_process'
const {createWebServer}=await via('web/server.js')
export function localDay(d=new Date()){
 return Math.floor(Date.UTC(d.getFullYear(),d.getMonth(),d.getDate())/86400000)
}
const player=String.raw`<!doctype html><html lang="zh-CN"><meta charset="utf-8"><title>方块大战 · 萌芽之旅</title>
<meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no">
<style>body{background:#102934;margin:0;display:grid;place-items:center;width:100vw;height:100dvh;overflow:hidden}#frame{position:relative;overflow:hidden;width:min(100vw,177.777778dvh);height:min(56.25vw,100dvh)}#stage{display:block;outline:none;width:100%!important;height:100%!important;touch-action:none}[data-ui-vfx-status]{display:none!important}</style>
<div id="frame"><canvas id="stage" tabindex="0"></canvas></div>
<script type="module">
import {PixiPlayRenderer,createPlaySession,loadBrowserFont} from '/play-renderer.js'
const canvas=document.querySelector('canvas')
const renderer=new PixiPlayRenderer(canvas,{fontReady:loadBrowserFont()})
let highest=0
const api=async(action,args={})=>{
  const response=await fetch('/api/play',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({action,args})})
  const data=await response.json()
  if(!data.ok)throw Error(data.error)
  for(const l of data.value?.logs??[]){
    if(l.text?.startsWith('garden/reward ')&&!window.gardenGift){
      window.gardenGift=true
      fetch('/daily-stamp',{method:'POST',keepalive:true}).then(r=>{if(!r.ok)window.gardenGift=false}).catch(()=>{window.gardenGift=false})
    }
    const n=Number(l.text?.match(/^bud\/unlocked (\d+)$/)?.[1])
    if(n>highest){
      highest=n
      fetch('/progress/'+n,{method:'POST',keepalive:true}).then(r=>{if(!r.ok)highest=0}).catch(()=>{highest=0})
    }
  }
  return data.value
}
const play=createPlaySession({renderer,api,audioMuted:true,onError:err=>console.error(err)})
await renderer.ready
play.bindInput(canvas,{keysOn:window})
const running=(await api('get',{light:true}).catch(()=>null))?.running
const s=running?await play.attach():await play.start({canvasId:'pc-16-9',fps:30,muteAudio:true})
if(s?.mountError)throw Error(s.mountError)
canvas.focus()
window.__qxqyPlayRenderer=renderer
window.__qxqySession=play
</script></html>`
export async function launch({port=0,study=false,day,stampDir=join(workRoot,'practice-days'),profile=join(workRoot,study?'study-'+process.pid+'-'+Date.now()+'.txt':'unlocked.txt'),...options}={}){
 const readLevel=()=>{
   const lv=existsSync(profile)?Number(readFileSync(profile,'utf8')):1
   return Number.isInteger(lv)&&lv>0&&lv<=11?lv:1
 }
 const stamp=day===undefined?null:join(stampDir,String(day)+'.stamp')
 const stamps=stamp&&existsSync(stampDir)?readdirSync(stampDir).filter(n=>/^\d+\.stamp$/.test(n)).length:0
 const {archive,imageAssets,fp}=assemble({unlocked:readLevel(),study,day,stamps,claimed:!!stamp&&existsSync(stamp),...options})
 const workspace=join(workRoot,'run-live-'+process.pid)
 const initialPath='adventure.save.json'
 mkdirSync(workspace,{recursive:true})
 writeFileSync(join(workspace,initialPath),JSON.stringify(archive))
 const app=await createWebServer({workspace,initialPath,imageAssets,uiVfxAssets,port,host:'127.0.0.1',watchIntervalMs:0})
 const route=app.server.listeners('request')[0]
 app.server.removeListener('request',route)
 app.server.on('request',(req,res)=>{
   const lv=Number(req.url.match(/^\/progress\/(\d+)$/)?.[1])
   if(stamp&&req.url==='/daily-stamp'&&req.method==='POST'&&req.headers.origin===app.url){
     // A local cosmetic receipt. Read the authoritative Lua log of this very preview before saving.
     fetch(app.url+'/api/play',{method:'POST',headers:{'Content-Type':'application/json'},
       body:JSON.stringify({action:'get',args:{compact:true}})}).then(r=>r.json()).then(r=>{
       if(!r.value?.logs?.some(l=>l.text==='garden/reward '+day)){res.writeHead(409);res.end();return}
       mkdirSync(stampDir,{recursive:true})
       try{writeFileSync(stamp,'露珠星徽\n',{flag:'wx'})}catch(e){if(e.code!=='EEXIST')throw e}
       res.writeHead(204);res.end()
     }).catch(e=>{console.error(e.message);res.writeHead(500);res.end()})
   }else if(lv>1&&lv<=11&&req.method==='POST'&&req.headers.origin===app.url){
     if(lv>readLevel())writeFileSync(profile,String(lv))
     res.writeHead(204)
     res.end()
   }else if(req.url==='/adventure'&&req.method==='GET'){
     res.writeHead(200,{'Content-Type':'text/html; charset=utf-8','Cache-Control':'no-store'})
     res.end(player)
   }else void route(req,res)
 })
 return {...app,fp,workspace,url:app.url+'/adventure'}
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
 const layout=process.argv.find(v=>v.startsWith('--layout='))?.slice(9)
 const daily=process.argv.includes('--today')
 const garden=daily||process.argv.includes('--garden')
 const app=await launch({port:Number(process.env.ADVENTURE_PORT||0),study:garden||process.argv.includes('--study'),layout,
   day:garden?localDay():undefined,...(daily?{unlocked:7}:{})})
 console.log('方块大战 · 萌芽之旅  '+app.fp+'\n'+app.url)
 if(process.argv.includes('--open')){
   const cmd=process.platform==='win32'?'explorer.exe':process.platform==='darwin'?'open':'xdg-open'
   spawn(cmd,[app.url],{detached:true,stdio:'ignore',windowsHide:true}).unref()
 }
 let stopping=false
 async function done(){if(!stopping){stopping=true;await app.close()}}
 process.once('SIGINT',done);process.once('SIGTERM',done)
}
