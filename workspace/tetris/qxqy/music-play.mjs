#!/usr/bin/env node
// node qxqy/music-play.mjs .scratch/<empty directory>
// Real simulator controls, Lua clock and emitted player signals. The server
// graph and the actual BGM output require separate verification.
import assert from 'node:assert/strict'
import {mkdirSync,readdirSync,readFileSync,writeFileSync} from 'node:fs'
import {dirname,resolve} from 'node:path'
import {fileURLToPath,pathToFileURL} from 'node:url'
import {buildTag,moduleFingerprint} from './buildtag.mjs'

assert(process.argv.length===3,'provide a fresh output directory')
const root=resolve(dirname(fileURLToPath(import.meta.url)),'..'),out=resolve(process.argv[2])
mkdirSync(out,{recursive:true})
assert.deepEqual(readdirSync(out),[],'output directory must be empty')
const sim=process.env.QXQY_SIMULATOR ||= 'H:/@home/h/miliastra-beyond-simulator'
const fromSim=p=>import(pathToFileURL(resolve(sim,'studio',p)).href)
const {createStudio}=await fromSim('index.js')
const {flattenScenePaint,renderPaintPng}=await fromSim('host-png.js')
const {sharedImageAssets}=await fromSim('host/image-assets.js')
const {buildStudio}=await import('./build.mjs')
const {fp,count}=moduleFingerprint(root),tag=buildTag(root)
const tracks=Array.from(readFileSync(resolve(root,'lua/tetris/music_catalog.lua'),'utf8')
  .matchAll(/^\s*\{\s*id\s*=\s*(\d+),.*title\s*=\s*'([^']+)'.*ms\s*=\s*(\d+)/gm),
  m=>({id:Number(m[1]),title:m[2],ms:Number(m[3])}))
assert(tracks.length>=2,'select and auto tests require at least two tracks')
const save=JSON.parse(Buffer.from(buildStudio().studio.exportData('save').data,'base64').toString('utf8'))
assert.equal(moduleFingerprint(root).fp,fp,'Lua changed during build')
const assets=sharedImageAssets(),quiet={observe:false}
const flat=nodes=>nodes.flatMap(n=>[n,...flat(n.children||[])])
const frames=[],signals=[]
const report=()=>writeFileSync(resolve(out,'report.json'),JSON.stringify({tag,fp,count,tracks,frames,signals},null,2)+'\n')
async function run(canvasId,seat,pc){
  const c=createStudio(save,{workspacePath:root})
  const tick=(n=1,dt=1/30)=>{for(let i=0;i<n;i++)c.playStep(dt,quiet)}
  const logs=()=>c.playGet().logs.map(row=>row.text)
  const check=()=>assert.deepEqual(logs().filter(s=>/error|exception|stack traceback|attempt to |module FAIL|session fail|platform fail|invalid argument/i.test(s)),[])
  const lookup=k=>flat(c.playGet({inspect:true}).tree||[]).find(n=>n.name==='quick.'+k)?.box
  const label=k=>c.playGet({view:true}).scene.nodes.find(n=>n.name===k)?.text
  const packets=()=>c.playGet().server.inbound.filter(p=>p.name==='tetris_mp_msg'&&Number(p.values[2])===57)
    .map(p=>p.values.slice(0,5).map(Number))
  const expected=[]
  function expect(track){
    if(track!==undefined)expected.push([seat,57,track?.id||0,track?.ms||0])
    const values=packets()
    assert.deepEqual(values.map(([from,seq,...rest])=>[from,...rest]),expected,logs().slice(-8).join('\n'))
    assert.equal(new Set(values.map(v=>v[1])).size,values.length,'sequence numbers reused')
    if(track!==undefined)signals.push({canvasId,packet:values.at(-1)})
  }
  function click(k){
    const b=lookup(k)
    assert(b,'missing quick.'+k)
    for(const evt of ['move','down','up']){
      c.playPointer(evt,b.left+b.width/2,b.bottom+b.height/2,quiet)
      tick()
    }
    tick(2)
    check()
  }
  function key(k){
    for(const event of ['Down','Up']){
      c.playKey('KeyboardCraftspersonKey'+k+event,quiet)
      tick(2)
    }
    check()
  }
  async function shot(name,track){
    check()
    const {scene,canvasWidth:width,canvasHeight:height}=c.playGet({view:true})
    const paint=flattenScenePaint(scene).filter(n=>n.visible!==false&&n.visibleInHierarchy!==false)
    const clipped=paint.filter(n=>n.text&&n.textLayout?.fits===false).map(n=>n.name)
    const tables=await assets.prepare(paint.filter(n=>n.kind==='image'))
    assert.deepEqual(tables.warnings,[],name+' missing images')
    const file=name+'-'+canvasId+'.png'
    const png=Buffer.from(renderPaintPng(paint,width,height,tables).data,'base64')
    assert(png.length>20480,'empty image')
    writeFileSync(resolve(out,file),png)
    const title=label('musicCurrent'),time=label('musicClock'),state=label('musicModeText')
    frames.push({file,width,height,title,time,state,clipped})
    report()
    console.log(file,title||'',time||'',state||'',clipped)
    assert.deepEqual(clipped,[],file+' clipped labels')
    if(track!==undefined){
      assert.equal(state,track?'顺序播放':'已停止')
      if(track)assert.equal(title,track.title)
    }
  }
  c.playStart({canvasId})
  try{
    for(const k of ['tetris_lobby_me','tetris_seat'])c.playServerSet('PlayerSelf',k,seat)
    tick(42)
    for(let i=0;i<180&&!logs().some(s=>s.includes('art ready sheets='));i++)tick()
    check()
    assert(logs().some(s=>s.includes('art ready sheets=')),'preload timeout')
    assert(logs().some(s=>s.includes('fp='+fp)),'stale build')
    const read=c.playGet().server.inbound.find(p=>p.name==='tetris_mp_msg'&&Number(p.values[2])===55)
    assert(read,'missing initial archive read')
    c.playServerSend('tetris_mp_msg',[seat,Number(read.values[1]),71,0,0,0,0,seat,55,0])
    tick(5)
    expect(tracks[0])
    click('more')
    await shot('01-more')
    if(pc)key(39);else click('music')
    await shot('02-playlist',tracks[0])
    if(pc){key(37);key(41)}else click('music2')
    expect(tracks[1])
    await shot('03-select',tracks[1])
    if(pc)key(39);else click('musicNext')
    const next=tracks[2%tracks.length]
    expect(next)
    assert.equal(label('musicCurrent'),next.title)
    if(pc)key(40);else click('musicStop')
    expect(null)
    await shot('04-stop',null)
    tick(Math.ceil(next.ms/1000)+2,1)
    expect()
    if(pc)key(40);else click('musicStop')
    expect(next)
    if(pc)key(22);else click('dismiss')
    assert(lookup('music'),'did not return to more')
    tick(Math.floor(next.ms/1000)-1,1)
    expect()
    tick(2,1)
    const auto=tracks[3%tracks.length]
    expect(auto)
    click('music')
    await shot('05-auto',auto)
    click('dismiss')
    click('close')
    click('start')
    tick(20)
    expect()
    check()
    report()
  }finally{c.playStop()}
}
await run('mobile-16-9',1,false)
await run('pc-16-9',5,true)
console.log('music simulator PASS',tag,fp,frames.length,'screens',signals.length,'packets')
