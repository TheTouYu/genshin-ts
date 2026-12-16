// Pair approved layouts with screenshots collected from a single source fingerprint.
import {readFileSync,writeFileSync,existsSync} from 'node:fs'
import {join,relative,resolve} from 'node:path'
import {moduleFingerprint} from './buildtag.mjs'
import {createRequire} from 'node:module'
import {fileURLToPath} from 'node:url'
import assert from 'node:assert/strict'
const root=fileURLToPath(new URL('../',import.meta.url)).replace(/[\\/]$/,'')
const out=resolve(process.argv[2]||'.scratch/q16')
const ref=resolve(process.argv[3]||'.scratch/ux-review-1216-01a27ed4/key-designs')
const {fp}=moduleFingerprint(root)
const frames=new Map()
for(const dir of ['shots','pair','six','crowd','crowdSync','demo']){
  const path=join(out,dir,'quick.json')
  if(!existsSync(path))continue
  const json=JSON.parse(readFileSync(path,'utf8'))
  assert.equal(json.fp,fp,'stale screenshots '+dir)
  for(const f of json.pictures){
    assert(!f.clipped.length)
    const path=join(out,dir,f.file)
    assert(existsSync(path))
    frames.set(f.file.split(/-(?:pc|mobile)-16-9/)[0],{...f,path})
  }
}
const images=[
  ['01-home','01-home','单人入口'],
  ['02-solo','02-locked','单人对局'],
  ['03-more','03-more','更多'],
  ['04-vote','04-vote','多人投票'],
  ['05-begin','05-align','第一块 · 移动手'],
  ['06-coop',frames.has('six-coop')?'six-coop':'06-coop','六人合作'],
  ['07-versus','07-partner','分队对抗 · 旋转手'],
  ['08-watch','08-watch','观战'],
  ['09-result','09-result','结算']
]
const link=path=>encodeURI(relative(out,path).replaceAll('\\','/')).replaceAll('#','%23')
const photo=(path,title)=>'<a rel="noopener" target="_blank" href="'+link(path)+'"><img src="'+link(path)+'" alt="'+title+'"></a>'
// Use the actual eight-seat screenshot, never a second render of the art data.
// Match the inner RGB samples to the sources, skipping the badge at lower right.
async function checkPortraits(frame){
  if(!frame)return ''
  const sim=process.env.QXQY_SIMULATOR||'H:/@home/h/miliastra-beyond-simulator'
  const {createCanvas,loadImage}=createRequire(resolve(sim,'studio/index.js'))('@napi-rs/canvas')
  const sample=(image,x=0,y=0,w=image.width)=>{
    const ctx=createCanvas(22,22).getContext('2d')
    ctx.drawImage(image,x,y,w,w,0,0,22,22)
    const pix=ctx.getImageData(0,0,22,22).data
    return Array.from(pix).filter((_,i)=>{
      const u=(i>>2)%22-10.5,v=Math.floor(i/88)-10.5
      return i%4!==3&&u*u+v*v<75&&!(u>3&&v>3)
    })
  }
  const labels=['纳西妲','刻晴','少女','甘雨','梦见月瑞希','钟离','胡桃','旅行者']
  const source=await Promise.all(labels.map(async(name,i)=>{
    const path=join(root,'art/quick/avatar-'+(i+1)+'.png')
    assert(readFileSync(path).equals(readFileSync(join(ref,'parts/avatar-'+(i+1)+'.png'))),name+' source changed')
    return {path,colors:sample(await loadImage(path))}
  }))
  const shot=await loadImage(frame.path)
  const items=[]
  for(let j=0;j<8;++j){
    const left=800+(j-3.5)*174-65,top=754-65
    const factor=shot.width/1600
    const rgb=sample(shot,left*factor,top*factor,130*factor)
    const errors=source.map(v=>v.colors.reduce((s,c,k)=>s+(c-rgb[k])**2,0)/rgb.length)
    const slot=errors.indexOf(Math.min(...errors))
    assert(!items[slot],'repeated closest match '+labels[slot])
    items[slot]='<figure><a href="'+link(source[slot].path)+'"><img src="'+link(source[slot].path)+'" alt="'+labels[slot]+'原图"></a><a href="'+link(frame.path)+'"><svg viewBox="'+left+' '+top+' 130 130"><image href="'+link(frame.path)+'" width="1600" height="900"/></svg></a><figcaption>'+labels[slot]+'</figcaption></figure>'
  }
  console.log('8 distinct portrait matches, 8 source images verified')
  return '<section id="faces"><h2>八张角色头像</h2><p>上排为设计页原图，下排截自同一张八人投票实拍。这里按素材顺序对齐，房间内按玩家分配。</p><div class="faces">'+items.join('')+'</div></section>'
}
const portraits=await checkPortraits(frames.get('04-eight'))
const pairs=images.map(([id,name,title],i)=>{
  const original=join(ref,id+'.png')
  const current=frames.get(name)
  assert(current&&existsSync(original),id)
  return '<section id="p'+i+'"><h2><b>0'+(i+1)+'</b>'+title+'<small>'+current.controls.toLocaleString('en-US')+' 个控件</small></h2><div><figure>'+photo(original,'设计稿')+'<figcaption>设计稿 04.1</figcaption></figure><figure>'+photo(current.path,title)+'<figcaption>模拟器实拍 · '+(current.file.includes('-pc-')?'电脑':'手机')+' 16∶9</figcaption></figure></div></section>'
}).join('')
const motion=[...frames.entries()].filter(([name])=>name.startsWith('demo-')).map(([,f])=>link(f.path))
const labels={
  '05-open':'单人首块 · 旋转提示','05-clear':'首次四消','02-solo':'新局 · 尚未存取','02-charge':'技能满充能',
  '03-ai':'挑战 AI','09-local':'单人结算','05-action':'移动手 · 等待旋转','05-rotate':'旋转手 · 单独操作',
  '06-action':'双人合作 · 移动手','06-rotate':'双人合作 · 旋转手','09-pair':'双人结算','07-six':'分队对抗 · 移动手',
  '04-eight':'八人投票','06-coop':'六人合作 · 开局','versus-4':'四人对抗','versus-5':'五人对抗','versus-6':'六人对抗'
}
const extra=[...frames.entries()].filter(([name])=>!name.startsWith('demo-')&&!images.some(([,k])=>k===name))
  .map(([k,f])=>'<figure>'+photo(f.path,labels[k]||k)+'<figcaption>'+(labels[k]||k)+'</figcaption></figure>').join('')
