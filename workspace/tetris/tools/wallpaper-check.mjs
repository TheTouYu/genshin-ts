// Compare actual decoded scene pixels including the frame straddling the loop.
import assert from 'node:assert/strict'
import {mkdirSync,writeFileSync} from 'node:fs'
import {createRequire} from 'node:module'
import {join,resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import {loadScene} from './wallpaper-export.mjs'

const sim=process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator'
const {createCanvas,loadImage}=createRequire(resolve(sim,'studio/index.js'))('@napi-rs/canvas')
const root=fileURLToPath(new URL('../art/wallpapers/',import.meta.url))
const dir=process.argv[2]
if(dir)mkdirSync(dir,{recursive:true})
const wallpaper=loadScene()
const screen=createCanvas(1672,940),c=screen.getContext('2d')
const sheet=createCanvas(1254,940),grid=sheet.getContext('2d')
const scenes={columbina:[.97,3.21,8.25],keqing:[0,1.77,5.1],ganyu:[0,5.91,6.87],nahida:[0,1.19,4]}
function distance(a,b){
  let sum=0
  for(let i=0;i<a.length;i+=4)sum+=Math.abs(a[i]-b[i])+Math.abs(a[i+1]-b[i+1])+Math.abs(a[i+2]-b[i+2])
  return sum*4/a.length/3
}
for(const [row,[key,times]] of Object.entries(scenes).entries()){
  const image=await loadImage(join(root,key+'.png'))
  const clean=key==='columbina'?null:await loadImage(join(root,key+'-clean.png'))
  function render(t){
    c.clearRect(0,0,screen.width,screen.height)
    wallpaper.draw(c,image,key,t,clean)
    assert.equal(c.getTransform().a,1)
    const rgba=Buffer.from(screen.data())
    for(let i=3;i<rgba.length;i+=4)if(rgba[i]!==255)assert.fail(key+' transparent pixel, t='+t+' byte '+i)
    return rgba
  }
  const start=render(0)
  assert(start.equals(render(12)),key+' loop endpoint differs')
  const wrap=distance(start,render(12-1/30)),step=distance(start,render(1/30))
  assert(wrap>0&&wrap<step*2+.2,key+' jump at loop boundary')
  const samples=times.map((t,col)=>{
    const diff=distance(start,render(t))
    grid.drawImage(screen,418*col,235*row,418,235)
    if(dir)writeFileSync(join(dir,key+'-'+col+'.jpg'),screen.toBuffer('image/jpeg',94))
    return diff
  })
  assert(Math.max(...samples)>1,key+' static frames')
  console.log(key,'loop=identical','wrap/next',wrap.toFixed(3),step.toFixed(3),'keyframes',samples.map(x=>x.toFixed(2)))
}
// The contact sheet is just for a quick framing review. Use native crops for eyes.
if(dir){
  writeFileSync(join(dir,'overview.jpg'),sheet.toBuffer('image/jpeg',91))
}
