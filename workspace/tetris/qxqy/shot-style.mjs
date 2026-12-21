#!/usr/bin/env node
// 直接开局出图。默认内存构建当前 Lua，--saved 可检查已导出的同版本模拟器存档。
// 用法：node qxqy/shot-style.mjs [title|titlepc|game|dual|settle|help|charge|charge-mobile|all|actors] [前缀] [--fresh] [--out=目录]
// 实机比例复现：--viewport=2013.33325x899.99976@2560x1080（日志画布 @ 可见窗口）
// 产物：docs/<前缀>-<屏>.png   前缀默认 st
// 判据：每张 >20KB；每个 textbox 的 textLayout.fits 必须为 true（框高 h>=1.45*size+4 硬判据）
import assert from 'node:assert/strict'
import { moduleFingerprint, buildTag } from './buildtag.mjs'
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'
// 2026-12-05：同 runner，模拟器根支持 QXQY_SIMULATOR 覆盖。
const SIM_ROOT = process.env.QXQY_SIMULATOR || '/home/h/miliastra-beyond-simulator'
const simUrl = (p) => pathToFileURL(`${SIM_ROOT.replace(/\\/g, '/')}/${p}`).href
const { createStudio } = await import(simUrl('studio/index.js'))
const { flattenScenePaint, renderPaintPng } = await import(simUrl('studio/host-png.js'))
const { sharedImageAssets } = await import(simUrl('studio/host/image-assets.js'))

const here = dirname(fileURLToPath(import.meta.url))
const root = join(here, '..')
const args = process.argv.slice(2)
const outDir = resolve(root, args.find(a => a.startsWith('--out='))?.slice(6) || 'docs')
const positional = args.filter(a => !a.startsWith('--'))
let save
if (!args.includes('--saved') || args.includes('--fresh')) {
  const { buildStudio } = await import('./build.mjs')
  const { studio } = buildStudio()
  save = JSON.parse(Buffer.from(studio.exportData('save').data, 'base64').toString('utf8'))
} else save = JSON.parse(readFileSync(join(root, 'tetris.save.json'), 'utf8'))
mkdirSync(outDir, { recursive: true })
const assets = sharedImageAssets()
const only = positional[0] || 'all'
const prefix = positional[1] || 'st'
const want = (n) => only === 'all' || only === n
const {fp}=moduleFingerprint(root)
console.log(buildTag(root),fp)
let bad = 0

// Recreate a centred UI canvas inside a wider window. Replaying at window width
// directly would let the game size itself to the window and conceal the bug.
const option = args.find(a => a.startsWith('--viewport='))
let viewport
if (option) {
  const dims = /^--viewport=(\d+(?:\.\d+)?)x(\d+(?:\.\d+)?)@(\d+)x(\d+)$/.exec(option)
  assert(dims, '格式为 --viewport=画布宽x高@窗口宽x高')
  const [w,h,width,height] = dims.slice(1).map(Number)
  assert([w,h,width,height].every(n => n > 0 && Number.isFinite(n)), '宽高必须为正数')
  viewport = {w,h,width,height}
}

function render(snap,tables,basic=false) {
  const {canvasWidth:w,canvasHeight:h} = snap
  let paint = flattenScenePaint(snap.scene)
  if (basic) {
    const before=paint.length
    paint=paint.filter(n=>!n.name?.startsWith('ink_'))
    assert.equal(before-paint.length,1275,'shared portrait strokes')
  }
  if (!viewport) return renderPaintPng(paint,w,h,tables)
  assert(Math.abs(viewport.w-w)<.5 && Math.abs(viewport.h-h)<.5,'模拟器画布与设备记录不符')
  const {width,height} = viewport
  const k = height/h, left = (width-w*k)/2
  const projected = paint.map(item => {
    const {a,b,c,d,tx,ty} = item.matrix
    return {...item,matrix:{a:a*k,b:b*k,c:c*k,d:d*k,tx:tx*k+left,ty:ty*k}}
  })
  console.log('viewport',w,h,'→',width,height,'inset',left)
  for (const item of projected.filter(n => n.name==='wash' || n.name==='chatIcon')) {
    console.log(item.name,'centre from bottom left',item.matrix.tx,item.matrix.ty,'width',item.sourceWidth*k)
  }
  return renderPaintPng(projected,width,height,{...tables,background:'transparent'})
}

