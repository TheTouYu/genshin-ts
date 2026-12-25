// @status: active (2026-12-25; offline check of a generated game, no project code execution)
// This detects stale copies and accidents. It is not a publisher signature.
import {readFileSync,readdirSync,lstatSync,existsSync,writeFileSync} from 'node:fs'
import {createHash} from 'node:crypto'
import {resolve,join} from 'node:path'
import assert from 'node:assert/strict'
import {moduleFingerprint} from './buildtag.mjs'
import {isMain,resolveSimRoot,TOOLING_DIR} from './paths.mjs'

const sha=buf=>createHash('sha256').update(buf).digest('hex')
const data=(dir,name)=>JSON.parse(readFileSync(join(dir,name),'utf8'))
const indexFiles=(dir,files)=>Object.fromEntries(files.sort().map(file=>{
  assert(!file.includes(':')&&!file.startsWith('/')&&!file.includes('\\')&&!file.split('/').includes('..'),file)
  const path=join(dir,file)
  assert(lstatSync(path).isFile(),file)
  const bytes=readFileSync(path)
  if(file.endsWith('.png')){
    assert(bytes.length>20000&&bytes.readUInt32BE(0)===0x89504e47&&bytes.toString('ascii',12,16)==='IHDR'&&
      bytes.toString('ascii',bytes.length-8,bytes.length-4)==='IEND','invalid image '+file)
  }
  return [file,{bytes:bytes.length,sha256:sha(bytes)}]
}))
function inventory(dir,rel=''){
  const path=join(dir,rel)
  assert(lstatSync(path).isDirectory(),path)
  return readdirSync(path,{withFileTypes:true}).flatMap(n=>{
    const name=rel?rel+'/'+n.name:n.name
    if(n.isSymbolicLink())throw Error('Unexpected link '+name)
    return n.isDirectory()?inventory(dir,name):[name]
  })
}

export function inputs(dir){
  const files=['build.config.mjs',...['lua','web','tests'].flatMap(name=>inventory(dir,name))]
  if(existsSync(join(dir,'brief.json')))files.push('brief.json')
  const sim=resolveSimRoot(process.env.QXQY_SIMULATOR).root
  const tools=['check-game','build','buildtag','pack-web','verify-game','verify-web','paths','review-game']
  const deps=['package.json','node_modules/fengari/package.json','node_modules/esbuild/package.json',
    'studio/index.js','studio/host-png.js','web/test/browser-helper.mjs']
  return {project:indexFiles(dir,files),tooling:indexFiles(TOOLING_DIR,tools.map(n=>n+'.mjs')),
    dependencies:indexFiles(sim,deps.filter(name=>existsSync(join(sim,name)))),node:process.version}
}
function outputs(dir,report){
  const files=['index.html','room.cjs','play-room.cmd']
  if(report.native)files.push(report.native.save,report.native.gia)
  return indexFiles(dir,files)
}
const evidence=(out)=>indexFiles(out,inventory(out).filter(f=>!['result.json','result.sha256'].includes(f)))
export function unchanged(a,b,where){
  if(JSON.stringify(a)===JSON.stringify(b))return
  const keys=[...new Set([...Object.keys(a),...Object.keys(b)])]
  const paths=keys.filter(k=>JSON.stringify(a[k])!==JSON.stringify(b[k]))
  throw Error('Stale '+where+' ('+paths.slice(0,6).join(', ')+'). Re-run check-game.mjs.')
}
export function seal(dir,report){
  const out=join(dir,'evidence',report.runId)
  unchanged(report.inputs,inputs(dir),'inputs')
  report.artifacts=outputs(dir,report)
  report.files=evidence(out)
  const json=JSON.stringify(report,null,2)+'\n'
  writeFileSync(join(out,'result.json'),json,{flag:'wx'})
  writeFileSync(join(out,'result.sha256'),sha(json)+'\n',{flag:'wx'})
}

