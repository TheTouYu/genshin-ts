// Route a symptom to a small reproducible first pass. Never deploy, auto-skip a
// release check, or execute an instruction read from old evidence.
import {existsSync} from 'node:fs'
import {resolve,join,dirname,relative} from 'node:path'
import {spawnSync} from 'node:child_process'
import {fileURLToPath} from 'node:url'
import {parseArgs} from 'node:util'
import assert from 'node:assert/strict'
import {quickSuites} from '../qxqy/quick-play.mjs'
import {buildTag,moduleFingerprint} from '../qxqy/buildtag.mjs'
import {auditMatrix} from '../qxqy/quick-evidence.mjs'

const root=resolve(dirname(fileURLToPath(import.meta.url)),'..')
// One primary owner for each replay. Several concerns can be combined into one run.
export const areas=[
  ['first','首次上手与目标','core_quick view_quick_guide','main_entry quick_play cta_event guide_v14','solo lessons goals','看首块前是否知道要做什么，不能从引导消失推断学会。'],
  ['input','移动、按键与触屏','input_map scr_quick','input_map accept_device solo_soft_hold quick_layout','keys switch','实按和切页各计时，L2 核对 PC 与手机，触控手感留真机。'],
  ['space','宽屏与聊天避让','view_quick session_view','quick_viewport quick_layout quick_art','chat','L2 看完整局面。留白只证几何，官方聊天点击留真机。'],
  ['art','角色、动态壁纸与成长','view_quick_art view_quick_wallpaper','quick_actors quick_affinity quick_wallpaper quick_wallpaper_panel quick_wallpaper_roster','demo folio rewards','L2 看局中实际遮挡、首帧和停动帧。进度跨局保存看设备。'],
  ['audio','歌单与反应音效','core_music audio','music reaction_audio','audio','记录调用时序和次数，连锁听感与音量留设备。'],
  ['room','投票、单人留房与观战','core_room scr_room scr_session','room_v14 mp_capacity sync_v14 mp_restart_client','lone crowd six return','加入前后看每个席位的权限。f22 首 30 秒和 f23 的真实版本另验。'],
  ['pair','共操与空中接力','core_arena core_arena_wire','arena_v14 arena_fuzz arena_court arena_feedback','multi together','看两个输入者及镜像的同一落点和归属，网络抖动另验。'],
  ['burst','时停与代打','core_burst core_takeover','core_mp_skill element_burst solo_takeover_pace solo_takeover_clear','burst','区分思考、首移、落定和接回时间。确认观战方时序。'],
  ['reactions','元素产物和连锁','core_element core_element_wire','element_tactics element_area element_garden element_wire element_fx','grow quicken hyper burgeon volts combo','对照错帧和同拍，主动接触、追加伤害分账。'],
  ['health','生命、护盾与冻结','view_element view_element_fx core_element','hp_trail element_air element_pace element_view element_wire','gift ice mixed active waiting fresh shield','比较伤前、命中、收尾。护盾吸收与受赠反冻单独判断。'],
  ['rules','图鉴和战斗说明','core_element view_quick','element element_discovery element_slots copy_audit','handbook elements','实际反应、图鉴、公开说明逐项交叉核对。'],
  ['solo','单机重开与暂停','core_solo_element scr_quick','element_solo core_mp_solo ai_pace stage_settle','rounds pause','查暂停恢复、旧状态泄漏。联网时不能停全房时钟。'],
  ['end','死斗、提前离开与整房结算','core_arena scr_arena','stage_settle arena_court court_v14','finish last settle','区分目标、终止和平台外显，胜者可得分更低。系统退出需真实图和日志。'],
].map(([id,title,code,tests,replays,limit])=>({id,title,limit,
  sources:code.split(' ').map(n=>'lua/tetris/'+n+'.lua'),
  l0:tests.split(' ').map(n=>n.endsWith('_audit')?n:n+'_test'),l1:replays.split(' ')}))

