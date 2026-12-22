// Run in workspace/tetris. An offline rig trial, never a Lua installation.
import {createRequire} from 'node:module'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import {mkdirSync,writeFileSync,readFileSync} from 'node:fs'
import {createHash} from 'node:crypto'
import assert from 'node:assert/strict'

const sim=process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator'
const {createCanvas,loadImage,Path2D}=createRequire(resolve(sim,'studio/index.js'))('@napi-rs/canvas')
const dir=resolve('.scratch/wallpaper-637e/fit')
const bin=resolve(dir,process.platform==='win32'?'brushes.exe':'brushes')
const groups=['tail','body','head','lash','look','smile','lock','flower','hand','blink']
const caps={L:[52,172,25,19,22,4,39,34,35,8],R:[34,204,34,19,20,7,46,17,32,8]}
const extraNames=['tail','body','head','look','hand']
const loans={L:[42,274,186,42,42],R:[42,350,213,42,42]}
const round=v=>Math.round(v*10)/10
const rad=Math.PI/180
mkdirSync(dir,{recursive:true})

// Outlines and landmarks in source coordinates. Remove the scenic background
// before fitting. Keep hands, hair tips and jewellery on separate pivots.
const actors={
  nahida:{
    side:'L',box:[0,0,975,800],
    mask:'M0 294 Q60 263 99 222 Q170 125 290 118 Q204 61 172 120 Q180 56 334 103 Q334 32 391 0 L408 0 Q359 40 361 99 L417 60 L426 119 Q468 22 520 10 L488 86 Q621 64 704 189 L772 207 L709 204 L746 283 Q822 310 812 373 L780 319 L744 311 L767 365 L751 355 Q780 474 683 545 L738 440 L648 503 L612 507 L657 598 L701 568 L770 515 L846 451 L965 419 L961 433 L896 467 L929 479 L934 516 L865 543 L819 573 L825 637 L749 729 L690 756 L0 800 L0 663 L148 619 Q182 580 94 550 Q6 516 75 355 L0 430 L56 336 Z M270 341 L203 435 L227 485 L266 492 L321 539 L402 537 L408 480 L423 464 L272 451 L344 420 L320 357 Z',
    skin:'ffe3ce',iris:['332618','567223','acd231','fff098'],eyes:[[534,380,94,77,-14,61],[663,346,58,72,-9,42]],
    mouth:[632,445,46,31,-17],face:[585,371,286,286,-9],
    zones:[[0,50,310,612],[348,81,349,212],[366,181,148,190],[810,536,131,107]]
  },
  keqing:{
    side:'R',box:[546,0,1126,928],
    mask:'M547 941 L546 558 Q565 522 650 557 L778 585 L848 537 L842 485 L994 500 L1094 486 L1153 411 L1125 377 Q984 453 783 437 Q720 461 685 345 L721 373 Q670 215 586 163 L634 214 Q775 105 979 209 L1006 192 Q970 99 1005 42 L1120 97 L1269 45 L1288 0 L1398 0 L1413 71 Q1496 73 1485 186 L1592 283 L1672 285 L1672 370 L1610 337 Q1703 472 1580 552 L1672 603 L1573 573 Q1471 594 1546 735 L1474 782 L1008 941 Z M793 218 Q950 301 994 235 L969 307 Q961 354 833 380 L712 254 Z M1384 279 Q1502 363 1424 439 L1399 501 L1518 440 L1484 318 Z',
    skin:'ffdaca',iris:['381635','712976','b950ad','ff9cb8'],eyes:[[1122,331,57,34,-19,34],[1223,280,86,40,-24,44]],
    mouth:[1195,372,43,14,-25],face:[1189,291,250,268,-30],
    zones:[[827,293,250,165],[1161,134,223,111],[1338,134,89,81],[944,782,150,112]]
  },
  ganyu:{
    side:'L',box:[0,0,1080,920],
    mask:'M0 303 L78 263 Q198 259 103 217 L93 175 Q130 237 186 138 Q251 -38 454 67 Q402 35 434 2 Q444 38 472 51 Q467 14 539 4 Q510 15 502 77 Q668 -46 731 151 Q721 228 813 198 L783 231 Q878 302 791 407 L805 437 L926 488 Q1035 472 1080 535 L1080 900 L735 880 L556 863 L346 900 L215 842 L190 696 L0 536 Z',
    skin:'ffd9ce',iris:['32183e','843579','c66692','fff286'],eyes:[[550,390,108,58,-18,60],[692,335,69,54,-12,45]],
    mouth:[674,462,46,25,-26],face:[604,376,290,317,-24],
    zones:[[125,442,182,186],[563,207,218,142],[231,356,97,126],[522,839,151,76]]
  },
  columbina:{
    side:'R',box:[392,0,1280,941],
    mask:'M392 768 Q508 649 651 629 Q431 608 564 553 Q672 525 822 566 Q718 529 577 546 L726 470 Q984 477 1034 308 L955 335 L1012 295 L978 285 L1066 192 Q967 216 929 143 L1002 160 L957 40 L988 69 L958 0 Q999 16 1095 84 Q1204 15 1334 88 Q1387 32 1464 0 L1460 52 L1495 35 L1445 161 L1534 185 L1436 220 L1495 296 L1433 279 L1536 340 L1440 313 Q1500 510 1664 633 L1672 941 L450 941 Q465 848 665 793 Q517 835 392 896 L495 762 Z M609 573 Q717 565 829 600 Q699 578 609 573 Z M804 534 Q879 522 953 447 Q896 535 804 534 Z',
    skin:'f7dbe6',iris:['301839','703381','bf69bc','ffbfe0'],eyes:[[1164,314,81,34,-5,39],[1289,302,79,34,-5,39]],
    mouth:[1240,386,33,5,-4],face:[1226,310,245,257,-4],
    zones:[[772,692,283,218],[1201,164,213,111],[1251,539,185,120],[1010,791,121,117]]
  }
}

