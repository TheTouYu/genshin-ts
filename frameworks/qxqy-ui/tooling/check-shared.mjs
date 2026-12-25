// @status: active (2026-12-25; compare before copying the UI framework)
import {readFileSync} from 'node:fs'
import {resolve,join} from 'node:path'
import {TOOLING_DIR,isMain} from './paths.mjs'

const root=resolve(TOOLING_DIR,'../../..')
export const modules=['platform','view_layers','view_node','render','scenes','app','view_kit']

// Includes the three shipped in the small game, and four used when extending it.
// Deliberately no normalisation. The shell synchroniser also uses cmp.
export function checkShared(read=readFileSync){
  const errors=[]
  for(const name of modules){
    const a=join(root,'frameworks/qxqy-ui/lua/qxqy_ui',name+'.lua')
    const b=join(root,'workspace/tetris/lua/tetris',name+'.lua')
    try {
      if(!read(a).equals(read(b))) errors.push('DRIFT '+name)
    } catch(e) {errors.push(name+' '+e.message)}
  }
  if(errors.length)throw Error(errors.join('\n')+'\n先核对两侧差异和现有修改，再按 frameworks/qxqy-ui/sync-check.sh 的方向同步，复跑框架自测。')
  return modules.length
}
if(isMain(import.meta.url)){
  if(process.argv[2]==='--list')console.log(modules.join(' '))
  else console.log('PASS',checkShared(),'shared Lua modules')
}
