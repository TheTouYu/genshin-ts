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
  cover:1260,coop:242,versus:250,sumeru:95,soft:170,profile:130,skill:53,heading:61,face:46
}
const fixed=187 // paper, trim, rings, wash, mist and all 21 sheet anchors
const tally=()=>fixed+budget.face*12+Object.entries(budget).filter(([k])=>k!=='face').reduce((n,[,v])=>n+v,0)
assert(tally()<=3000)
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
    return x>.18&&x<.86&&y>.33&&y<.8?237:99
  }
  if(name==='cover'){
    // Demo boards and the inside of Start/More are opaque. Optimize the
    // visible rim and leave the narrow gap between the boards untouched.
    if(y>.2&&y<.92&&((x>.266&&x<.479)||(x>.521&&x<.734)))return 0
    if(x>.47&&x<.53&&((y>.642&&y<.736)||(y>.814&&y<.865)))return 0
    if(y<.195&&x>.31&&x<.69)return 192
    if((x>.081&&x<.202&&y>.413&&y<.581)||(x>.797&&x<.935&&y>.355&&y<.568))return 255
    if((x<.21&&y>.28&&y<.63)||(x>.784&&y>.263&&y<.595))return 108
    if(y<.261 && (x<.25||x>.75))return 9
    return 32
  }
  if(name==='coop'||name==='versus'){
    // Concentrate on expressions inside the two wider face windows.
    const u=300*x,v=180*y
    if(name==='versus' && v>62&&v<105 && (u>75&&u<111||u>207&&u<248))return 255
    if(name==='coop' && v>50&&v<97 && (u>56&&u<102||u>213&&u<261))return 255
    if(name==='versus'&&x>.448&&x<.601&&y>.43&&y<.62)return 152
    if(x>.37&&x<.66&&y>.18&&y<.77)return 53
    if(y>.825)return 15
    return y>.235&&y<.63&&((x>.106&&x<.39)||(x>.61&&x<.91))?108:33
  }
  if(name==='profile')return x>.34&&x<.78&&y>.36&&y<.8?240:48
  if(name==='sumeru'||name==='soft')return x>.39&&x<.61?8:110
  return 180
}
async function fit(name,w,h,count,mode,bg){
  const raw=await pixels(name,w,h)
  const {rows:tiles,cells}=crystals(name)
  // Two catchlights and a smile are smaller than the solver's typical
  // patches. Trace them in the same local coordinates as the duel pieces.
  const accents=name==='versus'?
    native(232.6,94,9,4,-39,'0xffaf6667',false)+native(233,94.4,7,2.7,-39,'0xfffff6f1',false)+
    native(89,74,2.6,2.6,0,'0xffffffe9',false)+native(235,69,2.8,2.8,0,'0xffffffe9',false):''
  const overlay=accents+tiles
  const expected=count
  count-=overlay.split('\n').length-1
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
  // Only ignore pixels fully covered by an opaque tile.
  for(const [x,y,pitch,cs,sn] of cells){
    for(let j=Math.floor(y-pitch);j<=y+pitch;j++)for(let i=Math.floor(x-pitch);i<=x+pitch;i++){
      const u=i+.5-x,v=j+.5-y
      if(Math.max(Math.abs(cs*u+sn*v),Math.abs(cs*v-sn*u))<pitch*.48)raw[4*(j*w+i)+3]=0
    }
  }
  const input=Buffer.concat([Buffer.from(raw),Buffer.isBuffer(bg)?bg:solid(w,h,bg)])
  const seeds=count<=400 && mode!==LANDSCAPE?[2947353,992273,8538714,102306,317123]:[2947353]
  let rows,best=Infinity
  for(const seed of seeds){
    const args=[w,h,count,mode,1700,14,seed].map(String)
    const job=run(target,args,{encoding:'utf8',maxBuffer:4e6})
    job.child.stdin.end(input)
    const candidate=(await job).stdout.replace(/\r/g,'')
    const error=seeds.length>1?loss(candidate,input,w,h):0
    if(error<best){rows=candidate;best=error}
  }
  const list=rows.trim().split('\n')
  assert.equal(list.length,count,name)
  const fitted=(name==='skill'?rows.replaceAll('0xff173f41','0xfff6ffd2'):rows)+overlay
  assert.equal(fitted.trim().split('\n').length,expected,name)
  out[name]='{\n'+fitted+'}'
  console.log(name,expected,'solver',count,'traced',expected-count)
  return rows
}
// Measured in the vote artwork at 1120 x 630, relative to (398,14).
// Preserve connected strokes, narrow counters and the gaps between glyphs.
// Each segment is [x1,y1,x2,y2,width,round]. Units are source pixels.
function native(x,y,w,h,angle,color,rect=true){
  const row=[x,y,w,h].map(n=>Math.round(n*10))
  return '{'+[...row,-Math.round(angle),color,...(rect?[1]:[])].join(',')+'},\n'
}
function heading(){
  const ink='0xff173f41'
  const glyphs=[
    // 这
    [[8,9,19,22,8,1],[5,30,18,29,4],[16,28,16,48,8],[6,56,17,46,8],[15,47,27,54,6],
     [24,54,55,55,8],[31,7,40,18,8,1],[23,20,56,18,4],[45,20,40,33,8],
     [41,31,24,48,6,1],[26,24,49,42,6,1],[42,35,51,47,8,1]],
    // 局
    [[71,9,70,39,8],[71,30,62,59,6,1],[70,12,106,12,4],[103,10,103,24,8],
     [70,22,106,22,4],[69,29,110,29,4],[107,28,106,53,8],[95,53,109,55,6],
     [82,35,82,50,7],[81,37,96,37,4],[94,36,94,49,7],[81,46,97,46,4]],
    // 怎
    [[134,7,129,19,8],[132,13,120,30,6,1],[130,17,168,15,4],[143,16,143,37,8],
     [143,24,164,23,4],[143,33,166,32,4],[129,40,121,54,7,1],
     [136,40,136,53,8],[134,54,161,54,7],[159,54,158,43,4],
     [143,37,153,48,7,1],[161,39,172,52,7,1]],
    // 么
    [[204,9,194,23,9],[197,20,178,39,7,1],[211,21,189,50,9],[183,53,217,49,8],
     [211,37,226,54,8,1],[218,44,224,57,9,1]],
    // 玩
    [[233,14,253,12,4],[244,13,244,44,8],[233,30,250,28,4],[232,49,252,41,7],
     [255,13,282,11,4],[255,28,287,26,4],[263,28,261,43,8],[263,40,248,60,6,1],
     [275,27,275,53,8],[273,53,289,53,7],[287,54,286,42,4]],
    // ？
    [[299,22,301,16,7,1],[299,18,305,12,5],[303,13,314,13,5,1],[312,12,319,19,7,1],
     [317,16,317,27,8,1],[318,24,306,36,6],[308,34,307,42,4],[303,51,313,51,10,1]]
  ]
  return glyphs.flat().map(([x,y,u,v,d,round])=>native((x+u)/2,(y+v)/2,
    Math.hypot(u-x,v-y),d,Math.atan2(v-y,u-x)*180/Math.PI,ink,!round)).join('')
}