// Drawing these after optimization prevents the fitter from painting the same
// pupil into the face. Lash, iris, blink and mouth are independently movable.
function features(a,marks){
  const {iris:c,eyes,mouth:[x,y,w,h,d]}=a
  for(const [cx,cy,sw,sh,deg,diam] of eyes){
    const oval=(name,dx,dy,w,h,color,rot=0,k=0)=>{
      const cs=Math.cos(deg*rad),sn=Math.sin(deg*rad)
      marks[name].push([cx+dx*cs-dy*sn,cy+dx*sn+dy*cs,w,h,deg+rot,'ff'+color,k])
    }
    const sign=cx===eyes[0][0]?-1:1
    const lash=(...args)=>oval('lash',...args)
    lash(0,0,sw,sh,'fff7f6')
    lash(0,-sh*.43,sw*.88,sh*.21,c[0])
    for(const s of [-1,1]){
      lash(sw*.37*s,-sh*.24,sw*.39,sh*.2,c[0],s*31)
      lash(sw*.3*s,sh*.39,sw*.35,sh*.045,'a56062',-s*23)
    }
    lash(sw*.51*sign,-sh*.33,sw*.36,sh*.14,c[0],-sign*23)
    lash(sw*.34*sign,-sh*.51,sw*.25,sh*.12,c[0],-sign*51)
    lash(sw*.23*sign,-sh*.55,sw*.18,sh*.09,c[0],-sign*61)
    const iris=(x,y,w,h,color,k)=>oval('look',diam*x,sh*y,diam*w,sh*h,color,0,k)
    iris(0,0,1,.99,c[0])
    iris(0,.08,.91,.8,c[1])
    iris(0,.22,.8,.47,c[2])
    iris(0,.35,.61,.21,c[3])
    iris(0,-.03,.31,.53,c[0])
    iris(0,.03,.21,.29,c[2])
    iris(-.21,-.24,.16,.19,'ffffff')
    iris(.22,.18,.12,.18,'fff9fc',3)
    iris(-.22,.29,.09,.10,'fff2bc')
    iris(.29,-.11,.08,.08,'fffefa')
    if(a===actors.nahida)iris(0,.05,.39,.34,'fbffb0',3)
    for(const s of [-1,1])oval('blink',sw*.21*s,sh*.12,sw*.57,sh*.15,c[0],-s*16)
    oval('blink',sw*.49*sign,0,sw*.29,sh*.12,c[0],-sign*41)
    oval('blink',sw*.28*sign,sh*.19,sw*.15,sh*.1,c[0],-sign*10)
  }
  if(a===actors.columbina){
    marks.smile.push([x,y,33,4,d,'ffa75b7d',0],[x+1,y+3,17,3,d,'ffffbbca',0],
      [x+1,y+3,7,2,d,'ffffffff',0],[1224,342,8,15,17,'fffffbff',0])
  }else{
    marks.smile.push([x,y,w,h,d,'ff873237',0],[x,y+2,w*.85,h*.8,d,'ffdd7474',0],
      [x+1,y+h*.23,w*.67,h*.47,d,'ffffb1a8',0],[x-1,y-h*.32,w,h*.16+1,d,'ff9c5356',0])
    if(a===actors.keqing)marks.smile.push([x-2,y-1,35,6,-25,'fffff9fa',0])
  }
}

