#!/usr/bin/env node
// Capture one 12s loop per scene. Existing raw PNG sets can be rechecked
// and encoded if the complete set belongs to this exact Lua build.
import assert from 'node:assert/strict'
import {spawn} from 'node:child_process'
import {existsSync,readFileSync,writeFileSync,mkdirSync,copyFileSync} from 'node:fs'
import {join,dirname,resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import {homedir} from 'node:os'
import {buildTag,moduleFingerprint} from './buildtag.mjs'

assert(process.argv.length===3,'node qxqy/panorama-reel.mjs <directory>')
const root=resolve(dirname(fileURLToPath(import.meta.url)),'..')
const dir=resolve(process.argv[2]),fps=15,count=fps*12
const windows=join(homedir(),'.dsh/tools/ffmpeg/bin/ffmpeg.exe')
const ffmpeg=process.env.FFMPEG || (existsSync(windows)?windows:'ffmpeg')
const {fp}=moduleFingerprint(root),tag=buildTag(root)
const results=[]
const jobs=['columbina','ganyu','keqing','nahida'].flatMap(key=>
  ['home','vote','solo','multi'].map(scene=>({key,scene,id:key+'-'+scene})))
mkdirSync(dir,{recursive:true})
function run(command,args){
  return new Promise((ok,fail)=>{
    const task=spawn(command,args,{cwd:root,stdio:'inherit',windowsHide:true})
    task.once('error',fail)
    task.once('close',code=>code===0?ok():fail(Error(command+' failed '+code)))
  })
}
async function render({key,scene,id}){
  const folder=join(dir,id),file=join(folder,scene+'.json'),mp4=join(dir,id+'.mp4')
  if(!existsSync(file)){
    assert(!existsSync(folder),'partial capture, use a fresh directory: '+id)
    await run(process.execPath,['qxqy/companion-reel.mjs',folder,'--frames='+count,'--wallpaper='+key,'--scene='+scene])
  }
  const r=JSON.parse(readFileSync(file,'utf8'))
  assert.deepEqual([r.fp,r.tag,r.wallpaper,r.scene,r.width,r.height,r.fps,r.frames.length],
    [fp,tag,key,scene,1280,720,fps,count],id)
  for(const [i,f] of r.frames.entries()){
    assert.equal(f.file,scene+'-'+String(i).padStart(3,'0')+'.png')
    assert(f.strokes>0 && existsSync(join(folder,f.file)))
  }
  const closed=r.frames.filter(f=>f.joints.scene_lid.ty>0&&f.joints.scene_lid.ty<720).length
  const moving=Object.keys(r.frames[0].joints).filter(name=>
    new Set(r.frames.map(f=>JSON.stringify(f.joints[name]))).size>fps*2).length
  assert(closed>0&&closed<60&&moving>=10,id+' blink or motion stalled')
  if(scene==='multi')assert(r.packets.input>0&&r.packets.state>0)
  // These are game renderer PNGs. Keep the captured order, geometry and timing.
  const opts=['-nostdin','-loglevel','error','-xerror','-threads','3']
  if(!existsSync(mp4))await run(ffmpeg,[...opts,'-n','-framerate',String(fps),'-i',join(folder,scene+'-%03d.png'),
    '-frames:v',String(count),'-vf','scale=in_range=full:out_range=tv:out_color_matrix=bt709',
    '-c:v','libx264','-threads','3','-crf','16','-pix_fmt','yuv420p','-movflags','+faststart',
    '-colorspace','bt709','-color_trc','bt709','-color_primaries','bt709',mp4])
  await run(ffmpeg,[...opts,'-i',mp4,'-f','null','-'])
  return {id,closed,moving,packets:r.packets}
}
async function worker(){
  while(jobs.length){
    const job=jobs.shift()
    const data=await render(job)
    results.push(data)
    console.log('checked',data.id,data.closed,'closed frames',data.moving,'moving groups')
  }
}
await Promise.all(Array.from({length:3},worker))
assert.equal(moduleFingerprint(root).fp,fp)
assert.equal(buildTag(root),tag)
writeFileSync(join(dir,'panorama.json'),JSON.stringify({tag,fp,fps,count,results},null,2)+'\n')
copyFileSync(join(root,'qxqy/panorama-review.html'),join(dir,'review.html'))
console.log('PASS',fp,results.length,'clips',join(dir,'review.html'))
