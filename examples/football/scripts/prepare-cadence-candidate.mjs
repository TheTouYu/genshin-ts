// @status: active (2026-11-30; narrow cadence candidate and guarded authorized deployment)
import assert from 'node:assert/strict'
import {readFileSync,writeFileSync,mkdirSync,copyFileSync,renameSync,existsSync} from 'node:fs'
import {resolve,dirname,join} from 'node:path'
import {createHash} from 'node:crypto'
import {spawnSync} from 'node:child_process'
import {listSkillVariables,appendSkillVariable,buildGilFile,assertHeaderInvariants} from '../../../dist/src/cli/assets_skill_variables.js'
import {buildSetTimerDuration} from '../../../dist/src/cli/assets_global_timers.js'
import {applyEntityCustomVariableUpdates} from '../../../dist/src/cli/gil_custom_variables.js'
import {createInjector} from '../../../dist/src/injector/index.js'
import {parseWireMessage} from '../../../dist/src/cli/static_assembly/wire.js'
import {parseScriptRegistry} from '../../../dist/src/cli/gil_scripts.js'
const dir=resolve(process.argv[2]??'examples/football/evidence/cadence-20261130')
const mode=process.argv[3]??'snapshot'
const save='C:/Users/Administrator/AppData/LocalLow/miHoYo/原神/BeyondLocal/110170759/Beyond_Local_Save_Level/1073741827/1073741827.gil'
const temp='C:/Users/Administrator/AppData/LocalLow/miHoYo/原神/BeyondLocal/110170759/Temp/1073741827.gil'
const hash=b=>createHash('sha256').update(b).digest('hex')
const json=(n,v)=>writeFileSync(join(dir,n+'.json'),JSON.stringify(v,null,2)+'\n')
const run=(n,args)=>{const r=spawnSync(process.execPath,args,{encoding:'utf8',maxBuffer:32*1024*1024});writeFileSync(join(dir,n+'.log'),(r.stdout??'')+(r.stderr??''));assert.equal(r.status,0,`${n}: ${r.error??r.stderr??r.stdout}`)}
mkdirSync(dir,{recursive:true})
const source=join(dir,'before.gil'),output=join(dir,'cadence.candidate.gil')
if(mode==='snapshot'){
 assert(!existsSync(source),'immutable snapshot already exists')
 const b=readFileSync(save);assert.equal(hash(b),'8a2bc3858d8004a0c87a6f538009ea3dedd466d29d1d3a86b231fea2935d0880','source changed since reviewed map')
 const slots=listSkillVariables(b.subarray(20,-4));assert(!slots.some(s=>s.id===1207959592),'new phase slot must be free')
 json('skill-inventory',slots);writeFileSync(source,b);console.log('Snapshot locked; skill slot 1207959592 free')
}else if(mode==='prepare'){
 const original=readFileSync(source);assert.equal(hash(readFileSync(save)),hash(original),'live source changed')
 let payload=appendSkillVariable(original.subarray(20,-4),{id:1207959592,name:'fb_send_phase'})
 payload=buildSetTimerDuration(payload,'fb_rtick',.18)
 writeFileSync(output,buildGilFile(original,payload))
 writeFileSync(output,applyEntityCustomVariableUpdates({gilPath:output,entityId:1077936163,updates:[{name:'fb_rfreq',type:'float',initialValue:.18},{name:'fb_rdur',type:'float',initialValue:.22}]}).bytes)
 let bytes=readFileSync(output);const graphs=[]
 for(const [id,name] of [[1082130436,'kit-loop'],[1073741828,'kit-render']]){
  const path=resolve('examples/football/dist-fb3/src-fb3',name+'.gia'),gia=readFileSync(path)
  bytes=Buffer.from(createInjector({lang:'en'}).injectBytes({gilBytes:bytes,giaBytes:gia,targetId:id}).bytes);graphs.push({id,path,sha256:hash(gia)})
 }
 assertHeaderInvariants(bytes);writeFileSync(output,bytes)
 const roots=b=>{const m=new Map();for(const f of parseWireMessage(b.subarray(20,-4))){const a=m.get(f.number)??[];a.push(f);m.set(f.number,a)}return m}
 const a=roots(original),b=roots(bytes),changedRoots=[...new Set([...a.keys(),...b.keys()])].filter(k=>!Buffer.from(JSON.stringify(a.get(k),(_,v)=>typeof v==='bigint'?String(v):v)).equals(Buffer.from(JSON.stringify(b.get(k),(_,v)=>typeof v==='bigint'?String(v):v))))
 assert(changedRoots.every(k=>[5,10,12,15].includes(k)),'unexpected changed roots')
 const script=parseScriptRegistry(bytes.subarray(20,-4))[0]
 json('candidate-manifest',{source,sourceSha256:hash(original),output,sha256:hash(bytes),bytes:bytes.length,graphs,script:{sha256:hash(Buffer.from(script.source))},changedRoots,cadence:{physics:1/15,send:.18,render:.18,duration:.22,skillSlots:40},structuralOnly:true})
 console.log(JSON.stringify({output,sha256:hash(bytes),changedRoots}))
}else if(mode==='deploy'){
 assert(process.argv.includes('--write'),'deployment requires explicit --write and current user authorization')
 const m=JSON.parse(readFileSync(join(dir,'candidate-manifest.json'))),v=JSON.parse(readFileSync(join(dir,'candidate-verification.json'))),bytes=readFileSync(output)
 assert.equal(v.status,'PASS');assert.equal(v.sha256,m.sha256);assert.equal(hash(bytes),m.sha256)
 assert.equal(hash(readFileSync(save)),m.sourceSha256,'live source changed')
 const originals=[save,temp].map(path=>({path,bytes:readFileSync(path)}))
 const backup=join(dirname(save),'.gsts','backups','football-cadence-'+new Date().toISOString().replace(/[:.]/g,'-'));mkdirSync(backup,{recursive:true})
 for(const [i,o]of originals.entries()){o.backup=join(backup,i?'Temp.gil':'Save.gil');copyFileSync(o.path,o.backup)}
 for(const o of originals)assert.equal(hash(readFileSync(o.path)),hash(o.bytes),'source changed during backup')
 // Atomic replacement per file; original bytes remain recoverable even if later read-back fails.
 for(const o of originals){const stage=o.path+'.cadence-stage';assert(!existsSync(stage));writeFileSync(stage,bytes);renameSync(stage,o.path)}
 for(const o of originals)assert.equal(hash(readFileSync(o.path)),m.sha256)
 run('actual-verification',['examples/football/scripts/verify-coop-candidate.mjs',save,dir])
 run('actual-cadence-kernel',['examples/football/scripts/verify-coop-kernel.mjs',join(dir,'candidate-loop.json'),'--cadence'])
 run('actual-save-temp-guard',['scripts/py.mjs','tools/gil-guard.py',save,'--temp',temp])
 json('deployment-manifest',{status:'PASS',deployedAt:new Date().toISOString(),save,temp,sha256:m.sha256,bytes:bytes.length,backup,originals:originals.map(o=>({path:o.path,backup:o.backup,sha256:hash(o.bytes)})),cadence:m.cadence,structuralOnly:true})
 console.log(JSON.stringify({status:'PASS',save,temp,sha256:m.sha256,backup}))
}else throw Error('unknown mode '+mode)
