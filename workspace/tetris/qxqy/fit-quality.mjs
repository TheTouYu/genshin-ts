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
export async function assess(dir,art,prefix=''){
  const read=k=>loadImage(resolve(art,k+'.png'))
  const shot=(suite,tag)=>loadImage(resolve(dir,prefix+suite,tag+'-mobile-16-9.png'))
  const [home,poll,source,vote]=await Promise.all([shot('solo','01-home'),shot('six','04-eight'),read('cover'),read('vote')])
  const scores={}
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
  const slots=Array(8)
  let total=0
  for(let i=0;i<8;i++){
    const x=800+(i-3.5)*174
    const pixels=sample(poll,48,48,[(x-65.4)*s,(754-65.4)*s,130.8*s,130.8*s],inside)
    const errors=originals.map(a=>rmse(a,pixels))
    const id=errors.indexOf(Math.min(...errors))
    assert.equal(slots[id],undefined,'duplicate nearest portrait '+(id+1))
    slots[id]=i
    total+=errors[id]**2
  }
  scores.faces=Math.sqrt(total/8)
  return {slots,scores:Object.fromEntries(Object.entries(scores).map(([k,v])=>[k,+v.toFixed(2)]))}
}