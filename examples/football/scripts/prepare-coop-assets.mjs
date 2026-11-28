// @status: active (2026-11-28; offline-only asset preparation)
import assert from 'node:assert/strict'
import {readFileSync,writeFileSync} from 'node:fs'
import {applyCustomPrefabInitialCustomVariableDeclarations as prefab,syncPlayerCustomVariableDeclarations as sync,applyEntityCustomVariableDeclarations as entity,applyEntityCustomVariableUpdates as update,removeEntityCustomVariableDeclarations as remove,readPlayerInitialCustomVariables,readEntityCustomVariables} from '../../../dist/src/cli/gil_custom_variables.js'
import {listSkillVariables,appendSkillVariable,buildGilFile} from '../../../dist/src/cli/assets_skill_variables.js'
import {buildSetTimerDuration} from '../../../dist/src/cli/assets_global_timers.js'
const path=process.argv[2], output=process.argv[3]
assert(path&&output)
writeFileSync(output,readFileSync(path))
const save=r=>writeFileSync(output,r.bytes)
const decl=(name,type,initialValue)=>({name,type,initialValue})
const playerVars=[...['fb_pid','fb_seq','fb_key','fb_f_seq'].map(n=>decl(n,'int',0n)),decl('fb_kstep','int',1n),...['fb_ky','fb_kz','fb_t_ang','fb_t_up','fb_t_right','fb_fx','fb_fy','fb_fz'].map(n=>decl(n,'float',0)),...['fb_kx','fb_ks','fb_t_pow'].map(n=>decl(n,'float',1))]
save(prefab({gilPath:output,prefabId:1086324737,declarations:playerVars}))
const synchronized=sync({gilPath:output,playerPrefabId:1086324737,declarations:playerVars});save(synchronized)
assert.equal(synchronized.synchronizedInstanceCount,9)
for(let id=1086324737;id<=1086324745;id++){
 const vars=readEntityCustomVariables({gilPath:output,entityId:id}).variables
 for(const d of playerVars)assert(vars.some(v=>v.name===d.name&&v.type===d.type),`player ${id}: ${d.name}`)
}
save(entity({gilPath:output,entityId:1082130445,declarations:['fb_player1_e','fb_player2_e','fb_char2_e'].map(n=>decl(n,'entity',0))}))
save(entity({gilPath:output,entityId:1077936163,declarations:[decl('fb_render_active','int',0n),decl('fb_reset_tick','int',0n)]}))
save(update({gilPath:output,entityId:1077936163,updates:[decl('fb_dt','float',1/15),decl('fb_rfreq','float',1/15),decl('fb_rdur','float',.1)]}))
const deleted=remove({gilPath:output,entityId:1077936163,names:['fb_rball_guid','fb_rball_e']});save(deleted)
assert.equal(deleted.removed.length,2)
let bytes=readFileSync(output), payload=bytes.subarray(20,-4)
// Global countdown duration is a root12 asset, not linked to fb_rfreq merely
// because the variable exists. Keep the real timer and its displayed value aligned.
payload=buildSetTimerDuration(payload,'fb_rtick',1/15)
const existing=listSkillVariables(payload),used=new Set(existing.map(v=>v.id))
for(let id=1207959553;id<=1207959591;id++)if(!used.has(id))payload=appendSkillVariable(payload,{id,name:'足球状态_'+(id-1207959552)})
bytes=buildGilFile(bytes,payload);writeFileSync(output,bytes)
writeFileSync(output+'.assets.json',JSON.stringify({playerPrefab:1086324737,playerInstances:9,playerVars,removed:deleted.removed,skillVariables:listSkillVariables(payload)},(_,v)=>typeof v==='bigint'?Number(v):v,2))
console.log(JSON.stringify({output,bytes:bytes.length,playerInstances:9,playerVars:playerVars.length,skillVariables:listSkillVariables(payload).length}))

