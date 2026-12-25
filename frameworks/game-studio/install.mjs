// @status: active (2026-12-25; user-scope discovery, no replacement)
import { homedir } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { existsSync, lstatSync, realpathSync, symlinkSync, mkdirSync } from 'node:fs'
const name='game-workspace-bootstrap'
const src=realpathSync(fileURLToPath(new URL('../../.agents/skills/'+name,import.meta.url)))
if(!existsSync(join(src,'SKILL.md'))) throw Error('Missing skill')
const roots=[process.env.CODEX_HOME||join(homedir(),'.codex'),process.env.DSH_HOME||join(homedir(),'.dsh')]
for(const base of new Set(roots)){
  const dir=join(base,'skills'), dst=join(dir,name)
  if(!lstatSync(dst,{throwIfNoEntry:false}) && !process.argv.includes('--check')){
    mkdirSync(dir,{recursive:true})
    symlinkSync(src,dst,process.platform==='win32'?'junction':'dir')
  }
  if(!lstatSync(dst,{throwIfNoEntry:false})?.isSymbolicLink()||realpathSync(dst)!==src) throw Error('入口缺失或指向其他来源，已保留 '+dst)
  console.log(dst+' -> '+src)
}
