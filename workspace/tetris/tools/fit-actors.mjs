import {createRequire} from 'node:module'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import {mkdirSync} from 'node:fs'
import assert from 'node:assert/strict'
import left from './actor-left.mjs'
import right from './actor-right.mjs'

const sim=process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator'
const {createCanvas,loadImage}=createRequire(resolve(sim,'studio/index.js'))('@napi-rs/canvas')
const src=await loadImage(resolve('art/quick/actors.png'))
const side=await loadImage(resolve('art/quick/keqing-side.png'))
const dir=resolve('.scratch/quick-fit')
const binary=resolve(dir,process.platform==='win32'?'actors.exe':'actors')

export function fitActors(){
  mkdirSync(dir,{recursive:true})
  execFileSync('rustc',['-O','tools/fit-actors.rs','-o',binary],{stdio:'inherit'})
  assert.equal(src.width,1254)
  assert.equal(src.height,1254)
  assert.equal(side.width,887)
  assert.equal(side.height,1774)
  return [fit(left,src,627,'L'),fit(right,side,887,'R')]
}
function fit(fn,source,width,suffix){
  const ctx=createCanvas(256,512).getContext('2d')
  const scale=256/width
  ctx.imageSmoothingQuality='high'
  ctx.drawImage(source,0,0,width,width*2,0,0,256,512)
  const img=ctx.getImageData(0,0,256,512)
  const strokes=[],names=[]
  const group=name=>names.push(name)
  const shape=kind=>(x,y,w,h,color,deg=0)=>{
    const c=parseInt(color.padStart(8,'f'),16)
    const rgba=[16,8,0,24].map(k=>((c>>>k)&255)/255)
    strokes.push([kind,names.length-1,x*scale,y*scale,w*scale*.5,h*scale*.5,deg*Math.PI/180,...rgba])
  }
  const e=shape(0),r=shape(1),t=shape(2),star=shape(3)
  const line=(x,y,u,v,w,c)=>r((x+u)/2,(y+v)/2,Math.hypot(u-x,v-y),w,c,Math.atan2(v-y,u-x)*180/Math.PI)
  fn({group,e,r,t,line,star})
  assert.deepEqual(names.map(k=>k.slice(0,-1)),['tail','body','head','lash','look','smile','lock','flower','hand'])
  const input=Buffer.concat([Buffer.from(img.data),Buffer.from(strokes.map(v=>v.join(' ')).join('\n'))])
  const rows=execFileSync(binary,[suffix],{input,encoding:'utf8',stdio:['pipe','pipe','inherit']}).trim().split(/\r?\n/)
  assert.equal(strokes.length,rows.filter(row=>Number(row.split(' ')[1])<9).length)
  return api=>{
    let last=-1
    for(const row of rows){
      const [kind,id,x,y,a,b,angle,r,g,u,alpha]=row.split(' ').map(Number)
      if(id!==last){
        if(id<9)api.group(names[id])
        else api.detail(['tail','body','head','look','hand'][id-9]+suffix)
        last=id
      }
      const tint=[alpha,r,g,u].map(v=>Math.round(v*255).toString(16).padStart(2,'0')).join('')
      api[['e','r','t','star'][kind]](x/scale,y/scale,2*a/scale,2*b/scale,tint,angle*180/Math.PI)
    }
    // Keep these tiny high-contrast landmarks after quantisation. Each is
    // bound to the relevant motion layer, including eyelid visibility.
    if(suffix==='R'){
      api.detail('headR')
      api.e(387,511,10,21,'fffaf6',34)
      api.e(388,528,13,3,'d68a75',45)
      api.detail('lookR')
      for(const [x,y] of [[337,496],[482,435]]){
        api.e(x,y,12,17,'b0461f47',-15)
        api.e(x-5,y-14,10,11,'fffcff',13)
      }
    }
  }
}
