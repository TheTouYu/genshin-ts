// Compare current Studio captures with a complete, separately saved reference run.
import {readFileSync, writeFileSync, existsSync} from 'node:fs'
import {resolve, relative, sep} from 'node:path'
import {fileURLToPath} from 'node:url'
import assert from 'node:assert/strict'
import {assess} from './fit-quality.mjs'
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
assert(total<=3000 && !/art switch \S+ new=[1-9]/.test(log))
assert(read(resolve(out,'rewards.log')).includes('art ready sheets='+groups+' cells='+cells))
const pairs=[
  ['solo/01-home','单人入口'],['six/04-eight','八人投票'],['solo/02-solo','单人对局'],
  ['folio/10-roster','角色技能'],['switch/home','超宽屏入口','pc-21-9'],
  ['demo/demo-30','首页演示'],['solo/03-more','更多'],['solo/03-ai','挑战 AI'],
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
const demo=cur.has('rewards/14-exhibition-mobile-16-9')?['exhibition','首页元素反应']:['stone','银蓝石块 · 四行缺口']
const awards=[['silver','四行归元 · 星银'],['bronze','小草神的援手 · 辉铜'],['gold','提瓦特之巅 · 耀金'],demo].map(([tag,title])=>{
  const p=cur.get('rewards/14-'+tag+'-mobile-16-9')
  return `<a target="_blank" href="${p.src}"><img src="${p.src}" alt="${title}">${title} ↗</a>`
})
const baseline=existsSync(resolve(before,'final-six','quick.json'))?'final-':''
const previous=await assess(before,resolve(root,'art/quick'),baseline)
const current=await assess(out,resolve(root,'art/quick'))
const labels=['纳西妲','刻晴','少女','甘雨','梦见月瑞希','钟离','胡桃','旅行者']
const crops=(frames,report,id)=>{
  const shot=frames.get('six/04-eight-mobile-16-9')
  const left=report.centers[report.slots[id]]-65.4
  return `<a href="${shot.src}" target="_blank"><svg role="img" aria-label="${labels[id]}投票截图" viewBox="${left} 688.6 130.8 130.8"><image href="${shot.src}" width="1600" height="900"/></svg></a>`
}
const faces=labels.map((v,i)=>{
  const src=png(resolve(root,'art/quick/avatar-'+(i+1)+'.png'))
  return `<figure><figcaption>${v}</figcaption><a href="${src}" target="_blank"><img src="${src}" alt="${v}原稿"></a>${crops(old,previous,i)}${crops(cur,current,i)}</figure>`
}).join('')
const measures={scene:'单人对局背景',title:'封面标题',left:'左侧脸部',right:'右侧脸部',sides:'封面两侧整体',coop:'合作插画',coopFaces:'合作卡脸部',versus:'对抗插画',versusFaces:'对抗卡脸部',faces:'八人头像'}
const metrics=Object.entries(measures).map(([key,label])=>{
  const a=previous.scores[key],b=current.scores[key]
  return `<tr><td>${label}</td><td>${a.toFixed(2)}</td><td>${b.toFixed(2)}</td><td class="${b<=a?'better':'worse'}">${b>a?'+':''}${(b-a).toFixed(2)}</td></tr>`
}).join('')
writeFileSync(resolve(out,'quality.json'),JSON.stringify({fp,total,previous,current},null,2)+'\n')
const audit=existsSync(resolve(before,'switch.log'))?read(resolve(before,'switch.log')).match(/art ready sheets=(\d+) cells=(\d+)/):null
const title=audit?fmt(+audit[1]+ +audit[2])+' → '+fmt(total):fmt(total)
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
figure{margin:0;text-align:center}figcaption{font-size:14px;white-space:nowrap}.faces{display:grid;grid-template-columns:repeat(8,1fr);gap:16px}
.faces a{display:block;margin:10px auto 0;max-width:110px}.faces svg{display:block;width:100%;border-radius:50%}
table{width:100%;border-collapse:collapse;font-variant-numeric:tabular-nums}td,th{padding:.45em;text-align:right;border-bottom:1px solid #143f3924}td:first-child,th:first-child{text-align:left}
.better{color:#08745c}.worse{color:#a35222}i:after{content:'↔';position:absolute;top:47%;left:-20px;width:40px;height:40px;border-radius:50%;font:24px/39px system-ui;text-align:center;background:#fffced;color:#005949;box-shadow:0 0 8px #06392f40}
.frame[style*="--split:0%"] i,.frame[data-edge] i{visibility:hidden}
@media(max-width:760px){.faces{grid-template-columns:repeat(4,1fr);gap:10px}body{font-size:14px}figcaption{font-size:12px}footer{font-size:12px}}
</style>
<strong>方块大战　/　${version}　·　模拟器画质对照</strong>
<h1>常驻美术　${title}</h1>
<p>${fmt(+cells)} 个图元和 ${groups} 个容器，含八个头像与宽屏补景。每张图下方的控件数还包括棋盘、按钮和当时的特效。</p>
<nav><a href="#p0">首页</a><a href="#p2">单人实战</a><a href="#p1">八人投票</a><a href="#portraits">八张头像</a><a href="#measure">误差</a><a href="#rewards">成就与演示</a><a href="#p3">角色技能</a><a href="#p4">宽屏</a><a href="#p9">六人合作</a></nav>
<hr><p>默认显示新版。按住图片左右滑动，左侧为旧版，右侧为新版。点击控件数查看原尺寸。</p>
${panels[2]}
<p>对局背景取 ${current.landscape.windows} 处无遮挡区域，共 ${fmt(current.landscape.pixels)} 个像素。与<a href="${png(resolve(root,'art/quick/sumeru.png'))}">背景原稿</a>按相同取景比较，相隔 10 像素的颜色变化与原稿的相关度从 ${previous.landscape.alignment} 变为 ${current.landscape.alignment}，越接近 1 越一致。</p>
${panels[0]}${panels[1]}
<section id="portraits"><h2>八人投票 · 头像细节</h2><p>每列从上到下依次为素材原图、旧版、新版。按截图中的实际配色匹配头像，避开右下角的状态徽章。</p><div class="faces">${faces}</div></section>
<section id="measure"><h2>和设计原图的差距</h2><p>两版使用相同采样位置。RGB 均方根误差越低，像素颜色越接近原图。脸部也计入对应的整幅区域，不能把各行相加。这个数值只能辅助看图。</p>
<table><thead><tr><th>区域</th><th>旧版</th><th>新版</th><th>变化</th></tr></thead><tbody>${metrics}</tbody></table></section>
${panels.slice(3).join('')}
<section id="rewards"><header><h2>成就与演示</h2><a href="${png(resolve(root,'art/quick/rewards.png'))}" target="_blank">图片模型设计稿 ↗</a></header>
<p>手机 16∶9。前三张用模拟服务器回执展示三种稀有度，最后一张来自首页双 AI 对战。</p>
<div class="gallery">${awards.join('')}</div></section>
<small>旧版 ${old.values().next().value.fp}　·　新版 ${fp}　·　共校验 ${cur.size} 张新版原图，未检出文字裁切。模拟器控件数量无法代替实机帧率测试。</small>
<script>for(const el of document.querySelectorAll('.frame')){
const slider=el.querySelector('input'),button=el.nextElementSibling.querySelector('button')
slider.oninput=()=>{el.toggleAttribute('data-edge',+slider.value===0||+slider.value===100);el.style.setProperty('--split',slider.value+'%');button.textContent=+slider.value?'只看新版':'对半看'}
button.onclick=()=>{slider.value=+slider.value?0:50;slider.oninput()}
}</script></html>`
writeFileSync(resolve(out,'index.html'),html)
console.log(version,fp,cur.size,'captures',total,'resident controls',panels.length,'comparisons')
