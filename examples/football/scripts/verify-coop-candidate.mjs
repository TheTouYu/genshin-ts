// @status: active (2026-11-28; independent read-back gate, never writes game files)
import assert from 'node:assert/strict'
import {readFileSync,writeFileSync} from 'node:fs'
import {createHash} from 'node:crypto'
import {resolve,dirname} from 'node:path'
import {spawnSync} from 'node:child_process'
import {loadDocument,buildReport} from '../../../dist/tools/parse-gil-node-graph.js'
import {exportEntities} from '../../../dist/src/cli/gil_entities.js'
import {parseWireMessage} from '../../../dist/src/cli/static_assembly/wire.js'
import {readEntityCustomVariables,readPlayerInitialCustomVariables,decodeCustomVariableValue} from '../../../dist/src/cli/gil_custom_variables.js'
import {root12Records} from '../../../dist/src/cli/assets_global_timers.js'
import {listSkillVariables} from '../../../dist/src/cli/assets_skill_variables.js'
import {parseScriptRegistry,parseScriptMounts} from '../../../dist/src/cli/gil_scripts.js'
import {readRegisteredSignalsFromGil} from '../../../dist/src/cli/gil_signals.js'
const path=resolve(process.argv[2]??'examples/football/evidence/retest-20261128/04-coop-final.candidate.gil')
const out=resolve(process.argv[3]??'examples/football/evidence/retest-20261128')
const manifest=JSON.parse(readFileSync(resolve(out,'candidate-manifest.json'),'utf8'))
const cadence=manifest.cadence??{render:1/15,duration:.1,skillSlots:39}
const roster=manifest.output.includes('roster-force')
if(roster){
 const signal=readRegisteredSignalsFromGil(path).find(s=>s.name==='fb_force')
 assert(signal,'typed force signal registered')
 const registration=JSON.parse(readFileSync(resolve(out,'signal-registration.json'),'utf8'))
 for(const key of ['sendId','monitorId','serverId','clientScriptId'])assert.equal(signal[key],registration[key])
 assert.deepEqual(signal.params.map(({name,type})=>({name,type})),registration.params)
 for(const pin of ['sendPinIndex','monitorPinIndex','serverPinIndex'])assert.equal(new Set(signal.params.map(p=>p[pin])).size,6,`distinct typed signal ${pin}`)
}
const bytes=readFileSync(path),source=readFileSync(manifest.source)
const hash=b=>createHash('sha256').update(b).digest('hex')
assert.equal(hash(bytes),manifest.sha256)
assert.equal(hash(source),manifest.sourceSha256)
const json=(name,value)=>writeFileSync(resolve(out,name+'.json'),JSON.stringify(value,(_,v)=>typeof v==='bigint'?Number(v):v,2)+'\n')
const run=(name,args,env={})=>{
 const r=spawnSync(process.execPath,args,{encoding:'utf8',maxBuffer:30*1024*1024,env:{...process.env,...env}})
 writeFileSync(resolve(out,name+'.log'),(r.stdout??'')+(r.stderr??''))
 assert.equal(r.status,0,`${name}: ${r.stderr||r.stdout||r.error}`)
 return r.stdout
}
const fields=b=>parseWireMessage(b.subarray(20,-4))
// Byte preservation of roots includes decorations, page instances and the user's
// deleted model. The only roots allowed to change are named in the manifest.
for(const field of fields(source))if(!manifest.changedRoots.includes(field.number)){
 const before=fields(source).filter(f=>f.number===field.number)
 const after=fields(bytes).filter(f=>f.number===field.number)
 assert.deepEqual(after,before,`unexpected root change ${field.number}`)
}
const previous=exportEntities(source),current=exportEntities(bytes)
assert.deepEqual(current.map(e=>e.id),previous.map(e=>e.id),'preserve full entity inventory')
for(const a of previous){
 const b=current.find(e=>e.id===a.id)
 assert.deepEqual(b,a.id===1077936163?{...a,position:[0,-60,0]}:a,`entity appearance/transform changed ${a.id}`)
}
const display=current.find(e=>e.id===1077936168),carrier=current.find(e=>e.id===1082130445)
assert.equal(display.definitionId,1077936164);assert.equal(display.auxIds.length,120)
assert(display.components.some(c=>c.type==='basicMotion'))
assert.equal(carrier.position[1],previous.find(e=>e.id===carrier.id).position[1])
const variables=id=>readEntityCustomVariables({gilPath:path,entityId:id}).variables
const value=(vars,name)=>{const v=vars.find(v=>v.name===name);assert(v,`undeclared ${name}`);return decodeCustomVariableValue(v)}
const ball=variables(1077936163)
for(const name of ['fb_rball_e','fb_rball_guid'])assert(!ball.some(v=>v.name===name))
for(const [name,expected] of [['fb_dt',1/15],['fb_rfreq',cadence.render],['fb_rdur',cadence.duration]])assert(Math.abs(Number(value(ball,name))-expected)<1e-7,name)
for(const name of ['fb_reset_tick','fb_render_active'])assert.equal(Number(value(ball,name)),0)
for(const name of ['fb_player1_e','fb_player2_e','fb_char2_e',...(roster?['fb_follow_char']:[])])assert.equal(Number(value(variables(carrier.id),name)),0)
const playerNames=['fb_pid','fb_seq','fb_key','fb_f_seq','fb_kstep','fb_ky','fb_kz','fb_t_ang','fb_t_up','fb_t_right','fb_fx','fb_fy','fb_fz','fb_kx','fb_ks','fb_t_pow']
if(roster)playerNames.push('fb_force_req','fb_force_ok')
for(const vars of [readPlayerInitialCustomVariables({gilPath:path,playerPrefabId:1086324737}).variables,...Array.from({length:9},(_,i)=>variables(1086324737+i))])for(const name of playerNames)value(vars,name)
const skills=new Set(listSkillVariables(bytes.subarray(20,-4)).map(s=>s.id))
for(let i=1207959553;i<=1207959591;i++)assert(skills.has(i),`missing skill slot ${i}`)
if(manifest.cadence)assert(skills.has(1207959592),'persistent send phase slot')
const timer=root12Records(bytes.subarray(20,-4)).find(r=>r.fields.some(f=>f.number===1&&Buffer.from(f.value).toString()==='fb_rtick'))
assert(timer)
const duration=Buffer.from(timer.fields.find(f=>f.number===2&&f.wire===5).value).readFloatLE()
assert(Math.abs(duration-cadence.render)<1e-7,'real countdown duration must match intended cadence')
const script=parseScriptRegistry(bytes.subarray(20,-4))
assert.equal(script.length,1);assert.equal(hash(Buffer.from(script[0].source)),manifest.script.sha256)
assert.deepEqual(parseScriptMounts(bytes.subarray(20,-4)),parseScriptMounts(source.subarray(20,-4)))
const doc=loadDocument(path),reports={}
for(const [id,name]of [[1082130436,'loop'],[1073741826,'listen'],[1073741828,'render'],[1073741835,'force'],[1073741834,'panel']]){
 const report=buildReport(doc,{graph:String(id),depth:0,maxItems:9999,maxPins:0})
 assert(report.graph.node_count<2000);reports[name]=report;json('candidate-'+name,report)
}
const lit=v=>v==null?undefined:typeof v!=='object'?v:'value'in v?lit(v.value):'id'in v?v.id:undefined
const drive=buildReport(doc,{composite:'fb_drive_ball',depth:0,maxItems:9999,maxPins:0})
json('candidate-drive',drive)
assert.equal(drive.target.interface.outflows.length,1)
assert.equal(drive.target.interface.outflows[0].name,'done')
for(const api of ['Add Uniform Basic Linear Motion Device','Add Uniform Basic Rotation-Based Motion Device'])assert.equal(drive.graph.nodes.filter(n=>n.api===api).length,1,api)
const queries=reports.render.graph.nodes.filter(n=>n.api==='Query Entity by GUID').map(n=>lit(n.inputs[0].value))
assert(queries.includes(1077936168));assert(!queries.includes(1077936163),'no display fallback to old state ball')
// Each execution output may have at most one successor. Mutually exclusive
// branch outputs can merge; no automatic-plus-explicit duplicate edge may exist.
for(const report of [...Object.values(reports),drive]){
 const ns=new Map(report.graph.nodes.map(n=>[n.index,n]))
 const visit=new Set(),done=new Set()
 function dfs(id){if(done.has(id))return;assert(!visit.has(id),'execution cycle '+id);visit.add(id)
  const n=ns.get(id);assert(n)
  for(const p of n.pins.filter(p=>p.kind==='OutFlow')){
   assert((p.connections?.length??0)<=1,`execution fan-out ${report.graph.id}:${id}`)
   for(const c of p.connections??[])dfs(c.id)
  }
  visit.delete(id);done.add(id)
 }
 for(const n of ns.values())dfs(n.index)
}
run('candidate-kernel-verification',['examples/football/scripts/verify-coop-kernel.mjs',resolve(out,'candidate-loop.json')])
if(!manifest.cadence)run('candidate-force-verification',['examples/football/scripts/verify-force-kit-graph.mjs',resolve(out,'candidate-force.json'),'1077936163'])
if(roster)run('candidate-roster-verification',['examples/football/scripts/verify-roster-server.mjs',out])
run('candidate-header',['scripts/py.mjs','tools/gil-header-check.py',path])
run('candidate-guard',['scripts/py.mjs','tools/gil-guard.py',path])
// These tools come from the completed repository build.
for(const item of manifest.graphs)run('candidate-refs-'+item.id,['dist/tools/check-gil-composite-refs.js',path,'--incoming',item.path])
run('candidate-var-pins',['dist/tools/scan-gil-var-pins.js',path,'--json'])
const result={status:'PASS',path,sha256:hash(bytes),bytes:bytes.length,graphs:Object.fromEntries(Object.entries(reports).map(([n,r])=>[n,r.graph.node_count])),entities:current.length,display:{id:display.id,definitionId:display.definitionId,aux:display.auxIds.length},carrierPosition:carrier.position,playerInstances:9,playerVariables:playerNames.length,skillSlots:cadence.skillSlots,timerDuration:duration,structuralOnly:true}
json('candidate-verification',result);console.log(JSON.stringify(result,null,2))
