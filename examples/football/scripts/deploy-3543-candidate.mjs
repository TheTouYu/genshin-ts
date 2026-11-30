// @status: active (2026-11-30; preview by default; --write requires this turn's user authorization)
import assert from 'node:assert/strict'
import {readFileSync, writeFileSync, copyFileSync, mkdirSync, renameSync, existsSync} from 'node:fs'
import {join, resolve, dirname} from 'node:path'
import {createHash} from 'node:crypto'
import {spawnSync} from 'node:child_process'

const dir = resolve(process.argv[2] ?? 'examples/football/evidence/session-3543-20261130')
const manifest = JSON.parse(readFileSync(join(dir,'candidate-manifest.json'),'utf8'))
const verified = JSON.parse(readFileSync(join(dir,'candidate-verification.json'),'utf8'))
const sha = b => createHash('sha256').update(b).digest('hex')
assert.equal(verified.status,'PASS'); assert.equal(verified.sha256,manifest.sha256)
const base = join(process.env.USERPROFILE,'AppData/LocalLow/miHoYo/原神/BeyondLocal/110170759')
const save = join(base,'Beyond_Local_Save_Level/1073741827/1073741827.gil')
const temp = join(base,'Temp/1073741827.gil')
const candidate = readFileSync(manifest.output)
assert.equal(sha(candidate),manifest.sha256)
const originals = [save,temp].map(path=>({path,bytes:readFileSync(path)}))
for (const o of originals) assert.equal(sha(o.bytes),manifest.sourceSha256,'editor changed source; rebuild from new snapshot')
const backup = join(dirname(save),'.gsts/backups/football-3543-'+new Date().toISOString().replaceAll(':','-'))
const report = {status:'PREVIEW',save,temp,backup,sourceSha256:manifest.sourceSha256,
  candidateSha256:manifest.sha256,bytes:candidate.length,gravity:9.8,
  changes:'four server graphs, render snapshots, native empty entity, goal listener; fb_g=9.8',
  preserved:'physics graph, timers, models, UI and Lua source'}
if (!process.argv.includes('--write')) { console.log(JSON.stringify(report,null,2)); process.exit(0) }
mkdirSync(backup,{recursive:true})
for (const [i,o] of originals.entries()) {
  const path = join(backup,i?'Temp.gil':'Save.gil'); copyFileSync(o.path,path)
  assert.equal(sha(readFileSync(path)),sha(o.bytes))
}
for (const o of originals) assert.equal(sha(readFileSync(o.path)),sha(o.bytes),'source changed while backing up')
writeFileSync(join(backup,'manifest.json'),JSON.stringify(report,null,2)+'\n')
for (const path of [save,temp]) {
  const staging = path+'.football-3543.staging'
  assert(!existsSync(staging)); writeFileSync(staging,candidate)
  assert.equal(sha(readFileSync(staging)),manifest.sha256); renameSync(staging,path)
}
for (const path of [save,temp]) assert.equal(sha(readFileSync(path)),manifest.sha256)
for (const [name,args] of [
  ['deployment-readback',['examples/football/scripts/verify-3543-candidate.mjs',dir,save,'--actual']],
  ['deployment-dual-guard',['scripts/py.mjs','tools/gil-guard.py',save,'--temp',temp]]
]) {
  const r = spawnSync(process.execPath,args,{encoding:'utf8',maxBuffer:12e6})
  writeFileSync(join(dir,name+'.log'),(r.stdout??'')+(r.stderr??''))
  assert.equal(r.status,0,name+' failed; original copies are in '+backup)
}
report.status = 'DEPLOYED-STRUCTURE-VERIFIED'; report.gameVerified = false
writeFileSync(join(dir,'deployment-manifest.json'),JSON.stringify(report,null,2)+'\n')
console.log(JSON.stringify(report,null,2))
