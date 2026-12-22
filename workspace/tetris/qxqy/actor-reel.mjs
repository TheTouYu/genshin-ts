import {existsSync,readFileSync,writeFileSync} from 'node:fs'
import {join,relative,resolve} from 'node:path'
import {createRequire} from 'node:module'
import assert from 'node:assert/strict'
// Encode actual captures without synthetic in-between frames. Each ANMF is
// an opaque 1280 × 720 keyframe, with time rounded over the entire sequence.
const sim=process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator'
const {createCanvas,loadImage}=createRequire(resolve(sim,'studio/index.js'))('@napi-rs/canvas')
assert(process.argv[2],'usage: node qxqy/actor-reel.mjs <capture directory> [--companions]')
const dir=resolve(process.argv[2])
const companions=process.argv.includes('--companions')
const scenes=companions?['vote','solo','multi']:['home','skill']
const read=k=>JSON.parse(readFileSync(join(dir,k+'.json')))
const {fps,frames,fp,prefix='frame'}=read(companions?'vote':'actors')
assert(Number.isInteger(fps)&&fps>0&&fps<=60)
assert(/^[\w-]+$/.test(prefix))
const canvas=createCanvas(1280,720)
const ctx=canvas.getContext('2d')
const pack=(n,l=4)=>{const b=Buffer.alloc(l);b.writeUIntLE(n,0,l);return b}
function chunk(key,...parts){
 const p=Buffer.concat(parts)
 return Buffer.concat([Buffer.from(key),pack(p.length),p,Buffer.alloc(p.length%2)])
}
function files(section){
 if(!companions)return frames.filter(f=>f.section===section).map(f=>{
  assert(/^\d+$/.test(f.name))
  return prefix+'-'+f.name+'.png'
 })
 const report=read(section)
 assert.equal(report.scene,section)
 assert.equal(report.fp,fp)
 assert.equal(report.fps,fps)
 assert.equal(report.frames.length,8*fps,'capture a full 8-second loop')
 assert.equal(report.baseline,false)
 for(const name of ['bodyL','bodyR','square','hook']){
  const poses=report.frames.map(f=>f.joints['actor.'+name])
  assert(poses.every(p=>p.ty>0 && p.ty<720))
  // Breathing repeats twice per loop. Compare complete transforms, not height alone.
  assert(new Set(poses.map(p=>JSON.stringify(p))).size>fps*6,section+' stalled '+name)
 }
 for(const side of ['L','R']){
  let closed=0
  for(const f of report.frames){
   const on=name=>f.joints['actor.'+name+side].ty>0
   assert.equal(on('lash'),on('look'),f.file+' detached iris '+side)
   assert.notEqual(on('blink'),on('look'),f.file+' missing or overlapping eyelids '+side)
   if(on('blink'))closed++
  }
  assert(closed>0 && closed<fps,section+' missing blink or stuck eyelids '+side)
 }
 return report.frames.map((f,i)=>{
  assert.equal(f.file,section+'-'+String(i).padStart(3,'0')+'.png')
  return f.file
 })
}
for(const section of scenes){
 const data=[chunk('VP8X',pack(2),pack(1279,3),pack(719,3)),chunk('ANIM',Buffer.alloc(6))]
 let i=0
 for(const file of files(section)){
  const img=await loadImage(join(dir,file))
  assert.equal(img.width,1280);assert.equal(img.height,720)
  ctx.drawImage(img,0,0)
  const raw=canvas.toBuffer('image/webp',91)
  let payload
  for(let pos=12;pos<raw.length;){
   const len=raw.readUInt32LE(pos+4)
   const end=pos+8+len+len%2
   if(raw.toString('ascii',pos,pos+4)==='VP8 ')payload=raw.subarray(pos,end)
   pos=end
  }
  assert(payload)
  const ms=Math.round((i+1)*1000/fps)-Math.round(i*1000/fps)
  data.push(chunk('ANMF',Buffer.alloc(6),pack(1279,3),pack(719,3),pack(ms,3),pack(2,1),payload))
  i++
 }
 assert(i>1,'missing frames for '+section)
 const stream=chunk('RIFF',Buffer.from('WEBP'),...data)
 writeFileSync(join(dir,section+'.webp'),stream)
 console.log(fp,section,i,stream.length)
}
if(companions){
 assert(/^[\da-f]{8}$/.test(fp))
 const template=readFileSync(new URL('companion-review.html',import.meta.url),'utf8')
 const art=relative(dir,resolve('art/companions')).replaceAll('\\','/')
 writeFileSync(join(dir,'review.html'),template.replace('MODULE_FP',fp)
  .replace('ART_DIR',()=>encodeURI(art)).replace('REEL_FPS',String(fps)))
}else writeHomePage()
function writeHomePage(){
// Keep PNGs unmodified when inspecting silhouettes or a single motion frame.
const source=relative(dir,resolve('art/quick/actors.png')).replaceAll('\\','/')
const right=relative(dir,resolve('art/quick/keqing-side.png')).replaceAll('\\','/')
const n=frames.filter(f=>f.section==='home').length
assert(/^[\da-f]{8}$/.test(fp))
const comparison=existsSync(join(dir,'base-rest.png')) && fps===15 && n===180
if(comparison){
  const template=readFileSync(new URL('actor-closeup.html',import.meta.url),'utf8')
  const sources=JSON.stringify([source,right]).replaceAll('<','\\u003c')
  writeFileSync(join(dir,'portraits.html'),template.replace('SOURCE_PAIR',()=>sources)
    .replace('MODULE_FP',fp).replaceAll('FRAME_PREFIX',prefix))
}
writeFileSync(join(dir,'review.html'),`<!doctype html>
<html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>方块大战 · 角色动作对照</title>
<style>
*{box-sizing:border-box}body{background:#0f1e25;color:#eff9fa;font:16px/1.5 system-ui,"Microsoft YaHei",sans-serif;margin:auto;max-width:2160px;padding:2vw}h1{font-size:clamp(20px,2vw,30px);margin:0}p{color:#a8c0ca}main{display:grid;grid-template-columns:1fr 1.78fr;gap:1vw}main.zoom{display:block}main.zoom figure:first-child{display:none}
figure{margin:0;min-width:0}figcaption{padding:6px 0 9px;color:#bbe7df}img{width:100%;display:block;background:#d6edf1;border-radius:9px}
.sources{display:flex;overflow:hidden;border-radius:9px}.sources img{width:50%;aspect-ratio:1/2;object-fit:cover;object-position:left top;border-radius:0}
nav{display:flex;gap:9px;align-items:center;flex-wrap:wrap;margin:16px 0}
button{background:#25434b;color:#fff;border:0;border-radius:9px;font:inherit;cursor:pointer;padding:9px 14px}
button[aria-pressed=true]{background:#99efd7;color:#0c3331}input{flex:1;min-width:160px;accent-color:#9dedc9}output{font-variant-numeric:tabular-nums}
@media(max-width:780px){main{display:flex;flex-direction:column-reverse}main figure:first-child img{max-width:430px;margin:auto}}
</style>
<h1>方块大战 · 角色动作对照</h1>
<p>图片模型原稿与 1280 × 720 手机模拟画面　·　${fp}　·　每秒采样 ${fps} 帧</p>
<nav><button id="rest">静止姿势</button><button id="play">双人动作</button><button id="cast">技能施放</button>
<button id="wide">单看游戏画面</button>${comparison?'<a href="portraits.html" style="color:#bbe7df">放大局部对照</a>':''}</nav>
<main><figure><figcaption>原画 · 发型、领口、手势</figcaption><div class="sources"><img src="${source}" alt="纳西妲原画"><img src="${right}" alt="刻晴侧身原画"></div></figure>
<figure><figcaption id="label">游戏内 · 已关闭角色动画</figcaption><img id="screen" src="${prefix}-rest.png" alt="主页实拍"></figure></main>
<nav><button id="prev">上一帧</button><input id="scrub" type="range" min="0" max="${n-1}" value="0" aria-label="主页动作帧">
<button id="next">下一帧</button><output id="time"></output></nav>
<script>
const el=id=>document.getElementById(id),scrub=el('scrub')
function show(id,src,label){
  for(const k of ['rest','play','cast'])el(k).setAttribute('aria-pressed',String(k===id))
  el('screen').src=src
  el('label').textContent=label
  el('time').textContent=id?'':(scrub.value/${fps}).toFixed(2)+' 秒'
}
el('rest').onclick=()=>show('rest','${prefix}-rest.png','游戏内 · 已关闭角色动画')
el('play').onclick=()=>show('play','home.webp','主页 · 双人动作循环片段')
el('cast').onclick=()=>show('cast','skill.webp','实战 · 测试键补能后施放')
el('wide').onclick=()=>{el('wide').textContent=document.querySelector('main').classList.toggle('zoom')?'显示原画':'单看游戏画面'}
scrub.oninput=()=>show('','${prefix}-'+scrub.value.padStart(3,'0')+'.png','主页 · 第 '+(+scrub.value+1)+' / ${n} 帧')
el('prev').onclick=()=>{scrub.stepDown();scrub.oninput()}
el('next').onclick=()=>{scrub.stepUp();scrub.oninput()}
el('rest').click()
</script></html>`)
}
