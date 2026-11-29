// @status: active (2026-11-28; explicit --write only, SHA-locked three-location deployment)
import assert from 'node:assert/strict'
import {readFileSync,writeFileSync,mkdirSync,existsSync,copyFileSync,renameSync} from 'node:fs'
import {resolve,join,dirname} from 'node:path'
import {createHash} from 'node:crypto'
import {spawnSync} from 'node:child_process'
const evidence=resolve(process.argv.find((a,i)=>i>1&&!a.startsWith('--'))??'examples/football/evidence/retest-20261128')
const manifest=JSON.parse(readFileSync(join(evidence,'candidate-manifest.json'),'utf8'))
const verified=JSON.parse(readFileSync(join(evidence,'candidate-verification.json'),'utf8'))
const sha=b=>createHash('sha256').update(b).digest('hex')
assert.equal(verified.status,'PASS');assert.equal(verified.sha256,manifest.sha256)
const base=join(process.env.USERPROFILE,'AppData/LocalLow/miHoYo/原神/BeyondLocal/110170759')
const save=join(base,'Beyond_Local_Save_Level/1073741827/1073741827.gil')
const temp=join(base,'Temp/1073741827.gil')
const external=join(dirname(save),'external_lua_file/default_import_file/fb-input.lua')
const candidate=readFileSync(manifest.output)
const lua=Buffer.from('\uFEFF'+readFileSync('examples/football/lua/fb-input.lua','utf8').replace(/^\uFEFF/,''))
assert.equal(sha(candidate),manifest.sha256);assert.equal(sha(lua),manifest.script.externalSha256)
const originals=[save,temp,external].map(path=>({path,bytes:readFileSync(path)}))
assert.equal(sha(originals[0].bytes),manifest.sourceSha256,`live map changed: ${save}`)
const stamp=new Date().toISOString().replace(/[:.]/g,'-')
const backup=join(dirname(save),'.gsts/backups','football-coop-'+stamp)
const roster=manifest.output.includes('roster-force')
const report={status:'SAFETY-GATE',mapId:1073741827,sourceSha256:manifest.sourceSha256,candidateSha256:manifest.sha256,bytes:candidate.length,backup,targets:[save,temp,external],originals:originals.map(o=>({path:o.path,sha256:sha(o.bytes)})),changes:roster?'stable two-seat roster; directed seat and full force snapshot/ack; PC priority 8m rescue; preserve scene, ball, UI and tuning':'five graphs; preplaced controls; independent player variables; display ball 6168; root12 timer 1/15',authorization:'requires explicit current-session authorization before --write'}
console.log(JSON.stringify(report,null,2))
if(!process.argv.includes('--write'))process.exit(0)
mkdirSync(backup,{recursive:true})
for(const [i,o]of originals.entries()){
 const name=['Save_Level.gil','Temp.gil','fb-input.lua'][i]
 copyFileSync(o.path,join(backup,name))
 assert.equal(sha(readFileSync(join(backup,name))),sha(o.bytes))
}
// Recheck after backups so concurrent editor saves cannot silently get lost.
for(const o of originals)assert.equal(sha(readFileSync(o.path)),sha(o.bytes),'source changed during backup')
writeFileSync(join(backup,'manifest.json'),JSON.stringify({...report,originals:originals.map(o=>({path:o.path,sha256:sha(o.bytes)}))},null,2))
for(const [i,path]of [save,temp,external].entries()){
 const data=i<2?candidate:lua,staging=path+'.football-coop-'+stamp+'.staging'
 assert(!existsSync(staging));writeFileSync(staging,data)
 assert.equal(sha(readFileSync(staging)),sha(data));renameSync(staging,path)
}
for(const [i,path]of [save,temp,external].entries())assert.equal(sha(readFileSync(path)),i<2?manifest.sha256:manifest.script.externalSha256)
const readback=spawnSync(process.execPath,['examples/football/scripts/verify-coop-candidate.mjs',save,evidence],{encoding:'utf8',maxBuffer:30*1024*1024})
writeFileSync(join(evidence,'deployment-readback.log'),(readback.stdout??'')+(readback.stderr??''))
assert.equal(readback.status,0,'deployed map independent read-back failed; see deployment-readback.log')
const guard=spawnSync(process.execPath,['scripts/py.mjs','tools/gil-guard.py',save,'--temp',temp],{encoding:'utf8'})
writeFileSync(join(evidence,'deployment-guard.log'),(guard.stdout??'')+(guard.stderr??''))
assert.equal(guard.status,0,'Save/Temp guard failed')
report.status='DEPLOYED-STRUCTURE-VERIFIED';report.scriptExternalSha256=sha(lua)
report.requires='reload map before saving; PC/mobile behavior and new render cadence require playtest'
writeFileSync(join(evidence,'deployment-manifest.json'),JSON.stringify(report,null,2)+'\n')
console.log(JSON.stringify(report,null,2))
