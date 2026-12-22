#!/usr/bin/env node
// node qxqy/companion-reel.mjs .scratch/reel [--scene=vote|solo|multi] [--frames=90]
// For a full painting add --wallpaper=nahida|keqing|columbina|ganyu. This also enables --scene=home.
// One in-memory build. The two-client relay supplies v14 room frames, not a server graph.
import assert from 'node:assert/strict'
import {mkdirSync,writeFileSync} from 'node:fs'
import {dirname,resolve} from 'node:path'
import {fileURLToPath,pathToFileURL} from 'node:url'
import {parseArgs} from 'node:util'
import {buildTag,moduleFingerprint} from './buildtag.mjs'

const {positionals,values}=parseArgs({allowPositionals:true,options:{
  scene:{type:'string'},frames:{type:'string',default:'1'},baseline:{type:'boolean',default:false},wallpaper:{type:'string'}
}})
const wall=values.wallpaper
const paintings=['nahida','keqing','columbina','ganyu']
assert(!wall||paintings.includes(wall)&&!values.baseline,'unknown wallpaper or baseline conflict')
const scenes=['vote','solo','multi'], count=Number(values.frames)
if(wall)scenes.unshift('home')
assert(positionals.length===1 && positionals[0],'provide an output directory')
assert(values.scene===undefined || scenes.includes(values.scene),'unknown scene')
assert(Number.isSafeInteger(count)&&count>0,'--frames must be a positive integer')
const out=resolve(positionals[0]),root=resolve(dirname(fileURLToPath(import.meta.url)),'..')
const sim=process.env.QXQY_SIMULATOR ||= 'H:/@home/h/miliastra-beyond-simulator'
const fromSim=p=>import(pathToFileURL(resolve(sim,'studio',p)).href)
const {createStudio}=await fromSim('index.js')
const {flattenScenePaint,renderPaintPng}=await fromSim('host-png.js')
const {sharedImageAssets}=await fromSim('host/image-assets.js')
const {buildStudio}=await import('./build.mjs')
const {fp}=moduleFingerprint(root),tag=buildTag(root)
const save=JSON.parse(Buffer.from(buildStudio().studio.exportData('save').data,'base64').toString('utf8'))
assert.equal(moduleFingerprint(root).fp,fp,'Lua changed during build')
const assets=sharedImageAssets(),canvasId='mobile-16-9',width=1280,height=720,fps=15
const signal='tetris_mp_msg',quiet={observe:false}
mkdirSync(out,{recursive:true})

function client(id){
  const c=createStudio(save,{workspacePath:root})
  c.playStart({canvasId})
  c.playServerSet('PlayerSelf','tetris_lobby_me',id)
  c.playServerSet('PlayerSelf','tetris_seat',id)
  const step=()=>c.playStep(1/30,quiet)
  const logs=()=>c.playGet().logs.map(row=>row.text)
  const check=()=>assert.deepEqual(logs().filter(s=>/error|exception|stack traceback|attempt to |module FAIL|session fail|platform fail|invalid argument/i.test(s)),[])
  const ready=()=>logs().some(s=>s.includes('art ready sheets='))
  for(let i=0;i<132&&(i<42||!ready());i++)step()
  check()
  assert(ready()&&logs().some(s=>s.includes('fp='+fp)),'preload or fingerprint mismatch')
  if(wall&&id===1){
    const load=c.playGet().server.inbound.findLast(p=>p.name===signal&&Number(p.values[2])===55)
    assert(load,'missing discovery book request')
    // Replay a player archive. Never change the foreground or paste an image on top.
    const order=(1<<20)+paintings.indexOf(wall)*19**5
    c.playServerSend(signal,[id,Number(load.values[1]),71,31,0x1ffff800,0x1ffff800,order,id,55,0])
    for(let i=0;i<16;i++)step()
    check()
  }
  let cursor=0
  function recv(){
    const rows=[]
    for(const p of c.playGet().server.inbound){
      if(p.id<=cursor)continue
      cursor=p.id
      if(p.name===signal)rows.push(p.values.map(Number))
    }
    return rows
  }
  return {c,step,check,recv,send:p=>c.playServerSend(signal,p)}
}