function jewellery(id,marks){
  const e=(x,y,w,h,d,c)=>marks.flower.push([x,y,w,h,d,'ff'+c,0])
  if(id==='columbina'){
    // The two tied locks and the open collar have separate ivory straps.
    for(const cx of [1109,1390]){
      const v=cx===1109?0:6
      for(const s of [-1,1]){
        e(cx,470,143,15,45*s,'e7e6ff')
        e(cx+9*s,613+v,44,9,62*s,'efeaff')
        e(cx+9*s,644+v,44,9,-62*s,'dad4fc')
      }
    }
    for(const s of [-1,1]){
      e(1251,574,216,18,54*s,'efeaff')
      e(1250+29*s,508,83,11,-49*s,'e9e5ff')
    }
    return
  }
  const [x,y,n,r,w,c,b]={
    nahida:[367,180,4,41,42,'5c741e','f2c470'],
    keqing:[1338,137,5,29,29,'e5afce','fac683'],
    ganyu:[245,300,4,34,28,'929ee9','f4ce86']
  }[id]
  if(id==='ganyu'){
    for(const [u,v,h,d] of [[203,353,67,-23],[193,419,74,-38],[261,509,82,-9],[167,537,110,46]]){
      e(u,v,h*.61,h,d,'711531')
      e(u-6,v,h*.33,h*.98,d,'c33747')
      e(u-11,v-7,5,h*.81,d,'f79463')
    }
    e(226,455,21,62,16,'cd8556')
    e(226,455,6,64,16,'ffe9a7')
  }
  for(let i=0;i<n;i++){
    const d=360*i/n+(id==='keqing'?8:0)
    const u=x+Math.sin(d*rad)*r,v=y-Math.cos(d*rad)*r
    e(u,v,w,2.2*r,d,b)
    e(u,v,w*.77,1.87*r,d,c)
    if(n===4)e(u-3,v-2,w*.13,1.62*r,d,b)
  }
  e(x,y,w*.67,w*.67,0,b);e(x-3,y-4,7,7,0,'fff9e6')
}