// The T and J pieces read poorly as clusters of ellipses. Fit the regular
// cell spacing once and let the solver spend the rest on the figures.
// Coordinates are measured on the same crops as pixels().
const clusters={
  cover:[
    ['lime',181.5,238.2,15.8,16,[[0,0],[1,0],[0,1],[1,1]]],
    ['violet',627.5,282.2,17.5,-26,[[-1,0],[0,0],[1,0],[1,-1]]]
  ],
  coop:[['amber',154.5,58,24.9,0,[[-1,0],[0,0],[1,0],[0,1]]]],
  versus:[
    ['green',120,151,18.4,0,[[-1,0],[0,0],[0,-1],[0,-2]]],
    ['violet',203,130,18.8,0,[[-1,0],[0,0],[1,0],[0,1]]]
  ]
}
function crystals(name){
  const palette={
    lime:['0xff599c06','0xff81da05'],violet:['0xff6717b5','0xffac30f7'],
    amber:['0xffcf7500','0xffffc302'],green:['0xff098614','0xff36d81a']
  }
  const cells=[]
  let rows=''
  for(const [key,x,y,pitch,angle,offsets] of clusters[name]||[]){
    const [shade,tone]=palette[key],a=angle*Math.PI/180,cs=Math.cos(a),sn=Math.sin(a)
    for(const [u,v] of offsets){
      const cx=x+pitch*(u*cs-v*sn),cy=y+pitch*(u*sn+v*cs)
      cells.push([cx,cy,pitch,cs,sn])
      const paint=(w,h,rise,col)=>native(cx+sn*rise*pitch,cy-cs*rise*pitch,pitch*w,pitch*h,angle,col)
      rows+=paint(1,1,0,'0xfffffdeb')+paint(.92,.92,0,shade)+paint(.89,.76,.074,tone)
      rows+=paint(.79,.105,.367,'0xbaffffff')
    }
  }
  return {rows,cells}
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
const lettering=heading()
assert.equal(lettering.trim().split('\n').length,budget.heading)
out.heading='{\n'+lettering+'}'
const jobs=[
  async()=>{const base=await fit('soft',400,225,budget.soft,LANDSCAPE,sky)
    const detail=await fit('sumeru',400,225,budget.sumeru,LANDSCAPE,vistaUnderlay(base,1))
    await fit('cover',800,450,budget.cover,BOUNDED,vistaUnderlay(base+detail))},
  ...['coop','versus'].map(k=>()=>fit(k,300,180,budget[k],BOUNDED,paper)),
  ()=>fit('profile',222,166,budget.profile,BOUNDED,[255,252,245]),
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
