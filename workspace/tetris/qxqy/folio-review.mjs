// Build one review only from complete runs of the working Lua sources.
import { readFileSync, writeFileSync, existsSync, copyFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { createRequire } from 'node:module'
import assert from 'node:assert/strict'
import { moduleFingerprint, humanVersion } from './buildtag.mjs'

const root = fileURLToPath(new URL('../', import.meta.url))
const out = resolve(process.argv[2] || '.scratch/q17/final')
const { fp } = moduleFingerprint(root)
const sim = process.env.QXQY_SIMULATOR
assert(sim, 'Set QXQY_SIMULATOR to the simulator checkout')
const { createCanvas, loadImage } = createRequire(resolve(sim, 'studio/index.js'))('@napi-rs/canvas')
const shots = new Map()
for (const dir of ['folio', 'keys', 'shots', 'crowd']) {
  const run = JSON.parse(readFileSync(resolve(out, dir, 'quick.json'), 'utf8'))
  assert.equal(run.fp, fp, 'Rebuild stale ' + dir)
  for (const frame of run.pictures) {
    const { file, clipped } = frame
    assert.equal(frame.fp, fp)
    assert.deepEqual(clipped, [], file)
    const [, id, platform] = file.match(/^([a-zA-Z0-9-]+)-(pc|mobile)-16-9\.png$/)
    const src = dir + '/' + file
    assert(!shots.has(id) && existsSync(resolve(out, src)), src)
    shots.set(id, { src, device: platform === 'pc' ? 'PC' : '手机' })
  }
}
const get = id => {
  assert(shots.has(id), 'Missing capture ' + id)
  return shots.get(id)
}
const panels = [
  ['10-roster', '角色技能', '点头像浏览角色，点信息键查看技能详情与累计记录。'],
  ['11-guide-1', '玩法说明', '每页只教一件事。点箭头翻页，或点菱形跳到对应图解。'],
  ['13-cast-4', '所闻遍计', '充满时技能键发亮。开始接管才有光弧和藤蔓，手动操作后收起。'],
  ['12-keys', 'PC 键位与挑战 AI', 'A 左移、D 右移、W 旋转、S 加速、X 直落、F 存取、Z 技能。每个动作只需一个键。']
]
const canvas = createCanvas(1920, 1080)
const ctx = canvas.getContext('2d')
for (const [i, [id]] of panels.entries()) {
  const image = await loadImage(resolve(out, get(id).src))
  ctx.drawImage(image, 960 * (i % 2), 540 * Math.floor(i / 2), 960, 540)
}
writeFileSync(resolve(out, 'overview.png'), canvas.toBuffer('image/png'))
copyFileSync(resolve(root, 'art/quick/folio.png'), resolve(out, 'design.png'))

const photo = (id, title) => {
  const { src, device } = get(id)
  return `<figure><a href="${src}"><img alt="${title}" src="${src}" loading="lazy"></a>
    <figcaption>${title} · ${device} 16∶9</figcaption></figure>`
}
const gallery = items => items.map(([id, label]) => photo(id, label)).join('')
const motion = Array.from({length:8}, (_,i) => get('13-cast-' + (i+1)).src)
const html = `<!doctype html>
<html lang="zh-CN"><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>方块大战 · 技能与操作 · ${humanVersion(root)}</title>
<style>
*{box-sizing:border-box}body{margin:auto;padding:20px 3vw 56px;max-width:1740px;color:#153f3e;background:#f6f4eb;font:16px/1.6 "Microsoft Yahei",sans-serif}
a,button{color:#006556;text-underline-offset:.3em}header,nav,.flow{display:flex;gap:10px 22px;flex-wrap:wrap;align-items:center}
header{justify-content:space-between}h1,h2,p,figure{margin:0}h1{font-size:clamp(23px,3vw,36px)}h2{font-size:24px}
section,footer{border-top:1px solid #dad3bd;margin-top:28px;padding-top:22px}b{color:#9c650d;margin-right:12px}
p,figcaption,footer{color:#496968}p{margin:.35em 0 1em}figcaption{font-size:15px;padding-top:7px}
.grid{display:grid;gap:18px;grid-template-columns:repeat(2,minmax(0,1fr))}img,figure a{display:block;width:100%;border-radius:12px;aspect-ratio:16/9}
.ref{position:relative;overflow:hidden}.ref img{width:200%;height:200%;position:absolute;border-radius:0}
button{font:inherit;cursor:pointer;border-radius:30px;border:1px solid #b58a3e;background:ivory;padding:3px 18px}
.flow{margin:12px 0 20px}.three{grid-template-columns:repeat(3,minmax(0,1fr));margin-top:18px}
@media(max-width:760px){.grid{grid-template-columns:1fr}body{font-size:15px}.three{gap:12px}}
</style>
<header><h1>方块大战 · 技能与操作</h1>
<nav><a href="#compare">四屏对照</a><a href="#replay">技能回放</a><a href="#layout">遮挡复核</a><a href="#pages">其余页面</a></nav></header>
<p>${humanVersion(root)} · ${fp}　模拟器 ${shots.size} 张采样，未检出文字裁切。点图查看原尺寸。</p>
<nav><a href="design.png">完整设计稿 ↗</a><a href="overview.png">四屏实拍 ↗</a></nav>
<main id="compare">
${panels.map(([id, name, note], i) => `<section id="${id}"><h2><b>0${i+1}</b>${name}</h2><p>${note}</p>
<div class="grid"><figure><a class="ref" href="design.png"><img src="design.png" alt="${name}设计稿" style="left:${-100*(i%2)}%;top:${i>1?-100:0}%"></a><figcaption>图片模型设计稿</figcaption></figure>
${photo(id, '模拟器实拍')}</div></section>`).join('')}
<section id="replay"><h2>技能释放回放</h2>
<p>单人盘连续 8 帧，每 5 个模拟步采样一次。可暂停查看飞星和预览卡的距离。</p>
<div class="grid"><figure><a href="${motion[0]}" id="still"><img src="${motion[0]}" id="motion" alt="技能释放连续采样"></a>
<div class="flow"><button id="toggle">播放</button><button id="step">下一帧</button><span id="count">1 / 8</span></div></figure>
${photo('13-sustain', '接管持续')}</div>
<div class="grid three">${gallery([['02-locked','充能中'],['13-ready','挑战 AI · 充满'],['13-castAI','挑战 AI · 释放']])}</div></section>
<section id="layout"><h2>遮挡复核</h2><p>对照存取、下一块与下方的操作区。分工时只显示本人可用的键。</p>
<div class="grid">${gallery([['12-ai','挑战 AI · 已存取'],['versus-4','四人对抗'],['versus-5','五人对抗'],['versus-6','六人对抗'],['07-partner','六人合作'],['six-coop','六人合作'],['12-first','第一块'],['12-solo','单人对局']])}</div></section>
<section id="pages"><h2>更多 · 翻页与详情</h2><p>角色栏按当前技能配置排列。只有纳西妲可以使用，其余三个角色可看技能预告。</p>
<div class="grid">${gallery([['03-more','更多'],['10-detail','纳西妲 · 详情'],['10-role-2','刻晴'],['10-role-3','少女'],['10-role-4','甘雨'],['11-guide-1','旋转与消行'],['11-guide-2','存取与直落'],['11-guide-3','合作分工']])}</div></section>
</main><footer>由 qxqy/folio-review.mjs 生成 · 客户端模拟器采样，联机使用回放消息。<a href="#compare">回到对照</a></footer>
<script>
const frames=${JSON.stringify(motion)}
const frame = document.querySelector('#motion'), toggle=document.querySelector('#toggle')
let i=0, timer
function next(){
  i=(i+1)%frames.length
  document.querySelector('#still').href=frame.src=frames[i]
  document.querySelector('#count').textContent=(i+1)+' / '+frames.length
}
function setPlaying(on){
  clearInterval(timer)
  timer=on?setInterval(next,1000/6):null
  toggle.textContent=on?'暂停':'播放'
}
toggle.onclick=()=>setPlaying(!timer)
document.querySelector('#step').onclick=()=>{setPlaying(false);next()}
if(!matchMedia('(prefers-reduced-motion: reduce)').matches)setPlaying(true)
</script></html>`
writeFileSync(resolve(out,'index.html'),html)
console.log(humanVersion(root),fp,shots.size,'captures',resolve(out, 'index.html'))