const {CANVAS_PRESETS} = viewport ? await import(simUrl('studio/constants.js')) : {}
function open(canvasId) {
  const s = createStudio(save, { workspacePath: root })
  if (viewport) {
    // Only the local simulator process sees this temporary preset. The
    // serialised save, installed simulator and game files are left alone.
    const preset = CANVAS_PRESETS[canvasId]
    const {width,height} = preset
    try {
      Object.assign(preset,{width:viewport.w,height:viewport.h})
      s.playStart({canvasId})
    } finally { Object.assign(preset,{width,height}) }
  } else s.playStart({canvasId})
  s.playServerSet('PlayerSelf','tetris_lobby_me',1)
  s.playServerSet('PlayerSelf','tetris_seat',1)
  const step = (n) => { for (let i = 0; i < n; i++) s.playStep(1 / 30, { observe: false }) }
  const get = () => s.playGet({ view: true })
  const flatten = list => list.flatMap(n => [n,...flatten(n.children || [])])
  const find = name => flatten(s.playGet({inspect:true}).tree || []).find(n => n.name===name)
  const click = name => {
    const b=find('quick.'+name)?.box
    assert(b, '未进入预期界面，缺少按钮 '+name)
    for (const event of ['move','down','up']) {
      s.playPointer(event,b.left+b.width/2,b.bottom+b.height/2,{observe:false})
      step(1)
    }
    step(2)
  }
  const key = i => {
    for (const suffix of ['Down','Up']) {
      s.playKey('KeyboardCraftspersonKey'+i+suffix,{observe:false})
      step(1)
    }
  }
  step(42)
  for (let i=0; i<90 && !s.playGet().logs.some(row=>row.text.includes('art ready sheets=')); ++i) step(1)
  assert(s.playGet().logs.some(row=>row.text.includes('fp='+fp)), '模拟器存档和源码指纹不符')
  assert(find('quick.start'), '未进入直接开局首页')
  async function shot(name) {
    const snap=get()
    // The asset store selects the remote sprites. Chat (100160) is below the elemental IDs.
    const icons=snap.scene.nodes.filter(n=>n.kind==='image' && n.visible!==false)
    const tables=await assets.prepare(icons)
    assert.deepEqual(tables.warnings,[],name+' 缺静态素材')
    // Hold the entire scene still while omitting only the shared detail
    // strokes. Comparing different poses would include motion in the error.
    if(only==='actors' && name==='rest'){
      const base=render(snap,tables,true)
      writeFileSync(join(outDir,'base-rest.png'),Buffer.from(base.data,'base64'))
    }
    const img=render(snap,tables)
    const buf=Buffer.from(img.data,'base64')
    assert(buf.length>20480, '画面为空或不完整 '+name)
    const file=join(outDir,prefix+'-'+name+'.png')
    writeFileSync(file,buf)
    console.log(canvasId,file,Math.round(buf.length/1024)+'KB',icons.length+' image nodes')
    audit(snap.scene)
    if(only==='actors')return flattenScenePaint(snap.scene)
  }
  return {s,step,find,click,key,shot}
}

// 可读性审计：textLayout.fits=false ⇒ 渲染器整行不画/裁切；textWidth 超框 ⇒ 字被截
function audit(scene) {
  const rows = []
  for (const n of scene.nodes || []) {
    if (n.visible===false || n.kind !== 'textbox' || !n.text) continue
    const tl = n.textLayout || {}
    const need = (n.fontSize || 0) * 1.45 + 4
    const fitsBad = tl.fits === false || (n.sourceHeight != null && n.sourceHeight < need)
    const clipBad = tl.textWidth != null && n.sourceWidth != null && tl.textWidth > n.sourceWidth - 4
    if (fitsBad || clipBad) {
      bad++
      rows.push(`  ✗ ${n.name} size=${n.fontSize} 框=${n.sourceWidth}x${n.sourceHeight} 需高=${need.toFixed(1)} ` +
        `fits=${tl.fits} 文本宽=${tl.textWidth}/${n.sourceWidth} 「${n.text}」`)
    }
  }
  if (rows.length) console.log(rows.join('\n'))
}

