import {session,dir as webDir,via,hash} from './runtime-fx.mjs'
import {writeFileSync,readFileSync,mkdirSync,readdirSync,existsSync} from 'node:fs'
import {join,dirname,relative,resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
const {buildStudio}=await import('../../../qxqy/build.mjs')
const {ImageAssetStore}=await via('studio/host/image-assets.js')
const {isRemoteImage}=await via('studio/assets/catalog.js')
const {keyEventName}=await via('studio/play/key-bindings.js')
export const here=dirname(fileURLToPath(import.meta.url))
export const workRoot=resolve(here,'../../../.scratch/mega-cook-1224/bud')
class LocalAssets extends ImageAssetStore {
 entries = new Map()
 constructor(root,extra){
   super()
   const map=new Map()
   if(existsSync(root))for(const f of readdirSync(root))if(/^\d+\.png$/i.test(f))map.set(+f.split('.')[0],join(root,f))
   for(const [id,file] of Object.entries(extra||{})) map.set(+id,file)
   for(const [id,name] of map){
     assert(isRemoteImage(id),'not a simulator sprite slot '+id)
     const data=readFileSync(name)
     assert(data.length>30&&data.toString('ascii',1,4)==='PNG','Bad PNG: '+name)
     this.entries.set(id,{data,etag:'"'+hash(data)+'"',width:data.readUInt32BE(16),height:data.readUInt32BE(20),name})
   }
 }
 get(id,opts){return this.entries.has(id)?Promise.resolve(this.entries.get(id)):super.get(id,opts)}
 metadata(id,opts){return this.entries.has(id)?Promise.resolve({meta:null,raw:null}):super.metadata(id,opts)}
}
export function assemble({main='main.lua',modules=['ui','view','rules','skills','menu','marks','actions','chapter'],unlocked=1,extra={},assets=resolve(workRoot,'../play/assets'),verbose=false,study=false,layout,day,claimed=false,stamps=0}={}){
 if(day!==undefined){
   assert(study&&layout===undefined&&Number.isSafeInteger(day)&&day>=0&&day<100000&&unlocked<=7)
   assert(Number.isSafeInteger(stamps)&&stamps>=0)
   modules=[...modules,'garden','garden-bank']
 }
 if(study)modules=[...modules,'lesson','director']
 if(layout!==undefined){
   assert(study&&/^[.*w]{10}$/.test(layout),'--layout requires --study and ten cells . * w')
   execFileSync('lua53',[join(here,'layout-check.lua'),layout],{cwd:resolve(here,'../../..'),windowsHide:true})
   modules=[...modules,'layout']
   unlocked=2
 }
 const read=f=>{
   const p=resolve(here,f)
   execFileSync('luac5.3',['-p',p],{windowsHide:true})
   return readFileSync(p,'utf8').replace(/^\uFEFF/,'')
 }
 const original=console.log
 let studio
 try{
   if(!verbose) console.log=()=>{}
   ;({studio}=buildStudio())
 }finally{console.log=original}
 for(const name of modules){
   const file=name==='lesson'?'../../../../../frameworks/qxqy-ui/lua/qxqy_ui/lesson.lua':(name==='rules'||name==='skills'?'../':'')+name+'.lua'
   studio.patch({op:'addScript',expectedRevision:studio.get().version,path:'lua/tetris/ad_'+name+'.lua',name:'ad_'+name,source:read(file)})
 }
 const archive=studio.archiveData()
 const scripts=archive.assets.scripts
 // Isolated adventure hooks. Keep live production art, field, animation, hit targets and element renderer.
 const q=scripts.find(a=>a.path==='lua/tetris/view_quick.lua')
 assert(q?.source.includes("keycap('skill',sx,sy+r+29)"))
 q.source=q.source.replace("local label=pc and C.keys[k]","local label=pc and (k=='skill' and 'Q' or k=='talent' and 'E' or C.keys[k])")
 .replace("portrait('pilot',id,solo and 67 or 65,64,39,82,own,a.myGroup)","if not q.adv then portrait('pilot',id,solo and 67 or 65,64,39,82,own,a.myGroup) end")
 .replace("T.emblem=function(k,x,y,r) sprite(k..'emblem','emblem',x,y,(r-4)/60) end",`T.emblem=function(k,x,y,r)
        if q.icon then q.icon(rect,text,k,x,y,r)
        else sprite(k..'emblem','emblem',x,y,(r-4)/60) end
      end`)
 .replace("if q.reactionHint then","if q.adv then q.adv(T,rect,pill,text,hit,keycap,portrait,out,button,halo) elseif q.reactionHint then")
 // The same primitive can change from a tilted petal to a level beam on a hero switch.
 // Fresh controls already start level. On reused ones the zero needs an explicit write.
 const element=scripts.find(a=>a.path==='lua/tetris/view_element.lua')
 assert(element.source.includes('T.panel(k,x,y,270,80,18)'))
 element.source=element.source.replace('T.panel(k,x,y,270,80,18)','T.panel(k,x,y+13,270,106,18)')
 const renderer=scripts.find(a=>a.path==='lua/tetris/render.lua')
 const refresh='applied.__rot = n.rot\n      if P.setRotation then P.setRotation(ctl, n.rot) end'
 assert(renderer.source.includes(refresh))
 renderer.source=renderer.source.replace(refresh,`local was=applied.__rot
      applied.__rot = n.rot
      if n.rot==0 and was and was~=0 then P.call(ctl,'SetLocalRotation',0,0,0)
      elseif P.setRotation then P.setRotation(ctl, n.rot) end`)
 // Fast path restricted to the in-memory preview. Keep the stock draw order and touch bindings.
 renderer.source=renderer.source
 .replace("local key = 'size:' .. w .. 'x' .. h\n      if applied.__size ~= key then\n        applied.__size = key","if applied._w~=w or applied._h~=h then\n        applied._w,applied._h=w,h")
 .replace("local key = x .. ',' .. y\n      if applied.__pos ~= key then\n        applied.__pos = key","if applied._x~=x or applied._y~=y then\n        applied._x,applied._y=x,y")
 .replace("local arr = sorted(list)\n    -- 同一屏",`local arr=list
    if list.motion then
      local edits={}
      for i=1,#list do
        local n=list[i]
        local ent=prev[n.key]
        if not ent or n.sheet then
          edits[#edits+1]=n
        elseif n~=ent.node then
          if applyFields(ent.ctl,n,ent.applied) then stats.updated=stats.updated+1 end
          ent.node=n
        end
      end
      arr=sorted(edits)
    else arr=sorted(list) end
    -- 同一屏`)
 .replace('for i=1,#arr do keep[arr[i].key or arr[i].name]=true end','for i=1,#list do keep[list[i].key or list[i].name]=true end')
 assert(renderer.source.includes("arr=sorted(edits)") && renderer.source.includes("keep[list[i]"))
 q.source=q.source.replace("local function gem(k,x,y,d,col,rich)",`local gemCache=q.adv and o.adGems
    local function gem(k,x,y,d,col,rich)
      local a=gemCache and gemCache[k]
      if a and a.x==x and a.y==y and a.d==d and a.col==col and a.rich==rich then
        for j=1,#a do a[j].seq=nil;out[#out+1]=a[j] end
        return
      end
      local start=#out+1`)
 .replace("if rich then T.star(k..'glint',x-d*.305,y-d*.31,d*.3,white) end",`if rich then T.star(k..'glint',x-d*.305,y-d*.31,d*.3,white) end
      if gemCache then
        local batch={x=x,y=y,d=d,col=col,rich=rich}
        for j=start,#out do batch[#batch+1]=out[j] end
        gemCache[k]=batch
      end`)
 const mounted=scripts.find(a=>a.path==='lua/main.lua')
 assert(mounted&&mounted.controlId==='n1')
 assert(Number.isInteger(unlocked)&&unlocked>=1&&unlocked<=11)
 mounted.source=read(main).replace('local firstLevel=1','local firstLevel='+unlocked)
 if(study){
   mounted.source=mounted.source.replace('local study=false','local study=true')
   assert(mounted.source.includes('local study=true'))
   if(layout!==undefined)mounted.source="require('lua/tetris/ad_layout')(require('lua/tetris/ad_chapter'),'"+layout+"')\n"+mounted.source
   if(day!==undefined)mounted.source="require('lua/tetris/ad_garden')(require('lua/tetris/ad_chapter'),require('lua/tetris/ad_garden-bank'),"+day+","+Boolean(claimed)+","+stamps+")\n"+mounted.source
 }
 const root=archive.assets.server.root.children.find(a=>a.id==='n1')
 root.children=[]
 archive.assets.server.selectedId='n1'
 const imageAssets=new LocalAssets(assets,extra)
 return {archive,imageAssets,fp:hash(JSON.stringify([scripts.map(s=>[s.path,s.source]),[...imageAssets.entries].map(([id,e])=>[id,e.etag])])).slice(0,12)}
}
function keyName(key,phase){
 if(key.startsWith('Keyboard'))return key.replace(/(Down|Up)$/,'')+phase
 const code=/^[a-z]$/i.test(key)?'Key'+key.toUpperCase():/^\d$/.test(key)?'Digit'+key:key===' '?'Space':key
 const k=keyEventName({code},phase)
 assert(k,'invalid keyboard code '+key)
 return k
}
const flat=tree=>tree.flatMap(n=>[n,...flat(n.children||[])])
export async function open({scale=1,work='run-tmp',...opts}={}){
 const {archive,imageAssets,fp}=assemble(opts)
 const sess=await session({archive,imageAssets,scale,work:relative(webDir,resolve(workRoot,work))})
 const {play,step}=sess
 const get=(args={})=>play('get',args)
 const find=async name=>flat((await get({inspect:true})).tree||[]).find(n=>n.name===name&&n.box)
 const point=async (x,y)=>{
  if(typeof x==='string'){
   const o=await find(x)
   assert(o,'missing control '+x)
   const b=o.box
   return {x:b.left+b.width/2,y:b.bottom+b.height/2}
  }
  assert(Number.isFinite(x)&&Number.isFinite(y),'coordinates must be x,y')
  return {x,y:900-y}
 }
 let held=null
 const send=(type,p)=>play('pointer',{type,...p,light:true})
 const down=async(x,y)=>{held=await point(x,y);await send('move',held);await send('down',held)}
 const up=async(x,y)=>{await send('up',x==null?held:await point(x,y));held=null}
 const click=async(x,y)=>{await down(x,y);await step(1);await up();await step(2)}
 const keyDown=k=>play('key',{key:keyName(k,'Down'),light:true})
 const keyUp=k=>play('key',{key:keyName(k,'Up'),light:true})
 const press=async(k,n=2)=>{await keyDown(k);await step(n);await keyUp(k);await step(1)}
 const shot=async p=>{const info=await sess.shot(p);return {...info,fp}}
 return {...sess,fp,find,get,click,down,up,keyDown,keyUp,press,shot}
}
