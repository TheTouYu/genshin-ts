// @status: active (2026-12-25; self-contained Chinese game maker and review)
import {portableGame,textZip} from '../../../../frameworks/qxqy-ui/tooling/portable-game.mjs'
import {recording} from './record.mjs'
import {comparison} from './compare.mjs'
import {customTask} from './brief.mjs'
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
  $('custom').disabled=!$('sentence').value.trim()
  $('handoff').hidden=true
  if(live)$('variant').textContent=(changed?'上次预览 · ':'')+labels(live.brief)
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
    $('game').title='试玩 '+g.brief.title
    $('game').dataset.fingerprint=g.fp
    $('game').srcdoc=g.files['index.html']
    $('preview').dataset.game=g.brief.kind
    sync()
    if(ticket>1&&window.matchMedia('(max-width:900px)').matches)$('preview').scrollIntoView({block:'nearest'})
  }catch(e){
    if(ticket!==serial)return
    $('error').textContent=e.message.includes('game-from-scratch')?'这句需要单独设计。点「保存定制任务书」保留原句、首局方案和验收要求。':e.message
    $('error').hidden=false
    $('result').textContent=live?'仍在预览《'+live.brief.title+'》。当前创意尚未生成，原句可保存到定制任务书。':'当前创意尚未生成。'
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
$('custom').onclick=()=>{
  try{
    const text=customTask($('sentence').value,notes['one-line.md'])
    download(new Blob([text],{type:'text/markdown;charset=utf-8'}),'定制游戏制作任务.md')
    $('handoff').textContent='已请求下载。将文件交给制作代理即可沿用原句和复测方案。未发送到外部。'
  }catch(e){$('handoff').textContent=e.message}
  $('handoff').hidden=false
}
$('html').onclick=()=>download(new Blob([live.files['index.html']],{type:'text/html;charset=utf-8'}),live.brief.title+'-'+live.fp+'.html')
$('zip').onclick=()=>download(textZip(live.files),live.brief.title+'-'+live.fp+'.zip')
$('brief').onclick=()=>download(new Blob([notes['one-line.md']],{type:'text/markdown;charset=utf-8'}),'一句话制作任务.md')
$('notes').onclick=()=>download(textZip(notes),'review-3.0.zip')

const decisions=JSON.parse(notes['decisions.json']).rows
const facts=[
  {title:'明明满血，为什么输？',intro:'再过一块，岩层要上涨两行。你会把爆发留到下一块吗？',
    wait:'虽然还有整条血，第 7、8 列顶部只有 0 和 1 行空间。潮水抬高两行，岩层触顶。',
    Q:'爆发清出了空间。第 7、8 列顶部现在空出 7 和 2 行，避开这次涨潮。',
    D:'这次右移没有移开，瞄准仍在第 5 列。第 7 列已经顶满，涨潮后仍输。',
    W:'准星转到了第 6 列，高处的岩层没有清掉。满血也扛不住这次涨潮。'},
  {title:'准星相同，结果相同吗？',intro:'马上直落。第 5 列只空出三行。下一块还有地方进场吗？',
    wait:'下一块入场受阻，触顶一次扣完了 330 点生命。此时仍是第 11 潮，没有发生新的潮伤。',
    Q:'只有 14 点能量，爆发需要 40 点。没能清出空间，下一块入场受阻，扣完了 330 点生命。',
    D:'瞄准第 6 列，整块移到了第 6、7 列，还能下落 5 行。下一块得以进场。',
    W:'也瞄准第 6 列，但左侧仍占着第 5 列，能下落 0 行。下一块进不来，触顶扣完了 330 点生命。'}
]
let current=0
function showCase(i,key){
  current=i
  const c=facts[i],r=decisions.find(d=>d.seed===i+5&&d.key===key),safe=r.status==='play'
  for(const b of all('#seeds button'))press(b,+b.dataset.seed===i)
  for(const b of all('#moves button'))press(b,b.dataset.key===key)
  $('caseTitle').textContent=c.title
  $('caseIntro').textContent='第 '+r.turn+' 块，已救回 '+r.stars+' / 14 颗星。剩 '+r.hp+' 血，能量 '+r.energy+' / 40。'+c.intro
  $('switchNote').textContent=r.at+' 秒　/　'+all('#moves button').find(b=>b.dataset.key===key).textContent
  $('caseState').textContent=(safe?'存活':'失败')+'　'+r.life+' 血'
  $('hp').style.width=r.life/10+'%'
  $('caseExplain').textContent=c[key]
  $('afterMove').textContent='准星 '+r.aim+' → '+r.target+' 列　可再落 '+r.drop+' 行　能量 '+r.after+' / 40。'+(r.space.some(n=>n<2)?'橙线标出不足两行的列。':'')
  $('spaceReadout').replaceChildren(...r.space.map((free,j)=>{
    const a=document.createElement('div'),amount=document.createElement('b'),col=document.createElement('small')
    if(r.footprint.includes(j+1))a.classList.add('current')
    if(free<2)a.classList.add('warn')
    amount.textContent=free;col.textContent=j+1;a.append(amount,col)
    a.title='第 '+(j+1)+' 列，顶部 '+free+' 行为空'+(r.footprint.includes(j+1)?'，当前方块覆盖此列':'')
    return a
  }))
  const original=r.suffix==='X'?'直落':'左移四次再直落'
  $('caseAfter').textContent='之后仍按原计划'+original+'。'+(safe?'若让原策略重新选择落点，第 '+r.pieces+' 块获胜，'+r.saved+' 星，剩 '+r.remaining+' 点生命。':
    (i===0?'试试先腾出两行。':'比较右移与旋转后的覆盖列。'))
}
for(const b of all('#seeds button'))b.onclick=()=>showCase(+b.dataset.seed,'wait')
for(const b of all('#moves button'))b.onclick=()=>showCase(current,b.dataset.key)
showCase(0,'wait')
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
