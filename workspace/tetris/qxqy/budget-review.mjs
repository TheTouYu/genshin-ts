// Compare current Studio captures with a complete, separately saved reference run.
import {readFileSync, writeFileSync, existsSync} from 'node:fs'
import {resolve, relative, sep} from 'node:path'
import {fileURLToPath} from 'node:url'
import assert from 'node:assert/strict'
import {moduleFingerprint, humanVersion} from './buildtag.mjs'

const root=fileURLToPath(new URL('../',import.meta.url))
const out=resolve(process.argv[2]||'.scratch/q19')
const before=resolve(process.argv[3]||'.scratch/q18')
const {fp}=moduleFingerprint(root)
const version=humanVersion(root)
const png=p=>relative(out,p).split(sep).join('/')
const fmt=n=>n.toLocaleString('en-US')
const read=p=>readFileSync(p,'utf8')
const shots=(dir,ref)=>{
  const all=new Map()
  for(const k of ['solo','six','multi','switch','folio','demo','keys','crowd',...(ref?[]:['rewards'])]){
    const folder=resolve(dir,ref&&existsSync(resolve(dir,'final-'+k,'quick.json'))?'final-'+k:k)
    const data=JSON.parse(read(resolve(folder,'quick.json')))
    if(!ref)assert.equal(data.fp,fp,'rebuild '+k)
    for(const p of data.pictures){
      const file=resolve(folder,p.file)
      const id=k+'/'+p.file.slice(0,-4)
      assert(existsSync(file)&&!all.has(id),file)
      assert.deepEqual(p.clipped,[],id)
      assert.equal(p.fp,data.fp,id)
      all.set(id,{src:png(file),fp:p.fp,count:fmt(p.controls)})
    }
  }
  assert.equal(new Set([...all.values()].map(p=>p.fp)).size,1,'mixed versions')
  return all
}
const cur=shots(out,false),old=shots(before,true)
const log=read(resolve(out,'switch.log'))
const [,groups,cells]=log.match(/art ready sheets=(\d+) cells=(\d+)/)
const total=+groups + +cells
assert(total<=10000 && !/art switch \S+ new=[1-9]/.test(log))
assert(read(resolve(out,'rewards.log')).includes('art ready sheets='+groups+' cells='+cells))
const pairs=[
  ['solo/01-home','单人入口'],['six/04-eight','八人投票'],['solo/02-solo','单人对局'],
  ['folio/10-roster','角色技能'],['switch/home','超宽屏入口','pc-21-9'],
  ['demo/demo-30','石块与障碍行'],['solo/03-more','更多'],['solo/03-ai','挑战 AI'],
  ['multi/05-rotate','双人首块','pc-16-9'],['crowd/six-coop','六人合作'],
  ['crowd/versus-6','六人对抗','pc-16-9'],['keys/13-castAI','技能释放','pc-16-9']
]
const panels=pairs.map(([name,title,size='mobile-16-9'],i)=>{
  const key=name+'-'+size
  const a=old.get(key),b=cur.get(key)
  assert(a&&b,key)
  const label=size.replace('mobile','手机').replace('pc','电脑').replace('-',' ').replace('-', '∶')
  return `<section id="p${i}"><header><h2>${title}</h2><span>${label}</span></header>
  <div class="frame" style="--split:0%"><img loading="lazy" src="${b.src}" alt="新版${title}">
    <img loading="lazy" class="old" src="${a.src}" alt="旧版${title}">
    <i></i><input aria-label="滑动比较${title}" type="range" min="0" max="100" value="0"></div>
  <footer><a href="${a.src}" target="_blank">旧版 · ${a.count} 个控件 ↗</a><button>对半看</button><a href="${b.src}" target="_blank">新版 · ${b.count} 个控件 ↗</a></footer></section>`
})
const awards=[['silver','四行归元 · 星银'],['bronze','小草神的援手 · 辉铜'],['gold','提瓦特之巅 · 耀金'],['stone','银蓝石块 · 四行缺口']].map(([tag,title])=>{
  const p=cur.get('rewards/14-'+tag+'-mobile-16-9')
  return `<a target="_blank" href="${p.src}"><img src="${p.src}" alt="${title}">${title} ↗</a>`
})
const html=`<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>方块大战 · ${version} 画质对照</title><style>
*{box-sizing:border-box}body{background:#f7f6ef;color:#143f39;margin:0 auto;max-width:1340px;padding:32px 3vw 80px;font:16px/1.6 "Microsoft YaHei",sans-serif}
a{color:#087062;text-decoration:none}a:hover{text-decoration:underline}p,span,small{color:#526964}
h1{font-size:clamp(25px,4vw,44px);letter-spacing:.025em;margin:8px 0}h2{font-size:21px;margin:0}
nav,footer,header{display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap}
nav{justify-content:flex-start;gap:8px 26px}section{padding-top:28px}header{padding:10px 0}footer{font-size:14px;margin-top:8px}
button{font:inherit;border:1px solid #b8914a;background:#fffced;color:#90550e;border-radius:24px;padding:4px 19px;cursor:pointer}
img{display:block;width:100%}.frame{position:relative;overflow:hidden;border-radius:15px;background:#e0eee8}
.old,.frame input,i{position:absolute;inset:0}.old{clip-path:inset(0 calc(100% - var(--split)) 0 0)}
i{left:var(--split);width:2px;background:#fffceb;box-shadow:0 0 6px #175951}
.frame input{margin:0;width:100%;height:100%;opacity:0;cursor:ew-resize}.frame:focus-within{outline:3px solid #b98525}
.gallery{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(410px,100%),1fr));gap:16px}.gallery img{border-radius:12px;margin-bottom:5px}
strong{color:#99600e}small{display:block;margin-top:28px}hr{border:0;border-top:1px solid #d8d6c7;margin:28px 0 0}
</style>
<strong>方块大战　/　${version}　·　模拟器画质对照</strong>
<h1>常驻美术共 ${fmt(total)} 个控件</h1>
<p>${fmt(+cells)} 个图元和 ${groups} 个容器，含八个头像与宽屏补景。每张图下方的控件数还包括棋盘、按钮和当时的特效。</p>
<nav><a href="#p0">首页</a><a href="#rewards">成就与石块</a><a href="#p1">八人投票</a><a href="#p3">角色技能</a><a href="#p4">宽屏</a><a href="#p9">六人合作</a></nav>
<hr><p>默认显示新版。按住图片左右滑动，左侧为旧版，右侧为新版。点击控件数查看原尺寸。</p>
${panels[0]}
<section id="rewards"><header><h2>成就与石块</h2><a href="${png(resolve(root,'art/quick/rewards.png'))}" target="_blank">图片模型设计稿 ↗</a></header>
<p>手机 16∶9。模拟服务器回执，依次展示三种稀有度。石块来自首页双 AI 实际对战。</p>
<div class="gallery">${awards.join('')}</div></section>${panels.slice(1).join('')}
<small>旧版 ${old.values().next().value.fp}　·　新版 ${fp}　·　共校验 ${cur.size} 张新版原图，未检出文字裁切。模拟器控件数量无法代替实机帧率测试。</small>
<script>for(const el of document.querySelectorAll('.frame')){
const slider=el.querySelector('input'),button=el.nextElementSibling.querySelector('button')
slider.oninput=()=>{el.style.setProperty('--split',slider.value+'%');button.textContent=+slider.value?'只看新版':'对半看'}
button.onclick=()=>{slider.value=+slider.value?0:50;slider.oninput()}
}</script></html>`
writeFileSync(resolve(out,'index.html'),html)
console.log(version,fp,cur.size,'captures',total,'resident controls',panels.length,'comparisons')