async function capture(scene){
  const host=client(1),clients=[host]
  const packets={input:0,state:0}
  try {
    const guest=scene==='solo'||scene==='home'?null:client(5)
    if(guest)clients.push(guest)
    let playing=false,version=0
    function tick(n){
      for(let i=0;i<n;i++){
        if(playing)for(const p of guest.recv())if([30,31].includes(p[2])){
          host.send(p)
          if(p[2]===30)packets.input++
        }
        host.step()
        if(playing)for(const p of host.recv())if([32,33,36,20].includes(p[2])){
          guest.send(p)
          packets.state++
        }
        guest?.step()
      }
    }
    function click(user,name){
      const flat=list=>list.flatMap(n=>[n,...flat(n.children||[])])
      const b=flat(user.c.playGet({inspect:true}).tree||[]).find(n=>n.name==='quick.'+name)?.box
      assert(b,'missing input '+name)
      for(const event of ['move','down','up']){
        user.c.playPointer(event,b.left+b.width/2,b.bottom+b.height/2,quiet)
        tick(1)
      }
      tick(2)
    }
    // P1 and P5 arrive before voting. Only the roster, ballot and match phase
    // are supplied. The clients compute the board, inputs, portraits and HP.
    function room(stage,seats){
      const players=[1,5].slice(0,seats), mode=seats?1:0
      const members=[1,5].map(id=>id|(players.includes(id)?2<<5:0))
      const meta=mode|1<<5|stage<<10|mode<<13|(players[0]||0)<<14|60<<19
      const counts=seats<<4|seats<<8|2<<17
      version++
      for(const u of clients){
        u.send([0,0,60,version,meta,counts,0,0,0,0])
        u.send([0,0,61,version,(players[0]||0)|(players[1]||0)<<5,0,0,0,0,0])
        u.send([0,0,62,version,members[0]|members[1]<<7,0,0,0,0,0])
        u.send([0,0,63,version,0,0,0,0,0,0])
      }
      tick(2)
    }
    if(guest){
      room(0,0)
      const seed=host.recv().findLast(p=>p[2]===54&&p[3]===15108)
      assert(seed,'missing roster portrait broadcast')
      guest.send([1,0,70,1,seed[3],seed[4],0,0,0,0])
      tick(8)
      if(scene==='multi'){
        click(host,'versus')
        room(1,1)
        click(guest,'versus')
        room(1,2)
        room(3,2)
        playing=true
        tick(30)
      }
    }else if(scene==='solo'){
      for(const name of wall?['start']:['start','rot','right','hard'])click(host,name)
      tick(32)
    }
    if(scene==='solo'||scene==='multi'){
      for(const dir of ['left','right']){
        for(const u of clients){
          click(u,dir)
          click(u,dir)
          click(u,'hard')
        }
        tick(29)
      }
      if(guest)assert(packets.input>0&&packets.state>0,'missing multiplayer controls or state')
    }
    const frames=[]
    for(let i=0;i<count;i++){
      if(i)tick(2)
      for(const u of clients)u.check()
      const snap=host.c.playGet({view:true})
      assert.equal(snap.canvasWidth,width)
      assert.equal(snap.canvasHeight,height)
      const paint=flattenScenePaint(snap.scene).filter(n=>n.visible!==false&&n.visibleInHierarchy!==false)
      const byName=new Map(paint.map(n=>[n.name,n]))
      for(const key of scene==='home'?['startLabel','moreLabel']:scene==='vote'?['cooplabel','versuslabel']:['hardLabel','usheart']){
        assert(byName.has(key),scene+' missing '+key)
      }
      if(scene!=='vote')assert.equal(byName.has('themheart'),scene==='multi')
      assert.deepEqual(paint.filter(n=>n.text&&n.textLayout?.fits===false).map(n=>n.name),[])
      const joints=Object.fromEntries(paint.filter(n=>(wall?/^scene_/:/^actor\./).test(n.name)).map(n=>[n.name,n.matrix]))
      const strokes=paint.filter(n=>(wall?/^sceneInk/:/^companion\./).test(n.name)&&n.left+n.width>0&&n.left<width&&n.bottom+n.height>0&&n.bottom<height).length
      if(wall)assert(strokes>0&&byName.has('panorama_'+wall)&&joints.scene_lid,scene+' missing panorama')
      else if(!values.baseline)assert(strokes>0&&joints['actor.bodyL']&&joints['actor.bodyR'],scene+' missing companions')
      const tables=await assets.prepare(paint.filter(n=>n.kind==='image'))
      assert.deepEqual(tables.warnings,[])
      const png=Buffer.from(renderPaintPng(paint,width,height,tables).data,'base64')
      assert(png.length>20480,scene+' empty image')
      const file=scene+'-'+String(i).padStart(3,'0')+'.png'
      writeFileSync(resolve(out,file),png)
      frames.push({file,t:i/fps,strokes,joints})
    }
    const report={scene,tag,fp,canvasId,width,height,fps,wallpaper:wall,baseline:values.baseline,packets,frames}
    writeFileSync(resolve(out,scene+'.json'),JSON.stringify(report,null,2)+'\n')
    console.log(tag,fp,scene,width+'x'+height,count+' frames',frames[0].strokes+' strokes',packets)
  } finally {
    for(const u of clients)u.c.playStop()
  }
}
for(const scene of values.scene?[values.scene]:scenes)await capture(scene)
