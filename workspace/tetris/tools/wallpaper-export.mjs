#!/usr/bin/env node
// node tools/wallpaper-export.mjs .scratch/wallpaper-637e/export [columbina|ganyu|keqing|nahida]
// Quick preview of one complete loop: add --fps=6 --width=836 and use a new output directory.
import assert from 'node:assert/strict'
import {spawn} from 'node:child_process'
import {existsSync,mkdirSync,readFileSync,statSync} from 'node:fs'
import {createRequire} from 'node:module'
import {homedir} from 'node:os'
import {join,resolve} from 'node:path'
import {pipeline} from 'node:stream/promises'
import {fileURLToPath,pathToFileURL} from 'node:url'
import {parseArgs} from 'node:util'
import {createContext,runInContext} from 'node:vm'

const sim=process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator'
const {createCanvas,loadImage,Path2D,ImageData}=createRequire(resolve(sim,'studio/index.js'))('@napi-rs/canvas')
const art=fileURLToPath(new URL('../art/wallpapers/',import.meta.url))
const keys=['columbina','ganyu','keqing','nahida']
const bundled=join(homedir(),'.dsh','tools','ffmpeg','bin','ffmpeg.exe')
const ffmpeg=process.env.FFMPEG_PATH || (existsSync(bundled)?bundled:'ffmpeg')
const duration=12

export function loadScene(){
  const scope=createContext({Path2D,ImageData,OffscreenCanvas:function(w,h){return createCanvas(w,h)}})
  for(const name of ['eyes.js','breeze.js','motif.js','scene.js']){
    const filename=join(art,name)
    runInContext(readFileSync(filename,'utf8'),scope,{filename})
  }
  assert.equal(typeof scope.Wallpaper?.draw,'function','scene.js must expose Wallpaper.draw')
  return scope.Wallpaper
}

export async function encode({wallpaper,image,clean,key,file,width=1672,fps=30}){
  assert(Number.isInteger(width)&&width>=2&&width%2===0,'--width must be a positive even integer')
  assert(Number.isSafeInteger(fps)&&fps>0,'--fps must be a positive integer')
  const height=2*Math.round(width*940/1672/2)
  const canvas=createCanvas(width,height)
  const ctx=canvas.getContext('2d')
  const frames=duration*fps
  // Sample [0,12) exactly. The first frame of the next loop supplies t=12.
  async function* pixels(){
    for(let i=0;i<frames;i++){
      ctx.save()
      wallpaper.draw(ctx,image,key,i/fps,clean)
      ctx.restore()
      // data() aliases Skia's surface. Own each frame until the pipe drains.
      yield Buffer.from(canvas.data())
    }
  }
  console.log(key,width+'x'+height,fps+' fps',frames+' frames',file)
  const child=spawn(ffmpeg,[
    '-hide_banner','-loglevel','error','-n','-progress','pipe:1','-nostats',
    '-f','rawvideo','-pix_fmt','rgba','-s:v',width+'x'+height,'-framerate',String(fps),'-i','pipe:0',
    '-an','-vf','scale=in_range=full:out_range=limited:out_color_matrix=bt709:flags=lanczos+accurate_rnd,'+
      'setparams=range=tv:colorspace=bt709:color_primaries=bt709:color_trc=bt709',
    '-c:v','libx264','-threads','4','-preset','medium','-crf','16','-pix_fmt','yuv420p',
    '-movflags','+faststart',file
  ],{windowsHide:true,stdio:['pipe','pipe','inherit']})
  let progress=''
  child.stdout.setEncoding('utf8').on('data',data=>{progress+=data})
  const done=new Promise((ok,fail)=>{
    child.once('error',fail)
    child.once('close',code=>code===0?ok():fail(new Error('FFmpeg failed for '+key+' (exit '+code+')')))
  })
  try{
    await Promise.all([done,pipeline(pixels(),child.stdin)])
  }catch(error){
    child.kill()
    throw error
  }
  const encoded=Array.from(progress.matchAll(/^frame=(\d+)/gm)).at(-1)
  assert.equal(Number(encoded?.[1]),frames,key+' frame count')
  console.log(key,'done',statSync(file).size,'bytes')
}

if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
  const {values,positionals}=parseArgs({allowPositionals:true,options:{
    fps:{type:'string',default:'30'},width:{type:'string',default:'1672'}
  }})
  const [dir,which]=positionals
  assert(dir&&positionals.length<=2&&(!which||keys.includes(which)),
    'Usage: node tools/wallpaper-export.mjs <output> ['+keys.join('|')+'] [--fps=30] [--width=1672]')
  const jobs=(which?[which]:keys).map(key=>({key,file:resolve(dir,key+'.mp4')}))
  for(const {file} of jobs)assert(!existsSync(file),'Choose a new output directory. Already exists: '+file)
  mkdirSync(dir,{recursive:true})
  console.log('FFmpeg',ffmpeg)
  const wallpaper=loadScene()
  for(const {key,file} of jobs){
    const image=await loadImage(join(art,key+'.png'))
    const clean=key==='columbina'?null:await loadImage(join(art,key+'-clean.png'))
    await encode({wallpaper,image,clean,key,file,width:Number(values.width),fps:Number(values.fps)})
  }
}
