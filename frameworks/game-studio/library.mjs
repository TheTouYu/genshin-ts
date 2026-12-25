// @status: active (2026-12-25; reviewed host examples + explicit local contributions)
import {dirname,join,resolve,relative,isAbsolute,sep} from 'node:path'
import {fileURLToPath} from 'node:url'
import {homedir} from 'node:os'
import {existsSync,readFileSync,readdirSync,realpathSync,mkdirSync,writeFileSync,statSync,lstatSync} from 'node:fs'
import {createHash} from 'node:crypto'
import {execFileSync} from 'node:child_process'
import {rows as sessionRows} from '../../scripts/review-sessions.mjs'

export const here=dirname(fileURLToPath(import.meta.url)),host=resolve(here,'../..')
export const read=p=>readFileSync(p,'utf8')
export const json=p=>JSON.parse(read(p))
export const sha=p=>createHash('sha256').update(readFileSync(p)).digest('hex')
export const roots={H:host,T:join(host,'workspace/tetris'),
  F:resolve(process.env.QXQY_FOOTBALL||join(host,'../teyvat-football'),'examples/football'),
  G:resolve(process.env.QXQY_FORGE||join(host,'../plugins/dsh-forge-pack/kit/game-forge'))}
const folders={H:'e63d5be23e11a8a5',T:'65febdc15cc98868',F:'fe67a4eecf6af7a0',G:'9728a98983c627b2'}
export const catalog=json(join(here,'catalog.json'))
const lessons=json(join(here,'lessons.json'))
const shelf=process.env.QXQY_GAME_SHELF||join(homedir(),'.agents','game-studio','library')
export const run=(program,args,cwd=host)=>execFileSync(program,args,{cwd,windowsHide:true,encoding:'utf8',maxBuffer:4<<20,timeout:55000}).trim()
export const node=(args,cwd)=>run(process.execPath,args,cwd)
export function safe(dir,rel){
  const path=resolve(dir,rel),key=relative(realpathSync(dir),realpathSync(path))
  if(!key||key==='..'||key.startsWith('..'+sep)||isAbsolute(key))throw Error('引用必须在本项目内 '+rel)
  return path
}
function checked(dir,rel){
  if(!/^(docs|tests|lua|game|kit|art)\/[\p{L}\p{N}._ /-]+\.(md|lua|ts|mjs|json|png|webp|svg)$/u.test(rel)||rel.split('/').some(s=>s.startsWith('.')))throw Error('仅登记项目源码、说明、测试或设计稿 '+rel)
  const file=safe(dir,rel)
  if(!statSync(file).isFile()||statSync(file).size>20e6)throw Error('需小于 20 MB 的独立文件')
  return sha(file)
}
export function share(dir,rel){
  const {id,topic,use,files,evidence}=json(safe(dir,rel))
  if(typeof id!=='string'||!/^[a-z][a-z0-9-]{2,55}$/.test(id)||catalog.some(c=>c.id===id||c.group===id))throw Error('请用独立英文短名')
  for(const val of [topic,use,evidence])if(typeof val!=='string'||!val.trim()||val.length>500)throw Error('需要 topic、use、evidence')
  if(!Array.isArray(files)||files.length<2||files.length>12||!files.some(f=>f.startsWith('tests/'))||!files.some(f=>!f.startsWith('tests/')))throw Error('请附 2–12 个来源，含测试和实现或设计')
  const hashes=files.map(rel=>checked(dir,rel))
  const card={id,topic,origin:dir,files,use,evidence,hashes,kit:[],folder:json(join(dir,'.agents/studio.json')).project}
  mkdirSync(shelf,{recursive:true})
  const target=join(shelf,id+'.json')
  if(existsSync(target)&&read(target)===JSON.stringify(card,null,2))return target
  writeFileSync(target,JSON.stringify(card,null,2),{flag:'wx'})
  return target
}
export function library(){
  const extra=[]
  if(existsSync(shelf))for(const f of readdirSync(shelf).filter(s=>s.endsWith('.json'))){
    try{
      const a=json(join(shelf,f))
      if(a.id+'.json'!==f||!isAbsolute(a.origin)||a.files.some((r,i)=>checked(a.origin,r)!==a.hashes[i]))throw Error('文件变更')
      extra.push({...a,kit:[],test:null,custom:true})
    }catch(e){console.warn('回灌条目需复核',f,e.message)}
  }
  return [...catalog,...extra]
}
export function find(query){
  const words=query.toLowerCase().split(/[\s,，、。？?!]+/).filter(Boolean)
  return library().map(c=>{
    const terms=[c.id,...c.topic.toLowerCase().split(/\s+/)]
    // Specific phrases such as “信号交换” should beat generic substring matches such as “多人”.
    const score=words.reduce((n,w)=>n+(w===c.id?100:Math.max(...terms.map(t=>
      w===t?16:w.includes(t)?Math.min(15,4+t.length):t.includes(w)?3:0))),0)
    return {c,score}
  }).filter(v=>v.score).sort((a,b)=>b.score-a.score).map(v=>v.c)
}
export function details(c){
  const base=c.custom?c.origin:roots[c.origin]
  return {id:c.id,topic:c.topic,mode:c.custom?'已登记的项目经验，未独立验收':c.kit.length?'可提取源码，需接入':'参考实现与方法',
    use:c.use,source:base,files:c.files.map(f=>join(base,f)),memo:c.folder||folders[c.origin],
    ...(c.group==='battle'&&!c.custom?{example:join(here,'battle.lua'),take:'node game.mjs take '+c.id,verify:'node game.mjs test '+c.id}:{}),
    lesson:c.custom?c.evidence:lessons[c.lesson-1].content,history:c.thread||null,kit:c.kit,test:c.test||null}
}
export async function history(c,kind,keyword=''){
  if(!c||c.custom||c.origin==='G')throw Error('只回查有原始会话绑定的案例')
  if(kind==='dsh'){
    const key={T:'--E-h-genshin-ts-workspace-tetris--',F:'--E-h-teyvat-football--',H:'--E-h-genshin-ts--'}[c.origin]
    const dir=join(process.env.DSH_HOME||join(homedir(),'.dsh'),'sessions',key)
    const grep=keyword.replace(/[.*+?^${}()|[\]\\]/g,'\\$&')
    return node(['scripts/py.mjs','.agents/skills/dsh-session-history/scripts/search_dsh_sessions.py','dialog',dir,
      '--newest',keyword?'5':'1','--budget-mb','30','--tail','4',...(grep?['--grep',grep]:[])]).slice(0,3200)
  }
  if(!c.thread)throw Error('该项没有绑定 Codex 主会话，改用 history '+c.id+' dsh')
  const root=join(process.env.CODEX_HOME||join(homedir(),'.codex'),'sessions','2026','12')
  const matches=readdirSync(root,{recursive:true}).filter(f=>f.includes(c.thread)&&/\.jsonl(?:\.zst)?$/.test(f))
  if(matches.length!==1)throw Error('未定位唯一 Codex 源，查 docs/review-3.0/sources.md')
  const result=[]
  let count=0
  for await(const line of sessionRows(join(root,matches[0]))){
    if(!line.includes('UserMessage'))continue
    const {type,payload:p}=JSON.parse(line)
    if(type!=='event_msg'||p.type!=='item_completed'||p.item?.type!=='UserMessage')continue
    count++
    const txt=p.item.content.filter(i=>i.type==='text').map(i=>i.text).join(' ')
    if(!keyword||txt.includes(keyword))result.push([count,txt.slice(0,300)])
  }
  return {thread:c.thread,count,matched:result.length,first:result.slice(0,5)}
}
export function take(dir,ids){
  const modules=new Map()
  for(const id of ids){
    const c=catalog.find(c=>c.id===id)
    if(!c?.kit.length)throw Error('该项仅查阅，或已随模板提供。先 find '+id)
    for(const k of c.kit)modules.set(k,join(roots.T,'lua/tetris',k+'.lua'))
  }
  if(!modules.size)throw Error('take music sfx save wall collection battle')
  const dest=join(dir,'kit','reuse')
  if(existsSync(join(dir,'kit')))safe(dir,'kit')
  mkdirSync(dest,{recursive:true})
  safe(dir,'kit/reuse')
  const rows=[]
  for(const [k,src] of modules){
    const p=join(dest,k+'.lua')
    if(lstatSync(p,{throwIfNoEntry:false})?.isSymbolicLink()||(existsSync(p)&&sha(p)!==sha(src)))throw Error('本地实现已变更，保留 '+p)
    rows.push({k,p,src,sha:sha(src)})
  }
  for(const {p,src} of rows)if(!existsSync(p))writeFileSync(p,readFileSync(src),{flag:'wx'})
  const log=join(dest,'sources-'+createHash('sha256').update(JSON.stringify(rows)).digest('hex').slice(0,12)+'.json')
  if(!existsSync(log))writeFileSync(log,JSON.stringify(rows,null,2),{flag:'wx'})
  return rows.map(r=>r.k)
}
