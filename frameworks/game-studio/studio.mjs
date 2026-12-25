// @status: active (2026-12-25; one skill to bootstrap and reuse existing game projects)
import {existsSync,writeFileSync,appendFileSync,readdirSync,realpathSync,lstatSync} from 'node:fs'
import {join,basename,relative,isAbsolute,sep} from 'node:path'
import {createHash} from 'node:crypto'
import {memory} from './memory.mjs'
import {host,here,roots,catalog,find,details,library,share,history,take,read,json,run,node,sha} from './library.mjs'

const dir=realpathSync.native(process.cwd())
const [action='init',...args]=process.argv.slice(2)
const boot=join(host,'scripts/bootstrap-game.mjs')
const state=join(dir,'.agents/studio.json'),lock=join(dir,'.agents/skills.lock.json')
const out=data=>console.log(typeof data==='string'?data:JSON.stringify(data,null,2))
const added=catalog.filter(r=>r.kit.length).map(c=>c.id)
const battle=catalog.filter(c=>c.group==='battle')
const battleIds=battle.map(c=>c.id)
const battleTests=[...new Set(battle.flatMap(c=>c.files)
  .filter(f=>/^tests-lua\/\w+_test\.lua$/.test(f)).map(f=>basename(f,'.lua')))]
const checkKit=ids=>run(process.env.LUA53||'lua53',[join(here,'verify-kit.lua'),...ids],dir)
function write(rel,txt){writeFileSync(join(dir,rel),txt,{flag:'wx'})}
function inside(root,target){const rel=relative(root,target);return !(isAbsolute(rel)||rel==='..'||rel.startsWith('..'+sep))}
function entryGuide(mem){
  return [
    '## 千星游戏工作室',
    '项目私有记忆 '+mem.project+'，共享经验 game-studio@'+mem.core+'。日常 memo_write 默认写本项目。需要补证时带本轮真实 cwd 与 sessionId，用 memo_recall(folder=共享桶哈希)；历史材料只用来取证。',
    '1. 首次先看 docs/STUDIO.md。收到任务先 node game.mjs find "功能词"，按给出的真源、测试和记忆桶查证。技能路径按所属 SKILL.md 的真实路径解析；宿主由 .agents/skills.lock.json 的 mainRepo 定位。',
    '2. 从 .agents/skills/game-from-scratch/SKILL.md 进入。若当前会话技能列表尚未刷新，直接读链接文件。样例仅供回归。先提出一个玩家能做出不同后果的操作，制作原创新画面与即时反馈，再撤提示、隔关重用。',
    '3. 本地组件位于 kit/reuse，按需接线。所有旧项目、链接的共享工具链和历史地图只读。图、信号、玩家、存档在本项目重新定义。任何地图写入另核所有权和授权。',
    '4. 做多人、元素或引导先查 node game.mjs find battle。node game.mjs icons 列图标。2D 已带这些模块，其他工程可用 node game.mjs take battle。原项目回归用 node game.mjs test battle。',
    '5. 每次有效迭代执行 docs/STUDIO.md 的回灌步骤，记录失败用例、证据层和适用范围。收轮运行 node game.mjs doctor。'
  ].join('\n')+'\n'
}
function current(){
  if(!existsSync(state)||json(lock).mainRepo!==host)throw Error('当前目录未绑定本宿主，请从已初始化工程根运行')
  return json(state)
}
function checkSources(){
  const errors=[]
  if(!battleTests.length||new Set(catalog.map(c=>c.id)).size!==catalog.length)errors.push('catalog')
  for(const c of battle)if(!battleTests.includes(c.test+'_test'))errors.push('test '+c.id)
  for(const c of catalog){
    const a=details(c)
    if(!a.lesson)errors.push('lesson '+c.id)
    for(const f of a.files)if(!existsSync(f))errors.push(f)
    for(const k of c.kit)if(!c.files.includes('lua/tetris/'+k+'.lua'))errors.push(k)
  }
  if(errors.length)throw Error('案例索引缺失 '+errors.join(', '))
  return catalog.reduce((n,c)=>n+c.files.length,0)
}
async function doctor(probe){
  const s=current(),l=json(lock)
  if(l.profile!=='studio'||!l.skills.length)throw Error('缺少 studio 技能清单')
  if(s.three){
    const tc=json(join(dir,'.agents/toolchain.json'))
    for(const item of tc.links){
      const path=join(dir,item)
      if(!lstatSync(path).isSymbolicLink()||realpathSync(path)!==realpathSync(join(host,item)))throw Error('共享工具链断链 '+item)
    }
  }
  for(const {name} of l.skills){
    const file=join(dir,'.agents/skills',name)
    if(!lstatSync(file).isSymbolicLink()||realpathSync(file)!==realpathSync(join(host,'.agents/skills',name))
      ||!read(join(file,'SKILL.md')).replace(/^\uFEFF/,'').startsWith('---'))throw Error('技能需要复核 '+name)
  }
  const mem=await memory(dir,false,probe)
  if(mem.project!==s.project||mem.core!==s.core)throw Error('项目路径或记忆桶已变更')
  const local=[]
  const installed=added.filter(id=>s.kit.includes(id)||catalog.find(c=>c.id===id).kit.every(k=>existsSync(join(dir,'kit/reuse',k+'.lua'))))
  for(const id of installed){
    for(const k of catalog.find(c=>c.id===id).kit){
      const src=join(roots.T,'lua/tetris',k+'.lua'),dst=join(dir,'kit/reuse',k+'.lua')
      if(sha(src)!==sha(dst))local.push(k)
    }
  }
  const tests=installed.length?checkKit(installed):'3D 按需提取'
  if(!s.three)run(process.env.LUA53||'lua53',['kit/verify.lua'],dir)
  const head=run('git',['rev-parse','HEAD'])
  return {project:dir,skills:l.skills.length,sharedVersion:head.slice(0,9),updatedSinceInit:l.mainHead!==head,
    memory:mem,library:library().length,sourceRefs:checkSources(),localDifferences:[...new Set(local)],tests,
    map:json(join(dir,'.agents/project.json')).mapId,toolchain:s.three?'共享 TS':'宿主工具按需使用'}
}
async function init(){
  if(existsSync(state))return doctor('')
  const titleAt=args.indexOf('--title')
  const title=titleAt<0?basename(dir):args[titleAt+1]
  if(!title||/[\r\n`"<>|]/.test(title)||title.startsWith('--'))throw Error('请输入单行游戏名')
  if(args.some((x,i)=>!(x==='--3d'||x==='--title'||(titleAt>=0&&i===titleAt+1))))throw Error('参数为 --3d 或 --title 游戏名')
  const three=args.includes('--3d')
  if(inside(host,dir)||inside(dir,host))throw Error('请选择宿主外的独立空目录')
  const keep=new Set(['.git','.dsh','.codex','desktop.ini','.DS_Store'])
  const occupied=readdirSync(dir).filter(p=>!keep.has(p))
  if(occupied.length)throw Error('只初始化空目录，已保留全部内容 '+occupied.slice(0,4).join(', '))
  if(existsSync('.git')&&(!lstatSync('.git').isDirectory()||run('git',['ls-files'],dir)))throw Error('请使用独立空项目')
  const id='game-'+createHash('sha256').update(dir).digest('hex').slice(0,12)
  checkSources()
  const flags=[boot,'--name',id,'--dir',dir,'--profile','studio','--title',title,'--json',
    ...(three?['--with-toolchain']:['--template','2d-ui']),...(existsSync('.git')?['--no-git']:[])]
  const preview=JSON.parse(node([...flags,'--dry-run']))
  if(!preview.ok||preview.dir!==dir||preview.profile!=='studio')throw Error('初始化预检失败')
  run(process.env.LUA53||'lua53',['-v'],dir)
  for(const p of ['src','dist','bin','types','node_modules','scripts','tools'])if(three&&!existsSync(join(host,p)))throw Error('工具链缺少 '+p)
  const mem=await memory(dir,true)
  node(flags)
  const kit=three?[]:added
  if(kit.length)take(dir,kit)
  write('game.mjs',"// Shared tools resolve from this project's recorded host.\n"+
    "import {pathToFileURL} from 'node:url'\nimport {join} from 'node:path'\nimport {readFileSync} from 'node:fs'\n"+
    "const lock=JSON.parse(readFileSync(new URL('./.agents/skills.lock.json',import.meta.url)))\n"+
    "await import(pathToFileURL(join(lock.mainRepo,'frameworks/game-studio/studio.mjs')))\n")
  write('docs/STUDIO.md',read(join(here,'README.md')))
  const guide=entryGuide(mem)
  appendFileSync('AGENTS.md','\n'+guide)
  appendFileSync('docs/CURRENT.md','\n'+guide)
  appendFileSync('.gitignore','\n/room.cjs\n/index.html\n/play-room.cmd\n/evidence/\n')
  write('.agents/studio.json',JSON.stringify({schema:1,project:mem.project,core:mem.core,three,kit},null,2)+'\n')
  if(!three)out(run(process.env.LUA53||'lua53',['tests/play.lua'],dir))
  return doctor('')
}
async function main(){
  if(action==='init')return init()
  if(action==='audit')return {refs:checkSources(),cards:catalog.length}
  if(action==='list')return library().map(c=>c.id+'  '+c.topic)
  if(action==='find'){
    if(args.join(' ')==='battle')return battle.map(details)
    const hits=find(args.join(' '))
    return hits.length?hits.slice(0,5).map(details):'未命中。运行 node game.mjs list，再按关键词查主仓库和记忆河流。'
  }
  if(action==='doctor')return doctor(args.join(' '))
  if(action==='clients')return node([join(here,'clients.cjs'),dir],dir)
  if(action==='history')return history(catalog.find(c=>c.id===args[0]),args[1],args.slice(2).join(' '))
  const s=current()
  if(action==='icons'){
    const local=['view_element','core_element'].every(k=>existsSync(join(dir,'kit/reuse',k+'.lua')))
    const root=local?'kit/reuse/':join(roots.T,'lua/tetris')+'/'
    return checkKit(['--icons',root])
  }
  if(action==='share')return share(dir,args[0])
  if(action==='take'){
    const ids=[...new Set(args.flatMap(id=>id==='battle'?battleIds:[id]))]
    const modules=take(dir,ids)
    return {modules,tests:checkKit(ids)}
  }
  if(action==='room'&&!s.three){
    out(node(['frameworks/qxqy-ui/tooling/pack-web.mjs',dir]))
    return node(['tests/room.mjs'],dir)
  }
  if(action==='test'){
    if(args[0]==='battle')return node(['qxqy/run-l0.mjs','--only='+battleTests.join(',')],roots.T)
    const c=catalog.find(c=>c.id===args[0])
    if(!c?.test)throw Error('无方块大战测试别名，查 find 的验收入口')
    return node(['qxqy/run-l0.mjs',c.test],roots.T)
  }
  throw Error('list | find 关键词 | doctor [查询] | clients | icons | take 组件或battle | test 组件或battle | room | history 组件 codex/dsh [关键词] | share 文件')
}
try{out(await main())}catch(e){console.error(e.message);process.exitCode=1}
