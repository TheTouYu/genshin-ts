import {readFileSync,writeFileSync} from 'node:fs'
import {join,resolve} from 'node:path'
import {createRequire} from 'node:module'
import assert from 'node:assert/strict'
// Encode actual captures without synthetic in-between frames. Each ANMF is
// an opaque 1280 × 720 keyframe, with time rounded over the entire sequence.
const sim=process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator'
const {createCanvas,loadImage}=createRequire(resolve(sim,'studio/index.js'))('@napi-rs/canvas')
assert(process.argv[2],'usage: node qxqy/actor-reel.mjs <shot-style actors output>')
const dir=resolve(process.argv[2])
const {fps,frames,fp,prefix='frame'}=JSON.parse(readFileSync(join(dir,'actors.json')))
assert(Number.isInteger(fps)&&fps>0&&fps<=60)
assert(/^[\w-]+$/.test(prefix))
const canvas=createCanvas(1280,720)
const ctx=canvas.getContext('2d')
const pack=(n,l=4)=>{const b=Buffer.alloc(l);b.writeUIntLE(n,0,l);return b}
function chunk(key,...parts){
 const p=Buffer.concat(parts)
 return Buffer.concat([Buffer.from(key),pack(p.length),p,Buffer.alloc(p.length%2)])
}
for(const section of ['home','skill']){
 const data=[chunk('VP8X',pack(2),pack(1279,3),pack(719,3)),chunk('ANIM',Buffer.alloc(6))]
 let i=0
 for(const f of frames.filter(f=>f.section===section)){
  assert(/^\d+$/.test(f.name))
  const img=await loadImage(join(dir,prefix+'-'+f.name+'.png'))
  assert.equal(img.width,1280);assert.equal(img.height,720)
  ctx.drawImage(img,0,0)
  const raw=canvas.toBuffer('image/webp',91)
  let payload
  for(let pos=12;pos<raw.length;){
   const len=raw.readUInt32LE(pos+4)
   const end=pos+8+len+len%2
   if(raw.toString('ascii',pos,pos+4)==='VP8 ')payload=raw.subarray(pos,end)
   pos=end
  }
  assert(payload)
  const ms=Math.round((i+1)*1000/fps)-Math.round(i*1000/fps)
  data.push(chunk('ANMF',Buffer.alloc(6),pack(1279,3),pack(719,3),pack(ms,3),pack(2,1),payload))
  i++
 }
 assert(i>1,'missing frames for '+section)
 const stream=chunk('RIFF',Buffer.from('WEBP'),...data)
 writeFileSync(join(dir,section+'.webp'),stream)
 console.log(fp,section,i,stream.length)
}
