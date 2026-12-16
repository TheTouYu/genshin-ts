// Deterministic offline fitting. Every shape becomes a native control; no bitmap at runtime.
import {readFileSync,writeFileSync,mkdirSync} from 'node:fs'
import {createRequire} from 'node:module'
import {resolve} from 'node:path'
import {execFileSync,execFile} from 'node:child_process'
import {promisify} from 'node:util'
import assert from 'node:assert/strict'
const sim=process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator'
const {createCanvas,loadImage}=createRequire(resolve(sim,'studio/index.js'))('@napi-rs/canvas')
const root='art/quick'
const dir=resolve('.scratch/quick-fit')
const target=resolve(dir,process.platform==='win32'?'primitives.exe':'primitives')
mkdirSync(dir,{recursive:true})
execFileSync('rustc',['-O','tools/fit-primitives.rs','-o',target],{stdio:'inherit'})
async function pixels(name,w=64,h=64){
  const card=name==='coop'||name==='versus'
  const file=name==='profile'?'folio':card?'vote':name==='soft'?'sumeru':name
  const img=await loadImage(resolve(root,file+'.png'))
  const ctx=createCanvas(w,h).getContext('2d')
  ctx.imageSmoothingQuality='high'
  if(name==='soft')ctx.filter='blur(2.15px)'
  // Only the illustration above the role label is art. Every word stays live.
  if(name==='profile'){
    if(img.width!==1672||img.height!==941)throw Error('update the folio crop before fitting')
    ctx.drawImage(img,93,90,222,166,0,0,w,h)
  }else if(name==='skill')ctx.drawImage(img,.21*img.width,.21*img.height,.58*img.width,.58*img.height,0,0,w,h)
  else if(card)ctx.drawImage(img,(name==='coop'?.148:.513)*img.width,.169*img.height,.334*img.width,.362*img.height,0,0,w,h)
  else ctx.drawImage(img,0,0,w,h)
  return ctx.getImageData(0,0,w,h).data
}
const rgb=(r,g,b)=>'0xff'+[r,g,b].map(x=>Math.round(x).toString(16).padStart(2,'0')).join('')
const colors=[]
for(const k of ['g','v','b','c','o','y','r','start','key']){
  const img=await pixels(k.length===1?'block-'+k:k)
  const row=(x,y)=>rgb(...img.slice((y*64+x)*4,(y*64+x)*4+3))
  colors.push(k+'={'+[row(32,32),row(32,10),row(32,55),row(32,20),row(32,45),row(9,32)].join(',')+'}')
}