export function checkRoutes(list=areas,registered) {
  const ids=new Set(),all=[],paths=[]
  for(const a of list){
    assert(!ids.has(a.id)&&a.id&&a.l0.length&&a.l1.length&&a.limit,'invalid area '+a.id)
    ids.add(a.id)
    paths.push(...a.sources,...a.l0.map(n=>'tests-lua/'+n+'.lua'))
    all.push(...a.l1)
  }
  assert.deepEqual(all.sort(),[...quickSuites].sort(),'each replay needs one primary area')
  for(const f of paths){
    assert(existsSync(join(root,f))&&(!registered||registered.has(f)),'missing or untracked '+f)
  }
  return {areas:ids.size,l0:new Set(list.flatMap(a=>a.l0)).size,l1:all.length}
}
export function plan(topics) {
  const selected=topics.map(id=>{
    const row=areas.find(x=>x.id===id)
    assert(row,'Unknown area '+id+' (see --list)')
    return row
  })
  const l0=[...new Set(selected.flatMap(a=>a.l0))].sort()
  const l1=quickSuites.filter(s=>selected.some(a=>a.l1.includes(s)))
  return {topics:[...new Set(topics)],l0,l1,sources:[...new Set(selected.flatMap(a=>a.sources))],
    watch:[...new Set(selected.map(a=>a.limit))]}
}
function main(){
  const {values:v,positionals:topics}=parseArgs({allowPositionals:true,options:{
    list:{type:'boolean'},check:{type:'boolean'},run:{type:'boolean'},l0:{type:'boolean'},
    audit:{type:'string'},archive:{type:'boolean'},jobs:{type:'string',default:'3'},json:{type:'boolean'},
  }})
  const counts=checkRoutes()
  assert(!v.archive||v.audit,'--archive requires --audit')
  assert(!v.audit||!(v.run||v.l0),'audit never runs a replay')
  if(v.check){console.log(counts);return}
  if(v.list||(!topics.length&&!v.audit&&!v.run&&!v.l0)){
    if(v.json)console.log(JSON.stringify(areas,null,2))
    else for(const a of areas)console.log(a.id.padEnd(10),a.title,a.l1.join(' '))
    return
  }
  const p=plan(topics)
  if(v.audit){
    const result=auditMatrix(resolve(v.audit),{required:p.l1.length?p.l1:quickSuites,archived:!!v.archive,
      fp:moduleFingerprint(root).fp,tag:buildTag(root)})
    console.log(JSON.stringify(result,null,2))
    return
  }
  assert(p.topics.length,'pick areas first, see --list')
  const jobs=Number(v.jobs)
  assert(Number.isInteger(jobs)&&jobs>=1&&jobs<=8,'--jobs=1..8')
  const out=join('.scratch','iteration-'+Date.now()+'-'+process.pid)
  const logic=['qxqy/run-l0.mjs','--only='+p.l0.join(',')]
  const matrix=['qxqy/quick-matrix.mjs',out,'--jobs='+jobs,...p.l1]
  if(v.json){
    assert(!v.run&&!v.l0,'--json is plan-only')
    console.log(JSON.stringify({...p,commands:[logic,matrix]},null,2))
    return
  }
  console.log(p.sources.join(' ')+'\n'+p.watch.join('\n'))
  console.log('L0 '+p.l0.length+' · L1 '+p.l1.length+'/'+counts.l1)
  console.log('node '+logic.join(' ')+'\nnode '+matrix.join(' '))
  function run(args){
    const r=spawnSync(process.execPath,args,{cwd:root,stdio:'inherit',windowsHide:true})
    if(r.error)throw r.error
    if(r.status!==0)process.exit(r.status??1)
  }
  if(v.run||v.l0)run(logic)
  if(v.run){
    run(matrix)
    console.log(auditMatrix(join(root,out),{required:p.l1,fp:moduleFingerprint(root).fp,tag:buildTag(root)}))
    console.log('证据目录',relative(process.cwd(),join(root,out)))
  }
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url))main()
