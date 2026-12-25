// @status: active (2026-12-25; the small deterministic subset of one-line requests)
import {createHash} from 'node:crypto'
import {resolve,dirname,relative,join,isAbsolute,sep} from 'node:path'
import {lstatSync,realpathSync} from 'node:fs'

import {readIntent,withVariant} from './brief-rules.mjs'
export {themeSource} from './brief-rules.mjs'

export function parseBrief(text){
  const intent=readIntent(text)
  return withVariant(intent,createHash('sha256').update(intent.prompt).digest('hex'))
}
export function checkTarget(repo,dir) {
  const full=resolve(dir)
  if(lstatSync(full,{throwIfNoEntry:false}))throw Error('目标已经存在，保留原件。请换一个新目录。')
  let parent=dirname(full)
  while(!lstatSync(parent,{throwIfNoEntry:false})&&parent!==dirname(parent))parent=dirname(parent)
  const actual=join(realpathSync(parent),relative(parent,full))
  const rel=relative(realpathSync(repo),actual)
  if(!isAbsolute(rel)&&rel!=='..'&&!rel.startsWith('..'+sep))throw Error('请选择宿主仓库外的新目录，避免技能链接递归。')
  return full
}