export function latest(dir){
  const names=readdirSync(join(dir,'evidence')).filter(n=>/^[\da-f]{8}-\d{13}$/.test(n))
  if(!names.length)throw Error('No checked build for '+dir)
  // Never fall back to an earlier green run after a failure.
  return names.sort((a,b)=>Number(b.slice(9))-Number(a.slice(9)))[0]
}
export function readReport(dir,runId=latest(dir)){
  assert(/^[\da-f]{8}-\d{13}$/.test(runId))
  const out=join(dir,'evidence',runId)
  const bytes=readFileSync(join(out,'result.json'))
  assert.equal(readFileSync(join(out,'result.sha256'),'utf8').trim(),sha(bytes),'result changed')
  const r=JSON.parse(bytes)
  assert.equal(r.schema,2)
  assert.equal(r.runId,runId)
  assert.equal(r.device,false)
  unchanged(r.inputs,inputs(dir),'inputs')
  assert.equal(r.fp,moduleFingerprint(dir).fp)
  unchanged(r.artifacts,outputs(dir,r),'artifacts')
  unchanged(r.files,evidence(out),'evidence')
  for(const name of ['logic','room']){
    assert.equal(readFileSync(join(out,name+'.log'),'utf8').trim(),r.checks[name])
    assert(r.checks[name].startsWith('PASS'))
  }
  if(r.checks.decisions){
    const result=readFileSync(join(out,'decisions.log'),'utf8').trim().replace(/^PASS\s+/,'')
    assert.deepEqual(JSON.parse(result),r.checks.decisions)
  }
  const brief=existsSync(join(dir,'brief.json'))?data(dir,'brief.json'):null
  if(r.native){
    const s=data(out,'native/native.json'),w=data(out,'browser/web.json')
    const list=[...s.screens.filter(x=>x.file).map(x=>'native/'+x.file),...w.images.map(x=>'browser/'+x)]
    assert.deepEqual(list.sort(),Object.keys(r.files).filter(f=>f.endsWith('.png')).sort())
    assert.equal(s.fp,r.fp)
    assert.equal(w.fp,r.fp)
    assert.equal(s.inputs.length,r.checks.simulator.inputs)
    assert.equal(s.maxControls,r.checks.simulator.peak)
    assert.equal(w.states.length,r.checks.browser.states)
    assert.equal(w.images.length,r.checks.browser.images)
    assert.equal(list.length,r.checks.browser.images+r.checks.simulator.images)
    assert.deepEqual(s.canvases,['pc-16-9','mobile-16-9'])
    for(const c of s.canvases){
      for(const label of ['first','response','settled','modes','result','race','stage-6','loss'])
        assert(r.files['native/'+c+'-'+label+'.png'],c+' '+label)
      assert(s.cues.some(x=>x.canvasId===c&&x.checked.includes('mute')))
    }
    for(const file of ['P1-suggestion','P2-won','P3-late','P2-incomplete','P1-three-stars','P1-linked'])
      assert(r.files['browser/'+file+'.png'],file)
    for(const mode of ['solo','coop','race'])assert(w.states.some(t=>t.phase==='play'&&t.mode===mode))
    for(const name of ['P1','P2','P3'])assert(w.states.some(t=>t.name===name))
    assert(w.states.some(t=>t.outcome==='win'&&t.medal==='3'&&t.assisted==='false'))
    assert(w.states.some(t=>t.outcome==='win'&&t.medal==='1'&&t.assisted==='true'))
  }
  return {dir,out,brief,report:r}
}

// Scope of the claim: the paired mechanic and runner worked in different rule families.
// The observer still has to decide whether a player understood or enjoyed either game.
export function transfer(builds){
  const kinds=new Set(),worlds=new Set()
  for(const {brief,report:r} of builds){
    assert(brief&&r.native,'Need a generated, fully checked project')
    const sample=r.checks.decisions?.at(-1)
    assert(sample&&sample.kind===brief.kind&&sample.solved===6&&sample.intro===2&&
      sample.changed>=3&&sample.changed+sample.linkOffWins===4,'Missing matched counterexample')
    kinds.add(brief.kind)
    worlds.add(brief.world)
  }
  assert(kinds.size>=2&&worlds.size>=2,'Require different rules and art directions')
  return {kinds:[...kinds],worlds:[...worlds],scope:'local technical checks only',device:false,playerReview:false}
}
if(isMain(import.meta.url)){
  const args=process.argv.slice(2)
  if(!args.length)throw Error('node review-game.mjs <generated dir> [another dir with different rules and art]')
  const builds=args.map(p=>readReport(resolve(p)))
  for(const {brief,report:r} of builds)
    console.log('PASS',brief?.title||r.fp,r.runId,r.native?'dual canvas + three clients':'fast, no UI proof',
      'ready',r.webReadyMs+'ms','checked',r.totalMs+'ms','device: unverified')
  if(builds.length>1)console.log(transfer(builds))
}
