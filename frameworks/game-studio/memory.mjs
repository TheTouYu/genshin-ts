// @status: active (2026-12-25; native Memo River workspaces and inheritance CLI)
import {existsSync,realpathSync} from 'node:fs'
import {dirname,join,resolve} from 'node:path'
import {execFileSync} from 'node:child_process'
import {fileURLToPath,pathToFileURL} from 'node:url'
import {homedir} from 'node:os'

const core=realpathSync.native(dirname(fileURLToPath(import.meta.url)))
const plugin=[process.env.QXQY_MEMO_RIVER,resolve(core,'../../../plugins/dsh-memo-river'),
  join(process.env.DSH_HOME||join(homedir(),'.dsh'),'profiles/desktop/node_modules/@dsh-external/dsh-memo-river')]
  .find(p=>p&&existsSync(join(p,'scripts/memo-inherit.mjs')))
export async function memory(dir,create=false,probe=''){
  if(!plugin)throw Error('找不到记忆河流。用 QXQY_MEMO_RIVER 指向本机插件目录')
  const load=p=>import(pathToFileURL(join(plugin,p)))
  const [w,{workspacePaths},{Config},{settings},{resolveProject}]=await Promise.all(
    ['lib/workspace.js','lib/runtime.js','lib/config.js','codex-adapter/config.mjs','codex-adapter/routing.mjs'].map(load))
  const options=settings(), config=Config(options.config)
  const parent=workspacePaths(core),child=workspacePaths(realpathSync.native(dir))
  const registered=w.resolveBucket(parent.hash)
  if(!registered.ok||!registered.entry.hasDb||parent.hash===child.hash)throw Error('请先配置共享经验桶 '+parent.hash)
  if(create&&!existsSync(child.dbPath)){
    try{w.acquireWorkspace(child.cwd,config)}finally{w.releaseAllWorkspaces()}
  }
  if(!existsSync(child.dbPath))throw Error('项目记忆桶尚未创建')
  const route=resolveProject(child.cwd,options)
  if(route.entry?.hash!==child.hash)throw Error('项目被路由到其他桶，保留原绑定 '+child.hash)
  const inherited=()=>w.readInheritConfig(child.root).map(s=>w.resolveBucket(s).entry?.hash)
  if(create&&!inherited().includes(parent.hash)){
    if(inherited().length>=w.INHERIT_MAX_PARENTS)throw Error('继承已满，原继承保持不变')
    execFileSync(process.execPath,[join(plugin,'scripts/memo-inherit.mjs'),'--cwd',child.cwd,'add',parent.hash],{windowsHide:true})
  }
  const parents=inherited()
  if(!parents.slice(0,w.INHERIT_MAX_PARENTS).includes(parent.hash))throw Error('共享经验继承未生效')
  const info={project:child.hash,core:parent.hash,parents}
  if(probe){
    const {federatedRecall}=await load('lib/federate.js')
    const {recallOptions}=await load('lib/injector.js')
    try{
      const ws=w.acquireWorkspace(child.cwd,config),up=w.openInheritedBuckets(ws,config)
      const options=recallOptions(config,'studio-'+child.hash,probe)
      const {outcome}=await federatedRecall(ws,up,probe,options)
      info.gate=options.gate
      info.hits=outcome.selected.filter(c=>c.srcBucket===parent.bucket).map(c=>c.title||c.fileId)
      if(!info.hits.length)throw Error('联邦检索无共享命中 '+(outcome.fallbackReason||''))
    }finally{w.releaseAllWorkspaces()}
  }
  return info
}