async function fit(id,a){
  const img=await loadImage(resolve('art/wallpapers/'+id+'.png'))
  assert(img.width===1672 && img.height===941)
  // A transparent gutter constrains the optimizer on every side. A crop at
  // the edge of the reference must not produce a brush extending into the HUD.
  const [left,top,w,h]=a.box, pad=12,k=(256-2*pad)/w
  const x0=left-pad/k,y0=top-pad/k
  const target=createCanvas(256,512),g=target.getContext('2d')
  g.scale(k,k);g.translate(-x0,-y0)
  g.save()
  g.clip(new Path2D(a.mask),'evenodd')
  g.drawImage(img,0,0)
  g.restore()
  const marks=Object.fromEntries(groups.map(n=>[n,[]]))
  features(a,marks)
  jewellery(id,marks)
  for(const [x,y,sw,sh,d] of [...a.eyes,a.mouth]){
    g.fillStyle='#'+a.skin
    g.beginPath();g.ellipse(x,y,sw*.7,sh*.68+3,d*rad,0,Math.PI*2);g.fill()
  }
  const data=g.getImageData(0,0,256,512).data
  const inputs=[]
  function seed(j,x,y,rx,ry,deg=0){
    const p=4*(Math.floor(x)+256*Math.floor(y))
    if(data[p+3]<195)return
    inputs.push([0,j,x,y,rx,ry,deg*rad,...[0,1,2].map(n=>data[p+n]/255),1])
  }
  // Seed progressively smaller overlapping ovals. The two home studies
  // receive the existing detail loans after the base has been fitted.
  const cap=caps[a.side],count=cap.map(()=>0)
  const zones=[0,6,7,8]
  const inside=(x,y,[u,v,rx,ry])=>((x-u)/rx)**2+((y-v)/ry)**2<1
  const [fx,fy,fw,fh,fa]=a.face
  seed(2,(fx-x0)*k,(fy-y0)*k,fw*k*.5,fh*k*.5,fa)
  count[2]++
  for(const gap of [29,17,11,7]){
    for(let y=pad+gap/2,r=0;y<pad+h*k;y+=gap,r++)for(let x=pad+gap*(r%2?.75:.25);x<256-pad;x+=gap){
      const sx=x/k+x0,sy=y/k+y0
      const zone=a.zones.findIndex(z=>inside(sx,sy,z))
      const eye=a.eyes.some(([u,v,sw,sh])=>inside(sx,sy,[u,v,sw*.62+gap*1.29/k,sh*.7+gap*1.29/k]))
      const j=zone===-1||zone===2||eye?1:zones[zone]
      if(count[j]>=Math.ceil(cap[j]*.73))continue
      const size=gap*.91
      const n=inputs.length
      seed(j,x,y,size,size*.87)
      if(inputs.length!==n)count[j]++
    }
  }
  inputs.sort((a,b)=>a[1]-b[1])
  const home=id==='nahida'||id==='keqing'
  const rows=execFileSync(bin,[home?a.side:a.side==='L'?'ganyu':'columbina'],{
    input:Buffer.concat([Buffer.from(data),Buffer.from(inputs.map(v=>v.join(' ')).join('\n'))]),
    encoding:'utf8',stdio:['pipe','pipe','inherit']}).trim().split(/\r?\n/)
  const detail={},overflow=[]
  const capacity=loans[a.side]
  for(const name of extraNames)detail[name+a.side]=[]
  for(const row of rows){
    const [type,j,x,y,rx,ry,angle,r,b,u,alpha]=row.split(' ').map(Number)
    const tint=[alpha,r,b,u].map(v=>Math.round(v*255).toString(16).padStart(2,'0')).join('')
    const stroke=[x/k+x0,y/k+y0,2*rx/k,2*ry/k,angle/rad,tint,type]
    if(j<9 && marks[groups[j]].length<cap[j]){
      marks[groups[j]].push(stroke)
    }else{
      assert(home && type===0)
      const [sx,sy]=stroke
      if(a.eyes.some(([u,v,sw,sh])=>inside(sx,sy,[u,v,sw*.8,sh*.9])))continue
      const joint=j===8||j===13?4:j===0||j===9?0:sy<a.face[1]+130?2:1
      const arr=detail[extraNames[joint]+a.side]
      if(arr.length<capacity[joint])arr.push(stroke)
      else overflow.push(stroke)
    }
  }
  for(const stroke of overflow){
    for(const j of [2,1,0,4]){
      const arr=detail[extraNames[j]+a.side]
      if(arr.length<capacity[j]){arr.push(stroke);break}
    }
  }
  const paint={}
  for(const [j,group] of groups.entries()){
    const strokes=marks[group]
    assert(strokes.length>0 && strokes.length<=cap[j],group+' '+strokes.length+'/'+cap[j])
    paint[group+a.side]=strokes.map(([x,y,w,h,angle,color,type])=>[...[x,y,w,h,angle].map(round),color,type])
  }
  const source=createHash('sha256').update(readFileSync('art/wallpapers/'+id+'.png')).digest('hex')
  for(const [name,strokes] of Object.entries(detail)){
    detail[name]=strokes.map(([x,y,w,h,angle,color,type])=>[...[x,y,w,h,angle].map(round),color,type])
  }
  writeFileSync(resolve(dir,id+'.json'),JSON.stringify({source,box:a.box,paint,detail,eyes:a.eyes,zones:a.zones},null,1))
}

