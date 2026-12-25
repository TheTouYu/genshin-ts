// Assemble a local frame reader. Keep all source pixels and timestamps outside Git.
import assert from 'node:assert/strict'
import {readFileSync,writeFileSync,readdirSync,mkdirSync,copyFileSync,constants} from 'node:fs'
import {join,dirname} from 'node:path'
const [folder,out]=process.argv.slice(2)
if(!folder||!out)throw Error('node tools/film-study/build.mjs <measure directory> <new.html>')
const read=n=>readFileSync(join(folder,n),'utf8')
const report=JSON.parse(read('events.json'))
const times=read('time.csv').trim().split('\n').slice(1).map((row,k)=>{
  const [i,t,,delta]=row.split(',').map(Number);assert(i===k);return [t,Math.round(1000*delta)/10]
})
assert.equal(times.length,report.frames)
const atlas={},dst=join(dirname(out),'stills')
mkdirSync(dst)
for(const name of readdirSync(join(folder,'frames'))){
  const id=Number(name.split('.')[0])
  assert(name===id+'.jpg'&&times[id])
  copyFileSync(join(folder,'frames',name),join(dst,name),constants.COPYFILE_EXCL)
  atlas[id]='stills/'+name
}
for(const [a,b] of report.spans)for(let i=a;i<=b;i++)assert(atlas[i])
for(const i of report.stills)assert(atlas[i])
const html=readFileSync(new URL('./reader.html',import.meta.url),'utf8').replace('/*EVIDENCE*/',()=>JSON.stringify({atlas,times,report}))
writeFileSync(out,html,{flag:'wx'})
console.log(Object.keys(atlas).length,'frames linked',Buffer.byteLength(html),'bytes')