// Brush sizes match the native control canvas. The warm-up plan has four
// duplicate large portraits; count all twelve instances, not just eight files.
const PORTRAIT=1,BOUNDED=2,INK=3,LANDSCAPE=5
const budget={
  cover:2000,coop:365,versus:365,sumeru:203,soft:308,profile:209,skill:74,heading:155,face:78
}
const fixed=379 // paper, trim, rings, wash, mist and all 21 sheet anchors
const tally=()=>fixed+budget.face*12+Object.entries(budget).filter(([k])=>k!=='face').reduce((n,[,v])=>n+v,0)
assert(tally()<=5000)
const run=promisify(execFile)
const out={}
const paper=[255,251,239],sky=[135,213,250]
function solid(w,h,bg){
  const p=Buffer.alloc(w*h*4)
  for(let i=0;i<w*h;i++){p.set(bg,i*4);p[i*4+3]=255}
  return p
}
function weight(name,x,y){
  if(name.startsWith('avatar-')){
    if(Math.hypot(x-.5,y-.5)>=.447)return 0
    return x>.2&&x<.83&&y>.35&&y<.76?205:83
  }
  if(name==='cover'){
    // Demo boards and the inside of Start/More are opaque. Optimize the
    // visible rim and leave the narrow gap between the boards untouched.
    if(y>.2&&y<.92&&((x>.266&&x<.479)||(x>.521&&x<.734)))return 0
    if(x>.47&&x<.53&&((y>.642&&y<.736)||(y>.814&&y<.865)))return 0
    if(y<.195&&x>.31&&x<.69)return 166
    if((x>.081&&x<.202&&y>.413&&y<.581)||(x>.797&&x<.935&&y>.355&&y<.568))return 255
    if((x<.21&&y>.28&&y<.63)||(x>.784&&y>.263&&y<.595))return 108
    if(y<.261 && (x<.25||x>.75))return 12
    return 42
  }
  if(name==='coop'||name==='versus'){
    if(x>.36&&x<.66&&y>.18&&y<.54)return 137
    if(y>.825)return 42
    return y>.21&&y<.6&&(x<.39||x>.61)?245:67
  }
  if(name==='profile')return x>.34&&x<.78&&y>.36&&y<.8?240:48
  if(name==='sumeru'||name==='soft')return x>.39&&x<.61?8:110
  return 180
}
async function fit(name,w,h,count,mode,bg){
  const raw=name==='heading'?await heading(w,h):await pixels(name,w,h)
  if(name==='skill'){
    // Fit the light emblem alone. Including the dark field in the fit would
    // cover the climbing charge meter and waste shapes on a second background.
    for(let i=0;i<w*h;i++){
      const x=i%w+.5,y=Math.floor(i/w)+.5
      const ink=Math.hypot(x-48,y-48)<32.5&&raw[4*i]>148&&raw[4*i+2]>95
      raw.set(ink?[23,63,65]:[255,251,242],4*i)
    }
  }
  for(let i=0;i<w*h;i++)raw[i*4+3]=weight(name,(i%w+.5)/w,(Math.floor(i/w)+.5)/h)
  const input=Buffer.concat([Buffer.from(raw),Buffer.isBuffer(bg)?bg:solid(w,h,bg)])
  if(name==='heading'){
    // Never join strokes across the gutters of the six printed glyphs.
    for(const x of [61,119,177,232,293])for(let y=0;y<h;y++){
      const i=(y*w+x)*4
      assert(raw[i]===255,'heading ink moved outside glyph bounds')
      input[i+3]=0
    }
  }
  const seeds=count<=400 && mode!==LANDSCAPE?[2947353,992273,8538714,102306,317123]:[2947353]
  let rows,best=Infinity
  for(const seed of seeds){
    const args=[w,h,count,mode,1060,9,seed].map(String)
    const job=run(target,args,{encoding:'utf8',maxBuffer:4e6})
    job.child.stdin.end(input)
    const candidate=(await job).stdout.replace(/\r/g,'')
    const error=seeds.length>1?loss(candidate,input,w,h):0
    if(error<best){rows=candidate;best=error}
  }
  const list=rows.trim().split('\n')
  assert.equal(list.length,count,name)
  out[name]='{\n'+(name==='skill'?rows.replaceAll('0xff173f41','0xfff6ffd2'):rows)+'}'
  console.log(name,count,'rectangles',list.filter(s=>s.endsWith(',1},')).length)
  return rows
}
async function heading(w,h){
  const src=await pixels('vote',1120,630)
  const raw=solid(w,h,[255,251,242])
  for(let y=0;y<h;y++)for(let x=0;x<w;x++){
    const i=((y+14)*1120+x+398)*4
    if(src[i]<95&&src[i+1]<142&&src[i+2]<148)raw.set([23,63,65],4*(x+y*w))
  }
  return raw
}
// Very small illustrations are sensitive to the initial brush order. Pick the
// best of several independent fits after compositing at 2x and downsampling.
// This penalizes strokes that only matched on the solver's integer grid.
function loss(rows,input,w,h){
  const hi=createCanvas(w*2,h*2),ctx=hi.getContext('2d')
  ctx.scale(2,2)
  const bg=input.subarray(w*h*4)
  ctx.fillStyle='rgb('+bg[0]+','+bg[1]+','+bg[2]+')';ctx.fillRect(0,0,w,h)
  draw(ctx,rows)
  const lo=createCanvas(w,h).getContext('2d')
  lo.drawImage(hi,0,0,w,h)
  const data=lo.getImageData(0,0,w,h).data
  let error=0
  for(let i=0;i<data.length;i+=4){
    const a=input[i+3]
    for(let k=0;k<3;k++)error+=a*(data[i+k]-input[i+k])**2
  }
  return error
}
function draw(ctx,rows){
  for(const line of rows.trim().split('\n')){
    const [x,y,w,h,rot,color,rect]=line.slice(1,-2).split(',').map(Number)
    ctx.save();ctx.translate(x/10,y/10);ctx.rotate(-rot*Math.PI/180)
    ctx.fillStyle='#'+(color&0xffffff).toString(16).padStart(6,'0')
    ctx.globalAlpha=(color>>>24)/255
    ctx.beginPath()
    if(rect)ctx.rect(-w/20,-h/20,w/10,h/10)
    else ctx.ellipse(0,0,w/20,h/20,0,0,2*Math.PI)
    ctx.fill();ctx.restore()
  }
}
// Use the actual landscape as the underpainting on the 16:9 title screen.
// Native wide displays use an extended landscape, with the poster centered.
function vistaUnderlay(rows,scale=2){
  const ctx=createCanvas(400*scale,225*scale).getContext('2d')
  ctx.scale(scale,scale)
  ctx.fillStyle='#87d5fa';ctx.fillRect(0,0,400,225)
  draw(ctx,rows)
  if(scale===2){ctx.fillStyle='#ffffff0a';ctx.fillRect(0,0,800,450)}
  return Buffer.from(ctx.getImageData(0,0,400*scale,225*scale).data)
}
const faces=Array.from({length:8},(_,i)=>'avatar-'+(i+1))
const jobs=[
  async()=>{const base=await fit('soft',400,225,budget.soft,LANDSCAPE,sky)
    const detail=await fit('sumeru',400,225,budget.sumeru,LANDSCAPE,vistaUnderlay(base,1))
    await fit('cover',800,450,budget.cover,BOUNDED,vistaUnderlay(base+detail))},
  ...['coop','versus'].map(k=>()=>fit(k,300,180,budget[k],BOUNDED,paper)),
  ()=>fit('profile',222,166,budget.profile,BOUNDED,[255,252,245]),
  ()=>fit('heading',329,66,budget.heading,INK,[255,251,242]),
  ()=>fit('skill',96,96,budget.skill,INK,[255,251,242]),
  ...faces.map(name=>()=>fit(name,96,96,budget.face,PORTRAIT,paper))
]
await Promise.all(Array.from({length:5},async()=>{while(jobs.length)await jobs.shift()()}))
const data='-- Generated by node tools/fit-quick.mjs. Tenths of pixels, rotation, ARGB, optional rectangle.\nreturn {colors={'+colors.join(',')+'},faces={\n'
  +faces.map((k,i)=>'['+(i+1)+']='+out[k]).join(',\n')+'},cover='+out.cover+',coop='+out.coop+',versus='+out.versus+',vista='+out.sumeru+',soft='+out.soft+',heading='+out.heading+',skill='+out.skill+',profile='+out.profile+'}\n'
const dest=process.argv.find(s=>s.startsWith('--out='))?.slice(6)||'lua/tetris/view_quick_art.lua'
if(process.argv.includes('--check')){
  if(readFileSync(dest,'utf8').replace(/\r\n/g,'\n')!==data)throw Error('stale '+dest)
}else writeFileSync(dest,data)
console.log('art with anchors',tally())