if(!process.argv.includes('--preview'))execFileSync('rustc',['-O','-C','codegen-units=1','tools/fit-actors.rs','-o',bin],{stdio:'inherit'})
for(const [id,a] of Object.entries(actors)){
  if(!process.argv.includes('--preview'))await fit(id,a)
}

function draw(g,a,paint,blink=false,wind=0){
  for(const [name,rows] of Object.entries(paint)){
    const part=name.slice(0,-1)
    if(blink?part==='look'||part==='lash':part==='blink')continue
    g.save()
    const zone=['tail','lock','flower','hand'].indexOf(part)
    if(zone>=0){
      const [u,v]=a.zones[zone]
      g.translate(u,v)
      g.rotate([1.26,.44,1.3,1.54][zone]*rad*wind)
      g.translate(-u,-v)
    }
    for(const [x,y,w,h,rot,color,kind] of rows){
      g.fillStyle='#'+color.slice(2)+color.slice(0,2)
      g.beginPath()
      if(kind===3){
        for(let i=0;i<8;i++){
          const t=Math.PI*i/4+rot*rad,s=i%2?.35:1
          g.lineTo(x+w/2*s*Math.cos(t),y+h/2*s*Math.sin(t))
        }
      }else{
        assert.equal(kind,0)
        g.ellipse(x,y,w/2,h/2,rot*rad,0,Math.PI*2)
      }
      g.fill()
    }
    g.restore()
  }
}
const sheet=createCanvas(1440,4*284),ctx=sheet.getContext('2d')
for(const [index,[id,a]] of Object.entries(Object.entries(actors))){
  const img=await loadImage(resolve('art/wallpapers/'+id+'.png'))
  const {source:digest,paint,detail}=JSON.parse(readFileSync(resolve(dir,id+'.json')))
  assert.equal(digest,createHash('sha256').update(readFileSync('art/wallpapers/'+id+'.png')).digest('hex'))
  for(const [j,n] of extraNames.entries())assert(detail[n+a.side].length<=loans[a.side][j])
  const total=Object.values(paint).flat().length+Object.values(detail).flat().length
  console.log(id,total,Object.values(paint).map(rows=>rows.length),Object.values(detail).map(rows=>rows.length))
  const dump=layers=>Object.entries(layers).map(([name,rows])=>name+'={\n'+rows.map(([x,y,w,h,rot,c,k])=>
    '{'+[x,y,w,h,rot,'0x'+c,k].join(',')+'},').join('\n')+'\n},').join('\n')
  const source=dump(paint)+'\ndetail={\n'+dump(detail)+'\n},'
  writeFileSync(resolve(dir,id+'.lua'),'-- 1672 x 941 source space, Y down. No reflection.\nreturn {\n'+source+'\n}\n')
  const pair=createCanvas(1440,284),g=pair.getContext('2d')
  g.fillStyle='#142638';g.fillRect(0,0,1440,284)
  const [fx,fy]=a.face
  const [x0,y0,w,h]=a.box
  const cols=[
    ['SOURCE',x0,y0,w,h,338],
    ['RIG  /  '+total+' BRUSHES',x0,y0,w,h,338],
    ['SOURCE  /  EYES',fx-180,fy-150,360,300,254],
    ['OPEN',fx-180,fy-150,360,300,254],
    ['BLINK  /  WIND',fx-180,fy-150,360,300,254]
  ]
  let left=0
  for(const [i,[caption,x,y,width,height,cw]] of cols.entries()){
    const s=Math.min((cw-12)/width,235/height)
    const px=left+(cw-s*width)/2,py=37+(235-s*height)/2
    g.fillStyle='#def2ff';g.font='bold 14px Arial'
    g.fillText((i===0?id.toUpperCase()+'    ':'')+caption,left+10,25)
    g.save()
    g.translate(px,py);g.scale(s,s);g.translate(-x,-y)
    g.beginPath();g.rect(x,y,width,height);g.clip()
    g.fillStyle='#d5eaf0';g.fillRect(x,y,width,height)
    if(i===0||i===2)g.drawImage(img,0,0)
    else{
      draw(g,a,paint,i===4,i===4?1:0)
      draw(g,a,detail,i===4,i===4?1:0)
    }
    g.restore()
    left+=cw
  }
  ctx.drawImage(pair,0,index*284)
  writeFileSync(resolve(dir,id+'.png'),pair.toBuffer('image/png'))
}
writeFileSync(resolve(dir,'compare.png'),sheet.toBuffer('image/png'))

