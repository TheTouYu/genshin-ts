// Arrange unmodified 1:1 crops on paper. The hint strip under each crop is from the same frame.
import {createRequire} from 'node:module'
import {resolve,join} from 'node:path'
import {readFileSync,writeFileSync,mkdirSync} from 'node:fs'
import {homedir} from 'node:os'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
process.env.QXQY_SIMULATOR ??= 'H:/@home/h/miliastra-beyond-simulator'
const dir=resolve(process.argv[2])
const {shots}=JSON.parse(readFileSync(join(dir,'shots.json'),'utf8'))
const req=createRequire(resolve(process.env.QXQY_SIMULATOR,'studio/package.json'))
const {createCanvas,loadImage,GlobalFonts}=req('@napi-rs/canvas')
const fonts=join(process.env.WINDIR||'C:/Windows','Fonts')
GlobalFonts.registerFromPath(join(fonts,'msyhbd.ttc'),'Title')
GlobalFonts.registerFromPath(join(fonts,'msyh.ttc'),'Body')
const encoder=process.env.FFMPEG||join(homedir(),'.dsh/tools/ffmpeg/bin/ffmpeg.exe')
const dest=join(dir,'review')
mkdirSync(dest,{recursive:true})
const data={
 great:['双手剑 · 一段','近身破一格',6,9,8],
 combo:['双手剑 · 二段','沿缺口反向横扫',8,11],
 frost:['双手剑 · 碎冰','普攻击中冻结格',6,9],
 sword:['单手剑','横扫相邻三列',4,7,6],
 lance:['长柄武器','同列刺入三格',5,7,6],
 leaf:['法器 · 点按','草印留在表面',9,14,13],
 forest:['法器 · 长按','四条轨迹，两格够得着',10,14],
 bloom:['法器 · 水面','草遇水，绽放',9,14],
 bow:['弓 · 点按','轻微削韧，水附着保留',5,8,11],
 ice:['弓 · 蓄力','冰箭命中水格后冻结',5,8,11]
}
const imageCache=new Map()
async function read(k,n){
 const f=join(dir,k,n+'.png')
 if(!imageCache.has(f))imageCache.set(f,await loadImage(f))
 const img=imageCache.get(f)
 assert.equal(img.width,400)
 assert.equal(img.height,840)
 return img
}
const paper='#fffaf0',ink='#0e554f',gold='#aa6e16',red='#ab4428'
function sheet(w,h){
 const c=createCanvas(w,h)
 const g=c.getContext('2d')
 g.imageSmoothingEnabled=false
 const box=(x,y,w,h,color)=>{g.fillStyle=color;g.fillRect(x,y,w,h)}
 box(0,0,w,h,paper)
 function label(x,y,str,size=23,color=ink,bold=true){
  g.font=size+'px '+(bold?'Title':'Body')+', "Microsoft YaHei"'
  g.fillStyle=color;g.textBaseline='middle';g.textAlign='center'
  assert(g.measureText(str).width<397,str)
  g.fillText(str,x,y)
 }
 function board(img,x,y,top,h,hint){
  if(!hint){
   g.drawImage(img,10,top,380,h,x+10,y,380,h)
   box(x+10,y,380,1,'#c7cadd');box(x+10,y+h,380,1,'#c7cadd')
   return
  }
  g.drawImage(img,0,top,400,h,x,y,400,h)
  g.drawImage(img,0,794,400,40,x,y+h,400,40)
 }
 return {box,label,board,save:f=>writeFileSync(f,c.toBuffer('image/png'))}
}
async function film(name,ids,top,h,miss){
 const folder=join(dest,name)
 mkdirSync(folder,{recursive:true})
 let count=0
 for(const k of (miss?['hit','miss']:['hit'])){
  const keys=ids.map(id=>k==='hit'?id:id+'-far')
  const charging=keys.some(id=>shots[id].hold)
  const times=[-1,-1,-1,-1,...(charging?[-21,-19,-17,-15,-13,-11,-9,-7,-5,-3,-3,-3]:[]),
   ...Array.from({length:16},(_,i)=>i+1),17,19,21,23,25,25,25,25,25,25,25,25,25,25,25]
  for(const t of times){
   const pic=sheet(1240,h+118)
   for(let j=0;j<3;j++){
    const id=ids[j],key=keys[j]
    const [title,desc]=data[id]
    const x=10+410*j
    const held=shots[key].hold
    const frame=t===-1?-1:t<0?held?Math.max(t,1-held):-1:t
    const reason=id==='great'?'差三格':id==='ice'||id==='bow'?'前方空列':'差两格'
    pic.label(x+200,22,title,23)
    pic.label(x+200,50,k==='miss'?'落空  ·  '+reason:desc,17,k==='miss'?red:gold,false)
    pic.board(await read(key,frame),x,69,top,h,true)
   }
   pic.save(join(folder,String(count++).padStart(3,'0')+'.png'))
  }
 }
 const args=['-v','error','-y','-framerate','12','-i',join(folder,'%03d.png'),'-an']
 execFileSync(encoder,[...args,'-filter_complex','[0:v]split[a][b];[a]palettegen=stats_mode=diff:max_colors=240[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle','-loop','0',join(dest,name+'.gif')],{windowsHide:true})
 console.log(name,count)
}
async function still(name,ids,top,h){
 const pic=sheet(1616,76+ids.length*(h+70))
 for(const [i,str] of ['出手轨迹','命中瞬间','光效消散后','落空轨迹'].entries()){
  pic.label(208+i*400,34,str,26,i===3?red:ink)
 }
 for(const [j,id] of ids.entries()){
  const [title,desc,cast,hit,miss]=data[id]
  const y=j*(h+70)+65
  pic.box(18,y,1580,1,'#dfc699')
  pic.label(208,y+32,title,23)
  pic.label(608,y+32,desc,19,gold,false)
  const result=shots[id].log.split(' sp=')[1].replace(/^\d+ /,'')
  const reason=shots[id+'-far'].log.split(' sp=')[1].replace(/^\d+ /,'')
  pic.label(1008,y+32,result,19,ink,false)
  pic.label(1408,y+32,reason,19,red,false)
  for(const [i,f] of [cast,hit,25,miss].entries()){
   pic.board(await read(i===3?id+'-far':id,f),8+i*400,y+59,top,h,false)
  }
 }
 pic.save(join(dest,name+'.png'))
}
if(!process.argv[3]||process.argv[3]==='close'){
 await still('close',['great','sword','lance'],322,410)
 await film('close',['great','sword','lance'],322,458,true)
}
if(!process.argv[3]||process.argv[3]==='range'){
 await still('range',['leaf','bow','ice'],213,560)
 await film('range',['leaf','bow','ice'],212,568,true)
}
if(!process.argv[3]||process.argv[3]==='extra'){
 await film('extra',['combo','forest','bloom'],264,516,false)
}