const pages=['title','titlepc','game','dual','settle','help','charge','charge-mobile']
assert(only==='all'||only==='actors'||pages.includes(only),'未知画面 '+only)
// Directly rendered simulator frames, 15 samples per simulated second.
// The skill key is real. Key 27 is a test-only shortcut for filling energy.
if (only==='actors') {
  const {s,step,click,key,shot}=open('mobile-16-9')
  try {
    const frames=[]
    for (const section of ['home','skill']) {
      if(section==='skill') {
        // Stop the actual pose through the player's switch. This frame is
        // the comparison baseline for separating drawing and rig errors.
        click('more');click('motion');click('close')
        const still=await shot('rest')
        const rest=still.find(n=>n.name==='art_headR')?.matrix
        assert(rest)
        step(12)
        const after=flattenScenePaint(s.playGet({view:true}).scene)
        assert.deepEqual(after.find(n=>n.name==='art_headR')?.matrix,rest)
        click('more');click('motion');click('close')
        for(const name of ['start','rot','right','hard']) click(name)
        step(32)
        for(let i=0;i<3;++i) key(27)
        step(16)
      }
      const track=[]
      const length=section==='home'?180:35
      for(let i=0;i<length;++i) {
        if(section==='skill' && i===6)key(12)
        else if(i)step(2)
        const name=String(frames.length).padStart(3,'0')
        const nodes=await shot(name)
        const target=nodes.find(n=>n.name===(section==='home'?'art_square':'avatar1outer'))
        assert(target?.matrix,section+' missing animated layer')
        const {tx,ty}=target.matrix
        const a=Math.hypot(target.matrix.a,target.matrix.b)
        const lids=nodes.filter(n=>n.name?.startsWith('lid')&&n.matrix.ty>0&&n.matrix.ty<720)
        const frame={name,section,tx,ty,a,lids:lids.length}
        if(section==='home'){
          for(const id of ['headL','headR','handL','handR','tailL','tailR','smileL','smileR','petal0','sun','hook']){
            const m=nodes.find(n=>n.name==='art_'+id)?.matrix
            assert(m,'missing '+id)
            frame[id]=[m.tx,m.ty,Math.atan2(m.b,m.a)]
          }
        }
        track.push(frame)
        frames.push(frame)
      }
      const span=k=>Math.max(...track.map(f=>f[k]))-Math.min(...track.map(f=>f[k]))
      console.log(section,'vertical',span('ty'),'scale',span('a'),'blink frames',track.filter(f=>f.lids).map(f=>f.name))
      if(section==='home') {
        assert(track.some(f=>f.lids===8)&&track.some(f=>!f.lids),'blink')
        assert(span('ty')>10,'hover')
        for(const side of ['L','R']){
          const dist=track.map(f=>{
            const [x,y]=f['head'+side], [u,v]=f['smile'+side]
            return Math.hypot(u-x,v-y)
          })
          assert(Math.max(...dist)-Math.min(...dist)<.1,'mouth slides independently of face '+side)
        }
        for (const id of ['headL','headR','handL','handR','tailL','tailR','petal0','sun','hook']){
          const spread=[0,1,2].map(d=>{
            const v=track.map(f=>f[id][d])
            return Math.max(...v)-Math.min(...v)
          })
          console.log(id,'span px/rad',spread.map(v=>v.toFixed(2)).join(' '))
          assert(Math.hypot(...spread.slice(0,2))>3,id+' remained still')
          if(id.startsWith('head'))assert(spread[2]>.02,id+' has no tilt')
        }
      } else assert(span('a')>.06 && span('ty')>6,'cast reaction')
    }
    assert.deepEqual(s.playGet().logs.filter(n=>/error|stack traceback|attempt to |module FAIL|session fail|invalid argument/i.test(n.text)),[])
    writeFileSync(join(outDir,'actors.json'),JSON.stringify({fp,prefix,fps:15,frames},null,2))
  } finally {s.playStop()}
}
for (const page of pages.filter(want)) {
  const mobile=['title','settle','charge-mobile'].includes(page)
  const {s,step,click,key,find,shot}=open(mobile?'mobile-16-9':'pc-16-9')
  try {
    if (page==='title'||page==='titlepc') step(8)
    else if (page==='help') {
      click('more');click('help')
      assert(find('quick.forward'))
    } else {
      if (page==='dual') {click('more');click('ai')}
      else click('start')
      step(35)
      for (const action of ['rot','right','hard']) click(action)
      step(31)
      assert(find('quick.hard') && find('usheart'),'首块后未进入正式局')
      if (page==='dual') assert(find('themheart'))
      if (page==='settle') {
        for (let i=0;i<32 && find('quick.hard');++i) {
          for (let wait=0;wait<10 && !find('g1_piece1') && find('quick.hard');wait++) step(3)
          if (!find('quick.hard')) break
          assert(find('g1_piece1'),'出块间隔后仍没有活动块')
          key(41)
          step(20)
        }
        step(14)
        assert(find('quick.again'),'生命耗尽后缺少重开按钮')
      } else if (page.startsWith('charge')) {
        for (let i=0;i<3 && !find('readyLight1');++i) {key(27);step(16)}
        assert(find('readyLight1'),'未满充能')
      } else {
        for (const dx of [0,3,-3,1,-2,3]) {
          for (let i=0;i<Math.abs(dx);i++) click(dx>0?'right':'left')
          click('hard')
        }
        step(8)
        assert(find('quick.hard') && find('usheart'))
      }
    }
    assert.deepEqual(s.playGet().logs.filter(n=>/error|stack traceback|attempt to |module FAIL|session fail|invalid argument/i.test(n.text)),[])
    await shot(page==='titlepc'?'title-pc':page)
  } finally {s.playStop()}
}

console.log(bad ? `\n✗ 文本判据失败 ${bad} 条` : '\n✓ 全部 textbox 通过框高/宽度判据')
if (bad) process.exitCode = 1