// Isolated rig studies at proposed 1600x900 design scales. No game overlay or
// screenshot is composited here. Omit borrowed detail outside the home screen.
const samples=[
  ['HOME',['nahida','keqing'],[.52,.45]],
  ['VOTE',['ganyu','columbina'],[.39,.36]],
  ['SOLO',['ganyu','columbina'],[.44,.41]],
  ['DUEL',['ganyu','columbina'],[.19,.18]],
  ['SHARED BOARD',['ganyu','columbina'],[.36,.39]]
]
const heights=samples.map(([,keys,scales])=>Math.ceil(Math.max(...keys.map((key,i)=>actors[key].box[3]*scales[i])))+35)
const scaleSheet=createCanvas(1120,heights.reduce((a,b)=>a+b)),sg=scaleSheet.getContext('2d')
sg.fillStyle='#d5eaf0';sg.fillRect(0,0,1120,scaleSheet.height)
let top=0
for(const [index,[label,keys,scales]] of samples.entries()){
  const height=heights[index]
  sg.fillStyle='#142638';sg.fillRect(0,top,1120,26)
  sg.fillStyle='#effaff';sg.font='bold 14px Arial'
  sg.fillText(label+'     '+scales.join('   /   ')+'     OFFLINE SCALE STUDY',14,top+18)
  for(const [i,key] of keys.entries()){
    const a=actors[key],s=scales[i]
    const {paint,detail}=JSON.parse(readFileSync(resolve(dir,key+'.json')))
    const [x,y,w,h]=a.box
    sg.save()
    sg.beginPath();sg.rect(560*i,top+26,560,height-26);sg.clip()
    sg.translate(280+560*i-(x+w/2)*s,top+height-4-(y+h)*s)
    sg.scale(s,s)
    draw(sg,a,paint)
    if(label==='HOME')draw(sg,a,detail)
    sg.restore()
  }
  top+=height
}
writeFileSync(resolve(dir,'scales.png'),scaleSheet.toBuffer('image/png'))
