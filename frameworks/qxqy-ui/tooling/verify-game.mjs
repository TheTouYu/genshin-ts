// @status: active (2026-12-25; simulator input and native-control evidence)
import assert from 'node:assert/strict'
import {mkdirSync,readFileSync,writeFileSync} from 'node:fs'
import {resolve,join} from 'node:path'
import {createHash} from 'node:crypto'
import {isMain,resolveSimRoot,simUrl} from './paths.mjs'
import {moduleFingerprint} from './buildtag.mjs'

export async function verifyGame(project,out,{quick=false}={}) {
  const root=resolve(project), dest=resolve(out)
  const sim=resolveSimRoot(process.env.QXQY_SIMULATOR).root
  const {createStudio}=await import(simUrl(sim,'studio/index.js'))
  const {flattenScenePaint,renderPaintPng}=await import(simUrl(sim,'studio/host-png.js'))
  const {fp}=moduleFingerprint(root)
  const save=JSON.parse(readFileSync(join(root,'lantern.save.json'),'utf8'))
  mkdirSync(dest,{recursive:true})
  const evidence={fp,canvases:[],screens:[],inputs:[],maxControls:0}
  for(const canvasId of quick?['pc-16-9']:['pc-16-9','mobile-16-9']) {
    const studio=createStudio(save,{workspacePath:root})
    const get=()=>studio.playGet({view:true})
    const logs=()=>studio.playGet().logs.map(l=>l.text)
    const last=()=>logs().filter(t=>t.startsWith('lantern ')&&t.includes(' used=')).at(-1)
    const step=(n=1)=>{for(let i=0;i<n;i++)studio.playStep(1/30,{observe:false})}
    const all=list=>list.flatMap(n=>[n,...all(n.children||[])])
    const click=name=>{
      const box=all(studio.playGet({inspect:true}).tree||[]).find(n=>n.name==='action.'+name)?.box
      assert(box,'action not visible '+name+' '+last())
      for(const e of ['move','down','up']){
        studio.playPointer(e,box.left+box.width/2,box.bottom+box.height/2,{observe:false})
        step()
      }
      evidence.inputs.push([canvasId,name,last()])
    }
    const shot=(name,saveImage=true)=>{
      const snap=get()
      const {canvasWidth:w,canvasHeight:h}=snap
      const paint=flattenScenePaint(snap.scene)
      const bad=snap.scene.nodes.filter(n=>{
        if(n.visible===false || n.kind!=='textbox'||!n.text)return false
        const tl=n.textLayout||{}
        return tl.fits===false || n.sourceHeight<n.fontSize*1.45+4 || tl.textWidth>n.sourceWidth-4
      }).map(n=>[n.text,n.fontSize,n.sourceWidth,n.sourceHeight])
      assert.deepEqual(bad,[],canvasId+' '+name+' clipped text')
      const sky=paint.filter(n=>n.name?.startsWith('sky'))
      assert.equal(sky.length,2441,'illustration primitives')
      const count=Number(/\blive=(\d+)/.exec(last())?.[1])
      assert(count>2450 && count<3600,String(last()))
      evidence.maxControls=Math.max(evidence.maxControls,count)
      const file=canvasId+'-'+name+'.png'
      if(saveImage) {
        const png=Buffer.from(renderPaintPng(paint,w,h,{}).data,'base64')
        assert(png.length>20000,'empty image')
        writeFileSync(join(dest,file),png)
      }
      evidence.screens.push({canvasId,name,w,h,count,paint:paint.length,file:saveImage?file:null})
      return paint
    }
    try {
      studio.playStart({canvasId})
      step(3)
      assert(logs().some(t=>t.includes('fp='+fp))&&last(),'boot failed: '+logs().slice(-6).join(' '))
      evidence.canvases.push(canvasId)
      shot('first')
      click('hint')
      const audio=id=>studio.playGet().audio.recent.filter(a=>Number(a.audioId)===id).length
      assert.equal(audio(50887),1,'one hint sound')
      const hinted=Number(/\bhint=(\d+)/.exec(last())?.[1])
      assert(hinted>0,'hint did not respond')
      shot('hint',false)
      click('tile'+hinted)
      assert.match(last(),/used=1 /)
      assert(last().endsWith('fx='+hinted),last())
      step(2)
      const moving=shot('response')
      step(19)
      assert(last().endsWith('fx=0'))
      const idle=shot('settled')
      // Absolute z counts down from the foreground. Particles add to it.
      const back=paint=>createHash('sha256').update(JSON.stringify(
        paint.filter(n=>n.name?.startsWith('sky')).map(({z,...n})=>n))).digest('hex')
      assert.equal(back(moving),back(idle),'background geometry, ordering or instance ID changed')
      assert(moving.length>=idle.length+12,'transient effects should expire')
      click('undo')
      assert.match(last(),/used=0 /)
      click('menu')
      shot('modes')
      click('sound')
      click('close')
      const muted=audio(50887)
      click('hint')
      assert.equal(audio(50887),muted,'a muted hint played')
      click('menu')
      click('sound')
      assert(audio(50940)>0,'unmute cue missing')
      evidence.cues=(evidence.cues||[]).concat({canvasId,checked:['hint','mute','unmute']})
      click('coop');assert.match(last(),/play coop/)
      click('hint')
      click('tile'+Number(/\bhint=(\d+)/.exec(last())[1]))
      assert.match(last(),/turn=2 used=1 /)
      click('menu');click('race')
      assert.match(last(),/play race/)
      click('switch')
      shot('race')
      if(!quick){
        click('menu');click('solo')
        for(let k=0;k<8&&!last().includes('lantern end');k++) {
          click('hint')
          click('tile'+Number(/\bhint=(\d+)/.exec(last())[1]))
        }
        assert.match(last(),/lantern end solo/)
        assert.match(last(),/status=win medal=1 /)
        assert(audio(50917)>0,'missing completion sound')
        shot('result')
        click('next');assert.match(last(),/lv=2 turn=1 used=0/)
        for(let level=2;level<=6;level++){
          if(level!==2){click('menu');click('level'+level)}
          assert(last().includes('lv='+level+' turn=1 used=0'))
          shot('stage-'+level,level===6)
          click('hint')
          const choice=Number(/\bhint=(\d+)/.exec(last())[1])
          assert(choice>0)
          click('tile'+choice)
          assert(last().includes('used=1 ')&&last().endsWith('fx='+choice))
          shot('stage-'+level+'-fx',false)
          click('undo')
          assert.match(last(),/used=0 /)
        }
        click('menu');shot('chapters')
        click('level1')
        for(let k=0;k<9&&!last().includes('lantern end');k++)click('tile1')
        assert.match(last(),/lantern end solo .*status=loss /)
        shot('loss')
        click('again')
        assert.match(last(),/lantern play solo lv=1 turn=1 used=0 .*status=play /)
      }
      for(const t of logs()){
        const m=/\blive=(\d+)/.exec(t)
        if(m)evidence.maxControls=Math.max(evidence.maxControls,Number(m[1]))
      }
      assert(evidence.maxControls<3600)
      assert.deepEqual(logs().filter(t=>/error|attempt to |stack traceback|native UI failure|listen fail|cue unavailable/i.test(t)),[])
      console.log('PASS',fp,canvasId,last())
    } finally {
      writeFileSync(join(dest,canvasId+'-log.txt'),logs().join('\n')+'\n')
      studio.playStop()
    }
  }
  writeFileSync(join(dest,'native.json'),JSON.stringify(evidence,null,2)+'\n')
  return evidence
}
if(isMain(import.meta.url)){
  const [project,out,flag]=process.argv.slice(2)
  if(!project||!out)throw Error('node verify-game.mjs <project> <evidence dir> [--quick]')
  await verifyGame(project,out,{quick:flag==='--quick'})
}
