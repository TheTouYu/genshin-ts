// Independent check of the actual mobile screenshots against the supplied art.
// Use the same sample grid and regions for both builds. Omit live boards & badges.
import assert from 'node:assert/strict'
import {resolve} from 'node:path'
import {createRequire} from 'node:module'
const sim=process.env.QXQY_SIMULATOR||'H:/@home/h/miliastra-beyond-simulator'
const {createCanvas,loadImage}=createRequire(resolve(sim,'studio/index.js'))('@napi-rs/canvas')
function sample(im,w,h,crop,region=()=>true){
  const ctx=createCanvas(w,h).getContext('2d')
  ctx.imageSmoothingQuality='high'
  ctx.drawImage(im,...(crop||[0,0,im.width,im.height]),0,0,w,h)
  const data=ctx.getImageData(0,0,w,h).data,values=[]
  for(let y=0;y<h;y++)for(let x=0;x<w;x++)if(region(x,y)){
    const i=(y*w+x)*4
    values.push(data[i],data[i+1],data[i+2])
  }
  return values
}
function rmse(a,b){
  assert.equal(a.length,b.length)
  assert(a.length>0)
  return Math.sqrt(a.reduce((n,v,i)=>n+(v-b[i])**2,0)/a.length)
}
// Measure the final background, including the gameplay veil. Fixed windows
// avoid the board, HUD and touch controls on the 1280 × 720 solo replay.
function scenery(frame,original){
  assert(frame.width===1280&&frame.height===720,'remeasure solo scene windows')
  const ctx=createCanvas(1280,720).getContext('2d')
  const data=()=>ctx.getImageData(0,0,1280,720).data
  ctx.imageSmoothingQuality='high'
  // H/8 overscan, center crop, same projection as view_quick.landscape().
  ctx.drawImage(original,-160,-90,1600,900)
  const ref=data()
  ctx.drawImage(frame,0,0)
  const img=data()
  let error=0,count=0,energy=0,sourceEnergy=0,aligned=0
  const windows=[[5,6,465,83],[5,190,466,360],[284,361,465,705],[810,192,1140,436],
    [992,88,1275,192],[1140,192,1275,295],[811,437,1010,530],[811,540,920,704],[934,657,1269,715]]
  for(const [left,top,right,bottom] of windows){
    for(let y=top;y<bottom;y++)for(let x=left;x<right;x++)for(let k=0;k<3;k++){
      const i=4*(y*1280+x)+k
      error+=(img[i]-ref[i])**2
      count++
      // Compare signed 10px differences. Extra noise alone can increase
      // contrast but cannot improve agreement with the original's contours.
      for(const d of [20,5*1280*4]){
        const a=img[i+d]-img[i-d],b=ref[i+d]-ref[i-d]
        energy+=a*a;sourceEnergy+=b*b;aligned+=a*b
      }
    }
  }
  return {windows:windows.length,pixels:count/3,rmse:+Math.sqrt(error/count).toFixed(2),
    contrast:+Math.sqrt(energy/sourceEnergy).toFixed(3),
    alignment:energy?+(aligned/Math.sqrt(energy*sourceEnergy)).toFixed(3):0}
}
export async function assess(dir,art,prefix=''){
  const read=k=>loadImage(resolve(art,k+'.png'))
  const shot=(suite,tag)=>loadImage(resolve(dir,prefix+suite,tag+'-mobile-16-9.png'))
  const [home,poll,source,vote]=await Promise.all([shot('solo','01-home'),shot('six','04-eight'),read('cover'),read('vote')])
  const landscape=scenery(await shot('solo','02-solo'),await read('sumeru'))
  const scores={scene:landscape.rmse}
  for(const [k,x,y,w,h] of [['title',254,5,292,78],['left',72,180,86,80],['right',645,163,93,87]]){
    const box=(im)=>sample(im,w,h,[x*im.width/800,y*im.height/450,w*im.width/800,h*im.height/450])
    scores[k]=rmse(box(home),box(source))
  }
  const side=im=>sample(im,800,450,undefined,x=>x<206||x>=594)
  scores.sides=rmse(side(home),side(source))
  const s=poll.width/1600
  for(const [k,x,l] of [['coop',.148,241],['versus',.513,827]]){
    const compare=region=>rmse(sample(vote,300,180,[vote.width*x,vote.height*.169,vote.width*.334,vote.height*.362],region),
      sample(poll,300,180,[l*s,151*s,532*s,319.2*s],region))
    scores[k]=compare((x,y)=>x>10&&x<290&&y>12&&y<158)
    // Compare eyes and expressions independently of the background and gems.
    scores[k+'Faces']=compare((x,y)=>y>48&&y<108&&((x>54&&x<114)||(x>205&&x<265)))
  }
  const inside=(x,y)=>Math.hypot(x-23.5,y-23.5)<20&&!(x>30&&y>30)
  const originals=await Promise.all(Array.from({length:8},async(_,id)=>sample(await read('avatar-'+(id+1)),48,48,undefined,inside)))
  // v10 leaves room for chat. Identify the strip by the white outer rings,
  // independently of which originals happen to match the faces inside.
  const strip=createCanvas(1600,900).getContext('2d')
  strip.drawImage(poll,0,0,1600,900)
  const rgba=strip.getImageData(0,0,1600,900).data
  const rings=xs=>xs.reduce((n,x)=>{
    for(let j=0;j<48;j++){
      const a=j*Math.PI/24
      const p=4*(Math.floor(x+66*Math.cos(a))+1600*Math.floor(754+66*Math.sin(a)))
      if(Math.min(rgba[p],rgba[p+1],rgba[p+2])>240)n++
    }
    return n
  },0)
  const centers=[Array.from({length:8},(_,i)=>461+i*(1492-461)/7),
    Array.from({length:8},(_,i)=>800+(i-3.5)*174)].sort((a,b)=>rings(b)-rings(a))[0]
  assert(rings(centers)>200,'unknown vote portrait strip')
  const slots=Array(8),portraits=[]
  let total=0
  for(let i=0;i<8;i++){
    const x=centers[i]
    const pixels=sample(poll,48,48,[(x-65.4)*s,(754-65.4)*s,130.8*s,130.8*s],inside)
    const errors=originals.map(a=>rmse(a,pixels))
    const id=errors.indexOf(Math.min(...errors))
    assert.equal(slots[id],undefined,'duplicate nearest portrait '+(id+1))
    slots[id]=i
    portraits[id]=+errors[id].toFixed(2)
    total+=errors[id]**2
  }
  scores.faces=Math.sqrt(total/8)
  return {slots,centers,portraits,landscape,scores:Object.fromEntries(Object.entries(scores).map(([k,v])=>[k,+v.toFixed(2)]))}
}
