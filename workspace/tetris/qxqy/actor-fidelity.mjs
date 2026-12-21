#!/usr/bin/env node
// node qxqy/actor-fidelity.mjs <frame-rest.png or directory> [candidate] [--front-baseline] [--json]
// Capture both runs via shot-style.mjs actors frame --fresh --out=<directory>.
// With --front-baseline the old right pose is incomparable. Only measure B on that side.
import assert from 'node:assert/strict'
import {createHash} from 'node:crypto'
import {readFileSync,statSync} from 'node:fs'
import {createRequire} from 'node:module'
import {join,resolve} from 'node:path'
import {fileURLToPath} from 'node:url'

const args=process.argv.slice(2)
const frontBaseline=args.includes('--front-baseline')
const files=args.filter(v=>v!=='--json' && v!=='--front-baseline')
assert(files.length>=(frontBaseline?2:1) && files.length<=2 && files.every(f=>!f.startsWith('--')),
  'node qxqy/actor-fidelity.mjs <frame-rest.png 或目录> [另一版图片或目录] [--front-baseline] [--json]')
const sim=process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator'
const {createCanvas,loadImage}=createRequire(resolve(sim,'studio/index.js'))('@napi-rs/canvas')
const W=1280,H=720
async function read(file,w,h) {
  const bytes=readFileSync(file)
  assert(bytes.subarray(0,8).toString('hex')==='89504e470d0a1a0a',file+' 需要 PNG')
  const img=await loadImage(resolve(file))
  assert(img.width===w && img.height===h,file+' 需要 '+w+'×'+h)
  const ctx=createCanvas(w,h).getContext('2d')
  ctx.drawImage(img,0,0)
  return {file,w,h,sha256:createHash('sha256').update(bytes).digest('hex'),data:ctx.getImageData(0,0,w,h).data}
}
const left=await read(fileURLToPath(new URL('../art/quick/actors.png',import.meta.url)),1254,1254)
const right=await read(fileURLToPath(new URL('../art/quick/keqing-side.png',import.meta.url)),887,1774)
const frames=await Promise.all(files.map(f=>read(statSync(f).isDirectory()?join(f,'frame-rest.png'):f,W,H)))

