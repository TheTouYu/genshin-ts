// @status: active (2026-12-25; self-contained Chinese game maker and review)
import {portableGame,textZip} from '../../../../frameworks/qxqy-ui/tooling/portable-game.mjs'
import {recording} from './record.mjs'
import {comparison} from './compare.mjs'
const $=id=>document.getElementById(id)
const {stock,samples,measurements,notes,chapters,frames,batches,images,reference}=JSON.parse($('kit').textContent)
const all=sel=>[...document.querySelectorAll(sel)]
const scene={sea:'海港',forest:'森林'},type={route:'旋转连通',flip:'十字翻灯'}
const labels=b=>scene[b.world]+' · '+type[b.kind]
const press=(b,v)=>b.setAttribute('aria-pressed',String(v))
function download(blob,name){
  const a=document.createElement('a'),url=URL.createObjectURL(blob)
  a.download=name
  a.href=url
  document.body.appendChild(a);a.click();a.remove()
  setTimeout(()=>URL.revokeObjectURL(url),60000)
}
function tab(){
  const name=['make','review','compare','proof'].find(k=>'#'+k===location.hash)||'make'
  if(name!=='make')log.stop()
  document.body.classList.remove('theater')
  expand(false)
  for(const p of all('.page'))p.hidden=p.id!==name
  for(const a of all('nav a')){
    if(a.hash==='#'+name)a.setAttribute('aria-current','page')
    else a.removeAttribute('aria-current')
  }
  if(name==='proof')gallery()
  if(name==='compare')compare()
  window.scrollTo(0,0)
}
window.addEventListener('hashchange',tab)
function expand(v){
  document.body.classList.toggle('theater',v)
  $('expand').textContent=v?'缩回预览 ↙':'放大试玩 ↗'
  press($('expand'),v)
}
$('expand').onclick=()=>expand(!document.body.classList.contains('theater'))
window.addEventListener('keydown',e=>{if(e.key==='Escape')expand(false)})

function icon(s){
  const sky=s.world==='sea'?'#b7e2ea':'#f1cfdf',ink=s.world==='sea'?'#13586b':'#863959'
  const motif=s.kind==='route'?'<path fill="none" d="M6 20h12V8m0 12h12M18 20v9" stroke-linecap="round" stroke-width="4" stroke="'+ink+'"/><circle cx="18" cy="20" r="5" fill="#fff5cb" stroke="'+ink+'" stroke-width="2"/>':
    '<g fill="'+ink+'"><circle cx="18" cy="10" r="6"/><circle cx="18" cy="26" r="6"/><circle cx="10" cy="18" r="6"/><circle cx="26" cy="18" r="6"/></g><circle cx="18" cy="18" r="5" fill="#ffeaa1"/>'
  return '<svg viewBox="0 0 36 36" aria-hidden="true"><rect width="36" height="36" rx="9" fill="'+sky+'"/>'+motif+'</svg>'
}
let live,chosen=0,serial=0
const log=recording({current:()=>live,download})
function sync(){
  const changed=!live||live.brief.prompt!==$('sentence').value.trim().normalize('NFC')
  $('html').disabled=$('zip').disabled=changed
  $('go').lastChild.textContent=changed?'生成并试玩':'按原句再生成'
  for(const [i,b] of all('#presets button').entries())press(b,samples[i].prompt===$('sentence').value.trim())
  $('result').textContent=changed?'提交新句后，这里会切换到你的游戏。':live.brief.action
}
async function launch(text){
  const ticket=++serial
  $('sentence').value=text
  $('error').hidden=true
  sync()
  try{
    const g=await portableGame(stock,text)
    if(ticket!==serial)return
    log.stop()
    live=g
    log.sync()
    $('name').textContent=g.brief.title
    $('variant').textContent=labels(g.brief)
    $('game').title='试玩 '+g.brief.title
    $('game').dataset.fingerprint=g.fp
    $('game').srcdoc=g.files['index.html']
    $('preview').dataset.game=g.brief.kind
    sync()
    if(ticket>1&&window.matchMedia('(max-width:900px)').matches)$('preview').scrollIntoView({block:'nearest'})
  }catch(e){
    if(ticket!==serial)return
    $('error').textContent=e.message
    $('error').hidden=false
  }
}
for(const [i,s] of samples.entries()){
  const b=document.createElement('button')
  b.type='button'
  b.innerHTML=icon(s)
  const title=document.createElement('span'),sub=document.createElement('small')
  title.textContent=s.title
  sub.textContent=labels(s)
  title.append(sub)
  b.append(title)
  b.onclick=()=>{chosen=i;launch(s.prompt)}
  $('presets').append(b)
}
$('form').onsubmit=e=>{e.preventDefault();launch($('sentence').value)}
$('sentence').oninput=()=>{serial++;$('error').hidden=true;sync()}
$('sentence').addEventListener('keydown',e=>{
  if(e.key==='Enter'&&!e.isComposing){e.preventDefault();$('form').requestSubmit()}
})
$('reset').onclick=()=>launch(samples[chosen].prompt)
$('html').onclick=()=>download(new Blob([live.files['index.html']],{type:'text/html;charset=utf-8'}),live.brief.title+'-'+live.fp+'.html')
$('zip').onclick=()=>download(textZip(live.files),live.brief.title+'-'+live.fp+'.zip')
$('brief').onclick=()=>download(new Blob([notes['one-line.md']],{type:'text/markdown;charset=utf-8'}),'一句话制作任务.md')
$('notes').onclick=()=>download(textZip(notes),'review-3.0.zip')

