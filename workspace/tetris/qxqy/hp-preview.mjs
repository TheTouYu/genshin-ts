// Encode the PC HUD from the --suite=burgeon --hp-preview replay, without tweening screenshots.
import assert from 'node:assert/strict'
import {createRequire} from 'node:module'
import {resolve} from 'node:path'
import {readdirSync,writeFileSync} from 'node:fs'

const [dir,output]=process.argv.slice(2)
assert(dir && output,'node qxqy/hp-preview.mjs <frames> <new.gif>')
const sim=process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator'
const {createCanvas,loadImage,GifEncoder}=createRequire(resolve(sim,'studio/host-png.js'))('@napi-rs/canvas')
const files=readdirSync(dir).filter(f=>/^hp-\d+-pc-16-9\.png$/.test(f)).sort()
assert.deepEqual(files,Array.from({length:25},(_,i)=>'hp-'+String(i).padStart(2,'0')+'-pc-16-9.png'))
const w=600,h=208,ctx=createCanvas(w,h).getContext('2d')
const gif=new GifEncoder(w,h,{repeat:0,quality:2})
const widths=[]
for(const [i,name] of files.entries()){
  const img=await loadImage(resolve(dir,name))
  assert(img.width===1600 && img.height===900)
  ctx.drawImage(img,1145,12,300,104,0,0,w,h)
  const data=ctx.getImageData(0,0,w,h).data
  let orange=0
  // Exclude the amber heart to the left of the track.
  for(let x=140;x<530;x++){
    const j=(134*w+x)*4
    if(data[j]>240 && data[j+1]<195 && data[j+2]<110)orange++
  }
  widths.push(orange)
  // Hold the ends for reading. The intermediate frames are two 30 Hz simulation ticks apart.
  gif.addFrame(Buffer.from(data),w,h,{delay:i===0?700:i===24?800:i%3===0?60:70})
}
assert(widths[0]===0 && Math.max(...widths)>20 && widths.at(-1)===0,'check loss segment '+widths)
console.log('loss pixels at 2x',widths.join(','))
writeFileSync(output,gif.finish(),{flag:'wx'})