// Fixed landmarks in each source's native pixel coordinates. The old front
// view on the right half of actors.png is excluded from both measurements.
// Face includes the eyes, cheeks and mouth. Hair includes ornaments and tails.
// Torso includes the outfit and arms. Thin peripheral details may fall outside
// all three polygons and still contribute to the full-actor measurement.
const sides=[
  {id:'L',source:left,scale:.72,ox:-15,oy:96,gem:[377,511],from:0,to:328,
   face:[[259,422],[292,358],[460,310],[512,367],[517,447],[487,517],[433,564],[339,554],[277,501]],
   hair:[[0,70],[600,70],[620,548],[462,616],[380,570],[266,583],[172,672],[152,865],[0,865]],
   torso:[[246,572],[417,548],[550,641],[622,641],[617,720],[516,755],[624,1180],[0,1180],[132,826],[198,617]]},
  {id:'R',source:right,scale:.51,ox:1258,oy:123,gem:[1316,459],from:952,to:W,
   face:[[260,499],[302,430],[404,303],[548,382],[570,422],[549,490],[586,513],[579,558],[462,651],[351,595]],
   hair:[[75,0],[887,0],[887,1452],[774,1421],[752,1262],[818,1212],[771,1068],[793,978],[750,816],
     [596,741],[574,677],[581,566],[438,650],[410,631],[419,705],[342,676],[283,688],[254,751],[90,702]],
   torso:[[0,779],[239,778],[272,690],[348,667],[419,704],[443,635],[571,555],[618,741],[749,798],
     [801,974],[763,1085],[817,1215],[754,1262],[887,1590],[887,1774],[0,1774],[0,1100],[201,1053],[154,926],[0,845]]}
]
function inside(poly,x,y) {
  let hit=false
  for(let i=0,j=poly.length-1;i<poly.length;j=i++) {
    const [u,v]=poly[i],[r,s]=poly[j]
    if((v>y)!==(s>y) && x<u+(y-v)*(r-u)/(s-v))hit=!hit
  }
  return hit
}
// Inverse of stage() followed by the 1280×720 viewport. Integrate the exact
// footprint of each target pixel in source space, weighting RGB by alpha.
const ref=new Float32Array(W*H*4)
function project(i,x,y,source,dx,dy) {
  let alpha=0,r=0,g=0,b=0
  for(let v=Math.floor(y);v<y+dy;v++){
    const h=Math.min(v+1,y+dy)-Math.max(v,y)
    for(let u=Math.floor(x);u<x+dx;u++){
      const p=4*(v*source.w+u)
      const a=source.data[p+3]*h*(Math.min(u+1,x+dx)-Math.max(u,x))
      alpha+=a
      r+=a*source.data[p]
      g+=a*source.data[p+1]
      b+=a*source.data[p+2]
    }
  }
  if(alpha<=.94*255*dx*dy)return false
  ref[i*4]=r/alpha
  ref[i*4+1]=g/alpha
  ref[i*4+2]=b/alpha
  return true
}
function mask(side) {
  const region=new Uint8Array(W*H)
  const {source,scale}=side
  const dx=1672/W/scale,dy=941/H/scale
  // The side strips clear the boards. Exclude the settlement button, chat,
  // the crystal with its halo and the two stars at their rest positions.
  for(let y=84;y<H;y++) for(let x=side.from;x<side.to;x++) {
    if((x+.5-49)**2+(y+.5-660)**2<28**2)continue
    const u=(x+.5)*1672/W,v=(y+.5)*941/H
    if((u-side.gem[0])**2+(v-side.gem[1])**2<69**2)continue
    const a=(u-side.ox)/scale,b=(v-side.oy)/scale
    if(a<dx/2 || b<dy/2 || a>source.w-dx/2 || b>source.h-dy/2)continue
    const i=y*W+x
    if(!project(i,a-dx/2,b-dy/2,source,dx,dy))continue
    region[i]=inside(side.face,a,b)?1:inside(side.hair,a,b)?2:inside(side.torso,a,b)?3:4
  }
  return region
}
// Pearson r of co-located luminance gradient magnitudes. Require the entire
// 3×3 Sobel neighbourhood to be visible, so mask edges do not inflate r.
function luma(data,i) {
  return .2126*data[4*i]+.7152*data[4*i+1]+.0722*data[4*i+2]
}
function edge(data,i) {
  const a=luma(data,i-W-1),b=luma(data,i-W),c=luma(data,i-W+1)
  const d=luma(data,i-1),e=luma(data,i+1)
  const f=luma(data,i+W-1),g=luma(data,i+W),h=luma(data,i+W+1)
  return Math.hypot(c-a+2*(e-d)+h-f,f-a+2*(g-b)+h-c)
}
function measure(region,data) {
  const results=['all','face','hair','torso'].map(part=>({part,n:0,sq:0,k:0,x:0,y:0,xx:0,yy:0,xy:0}))
  for(let i=0;i<region.length;i++) {
    if(!region[i])continue
    const j=i*4
    assert(data[j+3]===255,'请使用带背景的不透明模拟器画面')
    const sq=(data[j]-ref[j])**2+(data[j+1]-ref[j+1])**2+(data[j+2]-ref[j+2])**2
    const valid=i%W>0 && i%W<W-1 && region[i-W-1] && region[i-W] && region[i-W+1] &&
      region[i-1] && region[i+1] && region[i+W-1] && region[i+W] && region[i+W+1]
    const x=valid && edge(ref,i),y=valid && edge(data,i)
    for(const row of [results[0],results[region[i]]]) {
      if(!row)continue
      row.n++
      row.sq+=sq
      if(!valid)continue
      row.k++
      row.x+=x
      row.y+=y
      row.xx+=x*x
      row.yy+=y*y
      row.xy+=x*y
    }
  }
  return results.map(({part,n,sq,k,x,y,xx,yy,xy})=>{
    const denom=Math.sqrt((xx-x*x/k)*(yy-y*y/k))
    assert(n && k && denom>0,part+' 缺少有效像素或边缘对比')
    return {part,pixels:n,edgePixels:k,rgbRmse:Math.sqrt(sq/(3*n)),edgeR:(xy-x*y/k)/denom}
  })
}
const rows=[]
for(const side of sides) {
  const region=mask(side)
  if(frontBaseline && side.id==='R') {
    for(const {part,pixels,edgePixels,rgbRmse,edgeR} of measure(region,frames[1].data)) {
      rows.push({side:side.id,part,pixels,edgePixels,rgbRmseB:rgbRmse,edgeRB:edgeR})
    }
    continue
  }
  const [a,b]=frames.map(f=>measure(region,f.data))
  a.forEach((r,i)=>{
    const row={side:side.id,...r}
    if(b)Object.assign(row,{rgbRmseB:b[i].rgbRmse,edgeRB:b[i].edgeR,
      deltaRmse:b[i].rgbRmse-r.rgbRmse,deltaEdgeR:b[i].edgeR-r.edgeR})
    rows.push(row)
  })
}
const info=({file,sha256})=>({file,sha256})
const reference=Object.fromEntries(sides.map(side=>[side.id,info(side.source)]))
const report={reference,frontBaseline,frames:frames.map(info),rows}
if(args.includes('--json'))console.log(JSON.stringify(report,null,2))
else {
  for(const [id,source] of Object.entries(reference))console.log('原稿',id,source.file,source.sha256.slice(0,12))
  report.frames.forEach(({file,sha256},i)=>console.log(i?'B':'A',file,sha256.slice(0,12)))
  if(frontBaseline)console.log('A 的右侧是旧正脸，右侧只对照 B 与新侧姿原稿。')
  console.log('RGB RMSE 越低越好，亮度边缘相关系数越高越好。两版差值按 B − A 计算。')
  console.table(rows.map(row=>Object.fromEntries(Object.entries(row).map(([k,v])=>
    [k,typeof v==='number'?Number(v.toFixed(4)):v]))))
}