const cases=[
  {title:'明明满血，为什么输？',before:'第 16 块，已救回 13 / 14 颗星，能量正好 40。潮水将岩层继续往上推。你会把爆发留到下一块吗？',
   time:'29.4',op:'按 Q 释放爆发',hp:[1000,1000],
   explain:['剩下整条血也会输。涨潮把岩层推到了顶端。','能量由 40 降为 0。先处理眼前的危险，沿用原操作，撑过了原本会失败的一拍。'],
   later:['下一次先看水位和最高一列。','再让原策略重新选落点，第 17 块胜，14 星，剩 650 点生命。']},
  {title:'挪一格，能救回这盘吗？',before:'第 33 块，已救回 11 / 14 颗星。当前瞄准第 5 列，马上要落定了。现在只给一手。',time:'60.3',op:'按 D 右移一格',hp:[0,330],
   explain:['瞄准仍在第 5 列。潮水耗尽了生命。','瞄准从第 5 列变为第 6 列。维持原来的后续按键，生命还剩 330。'],
   later:['下一次先比较两列落点。','再让原策略重新选择，第 38 块胜，14 星，剩 724 点生命。']},
]
let current=0
function showCase(i,alt){
  current=i
  const c=cases[i],h=c.hp[alt]
  for(const b of all('#seeds button'))press(b,+b.dataset.seed===i)
  press($('wait'),alt===0);press($('change'),alt===1)
  $('caseTitle').textContent=c.title
  $('caseIntro').textContent=c.before
  $('change').textContent=c.op
  $('switchNote').textContent=c.time+' 秒　/　'+(alt?c.op:'同样等 0.1 秒')
  $('caseState').textContent=(alt?'存活':'失败')+'　'+h+' 血'
  $('hp').style.width=h/10+'%'
  $('caseExplain').textContent=c.explain[alt]
  $('caseAfter').textContent=c.later[alt]
}
for(const b of all('#seeds button'))b.onclick=()=>showCase(+b.dataset.seed,0)
$('wait').onclick=()=>showCase(current,0)
$('change').onclick=()=>showCase(current,1)
showCase(0,0)
for(const [title,detail] of [
  ['玩法先过“撤掉它”这一关','原局、原步数、原操作。只关掉双机关，旧解法就会失效。前两关故意不放机关，先教基础动作。'],
  ['整幅构图，实战里看','先给棋盘和操作让出空间。灯塔与鳐鱼、林鹿与灯屋留在两侧。最后用最挤的一关检查手机上的字和按钮。'],
  ['动画讲清谁改变了谁','点格子先响应，再让光向外传播。输入、变化和收尾分开看。重复的状态更新不能把同一次声音再播一遍。'],
  ['等别人的时候也有事做','队友可以给下一手标记一个位置，不抢操作权。对决双方有相同回应机会，迟到者只看局。'],
  ['让改一处更快','共操反馈先查四个逻辑用例和两组回放。交付再补齐适用范围。网页可玩后，完整验证继续进行。'],
  ['让错误变成下一次检查','记录第一次误解发生在哪一步。先让旧错误重现，修完再跑原场景。另一款也能复用时，才改公共工具。']
]){
  const block=document.createElement('section'),h=document.createElement('h3'),p=document.createElement('p')
  h.textContent=title;p.textContent=detail;block.append(h,p);$('advice').append(block)
}
for(const [id,entry] of chapters.entries()){
  const o=new Option(entry.title,String(id))
  $('chapter').append(o)
}
function readChapter(i){
  $('chapter').value=String(i)
  $('article').innerHTML=chapters[i].html
  $('reader').scrollTop=0
}
$('read').onclick=()=>{$('reader').showModal();readChapter(0)}
$('chapter').onchange=()=>readChapter(+$('chapter').value)
$('article').onclick=e=>{
  const link=e.target.closest('[data-read]')
  if(link){e.preventDefault();readChapter(+link.dataset.read)}
}
for(const b of all('[data-close]'))b.onclick=()=>b.closest('dialog').close()

