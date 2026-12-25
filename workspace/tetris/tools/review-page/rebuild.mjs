// Reproduce from a clean, caller-named directory. No dependency on an earlier
// scratch directory. No game save, live map, remote room or git branch is modified.
import {mkdirSync,writeFileSync} from 'node:fs'
import {join,resolve} from 'node:path'
import {execFileSync} from 'node:child_process'
import {fileURLToPath} from 'node:url'
import {checkTarget} from '../../../../frameworks/qxqy-ui/tooling/game-brief.mjs'

export function rebuild(target,samples){
  const project=fileURLToPath(new URL('../../',import.meta.url))
  const repo=resolve(project,'../..')
  const folder=checkTarget(repo,target)
  mkdirSync(folder,{recursive:true})
  const execute=(args,opts={})=>execFileSync(process.execPath,args,{windowsHide:true,cwd:project,stdio:'inherit',...opts})
  const games=['tide','grove'].map((x,i)=>{
    const dir=join(folder,x)
    execute([join(repo,'scripts','create-game.mjs'),samples[i].prompt,'--dir',dir,'--no-git'])
    return dir
  })
  const style=execute(['qxqy/shot-style.mjs','all','cur','--fresh','--out='+join(folder,'style')],
    {stdio:['ignore','pipe','inherit']})
  writeFileSync(join(folder,'style.log'),style,{flag:'wx'})
  execute(['qxqy/quick-matrix.mjs','--list'])
  execute(['qxqy/quick-matrix.mjs',join(folder,'sealed'),'--jobs=3','gift','together','six'])
  return {folder,games}
}