const html=`<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>方块大战 · 拟合对照</title>
<style>
*{box-sizing:border-box}body{margin:0 auto;padding:3vw 3vw 6vw;max-width:1960px;font:16px/1.6 "Microsoft Yahei",sans-serif;background:#f6f5ed;color:#173f40}
h1{margin:0;font-size:clamp(30px,4vw,52px);letter-spacing:-.04em}p{margin:5px 0 22px;color:#506665}
header{display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap}
button{font:inherit;cursor:pointer;min-width:9em;border:1px solid #017768;background:#007667;color:#fff;border-radius:24px;padding:.5em 1em}
section{border-top:1px solid #cfd8cb;margin:0 0 1.9em}h2{display:flex;align-items:baseline;gap:.65em;font-size:22px;margin:.9em 0 .6em}
b{font-size:.8em;color:#9a651c}small{margin-left:auto;font-size:14px;color:#55716a;font-weight:400}
div{display:grid;gap:1.35vw;grid-template-columns:repeat(2,minmax(0,1fr))}figure{margin:0}
img{display:block;width:100%;aspect-ratio:16/9;border-radius:12px;object-fit:cover}figcaption{margin-top:.4em;color:#55716a;font-size:14px}
body.only section figure:first-child{display:none}body.only section div{grid-template-columns:1fr}
body .faces,body.only section div.faces{grid-template-columns:repeat(8,minmax(0,1fr));text-align:center}
.faces img,.faces svg{width:min(100%,94px);display:block;aspect-ratio:1;margin:8px auto;border-radius:50%}
body.only .faces figure:first-child{display:block}
@media(max-width:680px){body .faces,body.only section div.faces{grid-template-columns:repeat(4,minmax(0,1fr))}}
@media(max-width:800px){div{grid-template-columns:1fr}h2{font-size:19px}small{font-size:12px}}
</style><header><h1>方块大战 · 拟合对照</h1><button id="toggle">只看实拍</button></header>
<p>客户端 v7.01　·　${fp}　·　点图片查看原尺寸。房间和最终比分由模拟消息提供。方块外圈微光待接入。　<a href="#faces">核对八张头像</a>　<a href="#replay">双 AI 连拍</a></p>
${pairs}
${portraits}
${motion.length?'<h2>首页双 AI · 连续采样</h2><p>每隔 4 帧取一张模拟器画面，点击可暂停或继续。完整音效在试玩里体验。</p><img id="replay" alt="首页双 AI 对打连拍" style="max-width:920px;cursor:pointer" src="'+motion[0]+'">':''}
<script>const frames16=${JSON.stringify(motion)},replay=document.getElementById('replay')
if(replay){let i=0,active=!matchMedia('(prefers-reduced-motion: reduce)').matches
replay.onclick=()=>active=!active
setInterval(()=>{if(active&&replay.getBoundingClientRect().top<innerHeight&&replay.getBoundingClientRect().bottom>0)replay.src=frames16[++i%frames16.length]},170)}</script>
<h2>其他实拍</h2><div>${extra}</div>
<script>document.querySelector('button').onclick=function(){this.textContent=document.body.classList.toggle('only')?'对照设计稿':'只看实拍'}</script></html>`
writeFileSync(join(out,'index.html'),html)
console.log('review',fp,frames.size,'frames,',images.length,'matches')