let sample=0,pic=0
function gallery(){
  const s=samples[sample],f=frames[pic]
  $('shot').src=images[f.images[sample]]
  $('shot').alt=s.title+' · '+f.title
  $('shotCaption').textContent=(reference.rebuilt?'重新采集　':'')+f.origin+'　/　'+s.fp+'　·　'+f.caption
  for(const [i,b] of all('#frameTabs button').entries())press(b,i===pic)
  for(const b of all('#gallerytabs button'))press(b,+b.dataset.sample===sample)
}
for(const b of all('#gallerytabs button'))b.onclick=()=>{sample=+b.dataset.sample;gallery()}
for(const [i,f] of frames.entries()){
  const b=document.createElement('button')
  b.textContent=f.title
  b.onclick=()=>{pic=i;gallery()}
  $('frameTabs').append(b)
}
const zoom=el=>{$('full').src=el.src;$('full').alt=el.alt;$('photo').showModal()}
$('largeShot').onclick=()=>zoom($('shot'))
const compare=comparison({download,zoom,images,reference,samples:samples.slice(0,2)})
function tableRow(t,...items){
  const tr=document.createElement('tr')
  for(const value of items){
    const cell=document.createElement(t);cell.textContent=value;tr.append(cell)
  }
  return tr
}
const historyData=measurements.history
for(const [k,v] of [
  ['主会话 / 子会话',historyData.roots+' / '+(historyData.sources-historyData.roots)],
  ['用户输入',historyData.users],['已核逻辑用例',batches.l0.passed],['完整回放组',batches.full.suites],
  ['回放画面',batches.full.pictures],['另验现场画面',batches.style.length]
]){
  const d=document.createElement('div'),n=document.createElement('strong')
  d.textContent=k;n.textContent=v;d.append(n);$('stats').append(d)
}
const table=document.createElement('table')
table.append(tableRow('th','游戏','场景与玩法','可玩','全部测试','双画布输入','三窗状态','Lua 指纹'))
for(const s of samples)table.append(tableRow('td',s.title,labels(s),(s.webReadyMs/1000).toFixed(3)+' 秒',(s.totalMs/1000).toFixed(3)+' 秒',s.checks.simulator.inputs,s.checks.browser.states,s.fp))
$('records').append(table)
tab()
launch(samples[0].prompt)
