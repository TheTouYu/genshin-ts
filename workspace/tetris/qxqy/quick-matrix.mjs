// Run the current entry path. Keep every output and reject mixed-build evidence.
import fs from 'node:fs'
import {spawn} from 'node:child_process'
import {join,resolve,dirname} from 'node:path'
import {fileURLToPath} from 'node:url'
import assert from 'node:assert/strict'
import {moduleFingerprint,buildTag} from './buildtag.mjs'
import {quickSuites} from './quick-play.mjs'

const root=resolve(dirname(fileURLToPath(import.meta.url)),'..')
const params=process.argv.slice(2)
if(params[0]==='--list'){
  console.log(quickSuites.join('\n'))
  process.exit()
}
const dir=params.shift()
assert(dir,'node qxqy/quick-matrix.mjs <new-directory> [--jobs=3] [suite ...]')
const out=resolve(dir),jobs=Number(params.find(x=>x.startsWith('--jobs='))?.slice(7)??3)
assert(Number.isInteger(jobs)&&jobs>0&&jobs<=8,'jobs must be 1…8')
const selected=params.filter(x=>!x.startsWith('--jobs='))
const suites=selected.length?selected:[...quickSuites]
assert(suites.every(x=>quickSuites.includes(x))&&suites.length===new Set(suites).size,'invalid or duplicate suite')
const tag=buildTag(root),{fp}=moduleFingerprint(root)
fs.mkdirSync(dirname(out),{recursive:true})
fs.mkdirSync(out)
const save=(name,data)=>fs.writeFileSync(join(out,name),JSON.stringify(data,null,2)+'\n')
save('inventory.json',{tag,fp,suites})
const queue=suites.slice(),records=[]
function summary(){
  const completed=records.filter(x=>!x.error)
  return {tag,fp,errors:records.length-completed.length,completed:completed.length,total:suites.length,
    pictures:completed.reduce((n,x)=>n+x.n,0),peak:Math.max(0,...completed.map(x=>x.peak)),records}
}
async function worker(){
  while(queue.length){
    const suite=queue.shift(),folder=join(out,suite)
    const start=Date.now(),args=['qxqy/v14-entry.mjs','--quick','--suite='+suite,'--out='+folder]
    const file=fs.openSync(join(out,suite+'.log'),'wx')
    const entry={suite,args}
    try{
      const child=spawn(process.execPath,args,{cwd:root,windowsHide:true,stdio:['ignore',file,file]})
      entry.status=await new Promise((done,fail)=>{child.once('error',fail);child.once('close',done)})
      assert.equal(entry.status,0,'review '+suite+'.log')
      const data=JSON.parse(fs.readFileSync(join(folder,'quick.json'),'utf8'))
      assert.equal(data.fp,fp)
      assert.equal(moduleFingerprint(root).fp,fp)
      assert.equal(buildTag(root),tag)
      assert(data.pictures.length>0,'no evidence')
      for(const p of data.pictures){
        assert.equal(p.fp,fp)
        assert.deepEqual(p.clipped,[])
        assert(p.chat.w>0&&p.chat.h>0&&p.chat.pixels===p.chat.w*p.chat.h&&!p.chat.hits.length,p.file)
        assert(fs.statSync(join(folder,p.file)).size>3000,p.file)
      }
      entry.n=data.pictures.length
      entry.peak=Math.max(...data.pictures.map(p=>p.controls))
    }catch(err){
      entry.error=String(err).slice(0,240)
    }finally{fs.closeSync(file)}
    entry.time=(Date.now()-start)/1000
    records.push(entry)
    save('results.json',summary())
    console.log(suite,entry.time+'s',entry.error??(entry.n+' shots'))
  }
}
await Promise.all(Array.from({length:Math.min(jobs,suites.length)},worker))
const result=summary()
console.log(tag,fp,result.completed+'/'+result.total,result.pictures+' images, peak '+result.peak)
if(result.errors)process.exitCode=1
