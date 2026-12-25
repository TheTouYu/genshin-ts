// Inspect the local originals for a review. Never execute the commands in a log.
import {readFileSync,writeFileSync,readdirSync} from 'node:fs'
import {resolve,join} from 'node:path'
import {fileURLToPath} from 'node:url'
import {createHash} from 'node:crypto'
import {parseArgs} from 'node:util'
import assert from 'node:assert/strict'
import {auditMatrix} from '../qxqy/quick-evidence.mjs'
import {areas,checkRoutes,plan} from './iteration.mjs'
import {readReport,transfer} from '../../../frameworks/qxqy-ui/tooling/review-game.mjs'

const sha=b=>createHash('sha256').update(b).digest('hex')
const read=(dir,name)=>readFileSync(join(dir,name),'utf8')
const json=(dir,name)=>JSON.parse(read(dir,name))

export function l0Table(text) {
  const m=text.match(/^L0 PASS\s+(\d+)\/(\d+)\s+([\d.]+)s\s*$/m)
  const files=[...text.matchAll(/^ok\s+(\S+\.lua)\s+/gm)].map(x=>x[1])
  assert(m&&+m[1]===+m[2]&&+m[2]>0&&files.length===+m[2]&&new Set(files).size===files.length,'L0 record')
  return {passed:files.length,seconds:+m[3],listSha256:sha(JSON.stringify(files.sort()))}
}
export function styleTable(dir,tag,fp){
  const log=read(dir,'style.log')
  assert(log.includes(tag+' '+fp)&&log.includes('全部 textbox 通过框高/宽度判据'),'style version or textbox')
  const rows=[...log.matchAll(/^(pc-16-9|mobile-16-9) .*[\\/](cur-[\w-]+\.png) \d+KB (\d+) image nodes\s*$/gm)]
  const files=readdirSync(join(dir,'style')).filter(f=>/\.png$/.test(f))
  assert.equal(rows.length,8)
  assert.deepEqual(rows.map(m=>m[2]).sort(),files.sort())
  return rows.map(([,canvas,file,count])=>{
    const bytes=readFileSync(join(dir,'style',file))
    assert.equal(bytes.toString('ascii',12,16),'IHDR')
    assert.equal(bytes.toString('ascii',bytes.length-8,bytes.length-4),'IEND')
    return {file,canvas,images:+count,width:bytes.readUInt32BE(16),height:bytes.readUInt32BE(20),sha256:sha(bytes)}
  })
}

function batch(folder,required,allowUnsigned=false){
  const r=auditMatrix(folder,{required,archived:true})
  assert.equal(r.suites,required.length)
  if(!allowUnsigned)assert.equal(r.hashed,r.suites,'require picture digests')
  const byName=json(folder,'results.json').records.map(({suite,n,peak,time,sha256})=>{
    assert(time>0&&Number.isFinite(time))
    return {suite,n,peak,seconds:time,sha256}
  }).sort((a,b)=>a.suite<b.suite?-1:a.suite===b.suite?0:1)
  return {...r,byName}
}
export function comparison(folder,pilot,projects){
  checkRoutes()
  const all=areas.flatMap(a=>a.l1)
  const initial=batch(join(folder,'matrix'),all,true)
  const full=batch(join(folder,'sealed'),all)
  const focused=batch(pilot,plan(['pair']).l1)
  const style=styleTable(folder,initial.tag,initial.fp)
  const l0=l0Table(read(folder,'l0.log'))
  for(const r of [initial,focused]){
    assert.equal(r.fp,full.fp,'mixed Lua')
    for(const {suite,n} of r.byName)assert.equal(full.byName.find(x=>x.suite===suite)?.n,n,suite+' scene count')
  }
  const builds=projects.map(p=>readReport(resolve(p)))
  const scope=transfer(builds)
  const samples=builds.map(({out,brief,report:r})=>({
    title:brief.title,kind:brief.kind,world:brief.world,seed:brief.seed,prompt:brief.prompt,run:r.runId,
    fp:r.fp,webReadyMs:r.webReadyMs,totalMs:r.totalMs,checks:r.checks,reportSha256:sha(readFileSync(join(out,'result.json'))),
    webSha256:r.artifacts['index.html'].sha256,
  }))
  return {l0,initial,focused,full,style,scope,samples}
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
  const {positionals:[folder,pilot,...projects],values:v}=parseArgs({allowPositionals:true,options:{
    check:{type:'boolean'},out:{type:'string'},
  }})
  if(!folder||!pilot||projects.length<2)throw Error('node tools/review-batches.mjs <review directory> <pair run> <game1> <game2> [--check | --out new-file.json]')
  const result=comparison(folder,pilot,projects)
  if(v.check)assert.deepEqual(JSON.parse(JSON.stringify(result)),
    JSON.parse(readFileSync(new URL('../docs/review-3.0/batches.json',import.meta.url))),'different inputs or results')
  if(v.out)writeFileSync(resolve(v.out),JSON.stringify(result,null,2)+'\n',{flag:'wx'})
  console.log('PASS',result.l0.passed,'L0',result.full.hashed,'hashed groups',result.full.pictures,
    'images',result.style.length,'style',result.samples.map(s=>s.run).join(' '))
}
