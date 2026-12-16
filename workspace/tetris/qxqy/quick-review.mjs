// Pair approved layouts with screenshots collected from a single source fingerprint.
import {readFileSync,writeFileSync,existsSync} from 'node:fs'
import {join,relative,resolve} from 'node:path'
import {moduleFingerprint} from './buildtag.mjs'
import {fileURLToPath} from 'node:url'
import assert from 'node:assert/strict'
const root=fileURLToPath(new URL('../',import.meta.url)).replace(/[\\/]$/,'')
const out=resolve(process.argv[2]||'.scratch/q15')
const ref=resolve(process.argv[3]||'.scratch/ux-review-1216-01a27ed4/key-designs')
const {fp}=moduleFingerprint(root)
const frames=new Map()
for(const dir of ['shots','pair','crowd']){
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
  ['05-begin','05-rotate','第一块 · 旋转手'],
  ['06-coop',frames.has('six-coop')?'six-coop':'06-coop','六人合作'],
  ['07-versus','07-partner','分队对抗 · 旋转手'],
  ['08-watch','08-watch','观战'],
  ['09-result','09-result','结算']
]
const link=path=>encodeURI(relative(out,path).replaceAll('\\','/')).replaceAll('#','%23')
const photo=(path,title)=>'<a rel="noopener" target="_blank" href="'+link(path)+'"><img src="'+link(path)+'" alt="'+title+'"></a>'
const pairs=images.map(([id,name,title],i)=>{
  const original=join(ref,id+'.png')
  const current=frames.get(name)
  assert(current&&existsSync(original),id)
  return '<section id="p'+i+'"><h2><b>0'+(i+1)+'</b>'+title+'<small>'+current.controls.toLocaleString('en-US')+' 个控件</small></h2><div><figure>'+photo(original,'设计稿')+'<figcaption>设计稿 04.1</figcaption></figure><figure>'+photo(current.path,title)+'<figcaption>模拟器实拍 · '+(current.file.includes('-pc-')?'电脑':'手机')+' 16∶9</figcaption></figure></div></section>'
}).join('')
const extra=[...frames.entries()].filter(([name])=>!images.some(([,k])=>k===name))
  .map(([k,f])=>'<figure>'+photo(f.path,k)+'<figcaption>'+k+'</figcaption></figure>').join('')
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
@media(max-width:800px){div{grid-template-columns:1fr}h2{font-size:19px}small{font-size:12px}}
</style><header><h1>方块大战 · 拟合对照</h1><button id="toggle">只看实拍</button></header>
<p>客户端 v7.00　·　${fp}　·　点图片查看原尺寸。多人回放使用模拟房间快照。五个头像位暂用元素徽记。</p>
${pairs}<h2>其他实拍</h2><div>${extra}</div>
<script>document.querySelector('button').onclick=function(){this.textContent=document.body.classList.toggle('only')?'对照设计稿':'只看实拍'}</script></html>`
writeFileSync(join(out,'index.html'),html)
console.log('review',fp,frames.size,'frames,',images.length,'matches')
