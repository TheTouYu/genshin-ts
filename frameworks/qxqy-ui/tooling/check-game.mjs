// @status: active (2026-12-25; self-contained production artifact + graded verification)
import {spawnSync} from 'node:child_process'
import {createHash} from 'node:crypto'
import {join,resolve} from 'node:path'
import {mkdirSync,readFileSync,writeFileSync,existsSync} from 'node:fs'
import {build} from './build.mjs'
import {packWeb} from './pack-web.mjs'
import {verifyGame} from './verify-game.mjs'
import {verifyWeb} from './verify-web.mjs'
import {isMain} from './paths.mjs'
import {moduleFingerprint} from './buildtag.mjs'

export async function checkGame(project,{fast=false}={}){
  const dir=resolve(project),started=Date.now()
  for(const file of ['tests/play.lua','tests/room.mjs','web/client.lua','build.config.mjs'])
    if(!existsSync(join(dir,file)))throw Error('Not a 2d-ui project, missing '+file)
  const {fp}=moduleFingerprint(dir)
  const runId=fp+'-'+started
  const out=join(dir,'evidence',runId)
  mkdirSync(out,{recursive:true})
  const report={schema:1,fp,runId,checks:{},artifacts:{},native:false,device:false}
  function run(k,bin,args){
    const p=spawnSync(bin,args,{cwd:dir,encoding:'utf8',windowsHide:true,timeout:60_000})
    writeFileSync(join(out,k+'.log'),[p.stdout,p.stderr].filter(Boolean).join('\n'))
    if(p.error||p.status!==0||!p.stdout.includes('PASS'))
      throw Error(k+' failed '+(p.error?.message||p.stderr.slice(-900)||p.status))
    console.log(p.stdout.trim())
    report.checks[k]=p.stdout.trim()
  }
  const lua=[process.env.LUA_BIN,'lua53','lua5.3','lua'].filter(Boolean).find(bin=>{
    const v=spawnSync(bin,['-v'],{encoding:'utf8',windowsHide:true})
    return v.status===0&&/Lua 5\.3/.test(v.stdout+v.stderr)
  })
  if(!lua)throw Error('Lua 5.3 required. Set LUA_BIN or install lua53.')
  run('logic',lua,['tests/play.lua'])
  if(existsSync(join(dir,'tests/decisions.lua'))){
    run('decisions',lua,['tests/decisions.lua'])
    report.checks.decisions=JSON.parse(report.checks.decisions.replace(/^PASS\s+/,''))
  }
  packWeb(dir)
  run('room',process.execPath,['tests/room.mjs'])
  report.webReadyMs=Date.now()-started
  console.log('[play]',join(dir,'index.html'))
  if(!fast) {
    const meta=await build({project:dir,config:join(dir,'build.config.mjs'),sim:process.env.QXQY_SIMULATOR})
    if(meta.fp!==fp)throw Error('Lua changed mid-build')
    report.native={save:meta.saveRel,gia:meta.giaRel,scripts:meta.scripts,templates:meta.templates}
    const s=await verifyGame(dir,join(out,'native'))
    report.checks.simulator={canvases:s.canvases,images:s.screens.filter(t=>t.file).length,inputs:s.inputs.length,peak:s.maxControls}
    const w=await verifyWeb(dir,join(out,'browser'))
    report.checks.browser={images:w.images.length,states:w.states.length}
  }
  if(moduleFingerprint(dir).fp!==fp)throw Error('Inputs changed while checking')
  const artifacts=['index.html','room.cjs','play-room.cmd']
  if(!fast)artifacts.push(report.native.save,report.native.gia)
  for(const file of artifacts){
    const bytes=readFileSync(join(dir,file))
    report.artifacts[file]={bytes:bytes.length,sha256:createHash('sha256').update(bytes).digest('hex')}
  }
  report.totalMs=Date.now()-started
  writeFileSync(join(out,'result.json'),JSON.stringify(report,null,2)+'\n')
  console.log('[evidence]',join(out,'result.json'),report.totalMs+'ms')
  return report
}
if(isMain(import.meta.url)){
  if(!process.argv[2])throw Error('node check-game.mjs <project> [--fast]')
  await checkGame(process.argv[2],{fast:process.argv.includes('--fast')})
}
