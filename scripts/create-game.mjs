#!/usr/bin/env node
// @status: active (2026-12-25; verified local one-sentence game projects)
import {mkdirSync,writeFileSync,readFileSync,appendFileSync,copyFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {dirname,join,resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import {parseArgs} from 'node:util'
import {parseBrief,checkTarget,themeSource} from '../frameworks/qxqy-ui/tooling/game-brief.mjs'
import {checkGame} from '../frameworks/qxqy-ui/tooling/check-game.mjs'
import {checkShared} from '../frameworks/qxqy-ui/tooling/check-shared.mjs'

const scripts=dirname(fileURLToPath(import.meta.url))
const repo=dirname(scripts),framework=join(repo,'frameworks','qxqy-ui')
const {values,positionals}=parseArgs({allowPositionals:true,options:{
  dir:{type:'string'},'dry-run':{type:'boolean'},fast:{type:'boolean'},'no-git':{type:'boolean'},help:{type:'boolean'},
}})
if(values.help){
  console.log('node scripts/create-game.mjs "做一款《萤火森语》，在森林用十字翻灯唤醒花朵，支持合作和对决" [--dir 新目录] [--dry-run] [--fast] [--no-git]')
  console.log('完整生成会运行 Lua、房间、千星模拟器和浏览器验证。--fast 仅生成并测试逻辑和本机房间，跳过原生构建与画面验证。')
  process.exit(0)
}
if(positionals.length!==1)throw Error('请用双引号给出一句话，查看 --help。')
const brief=parseBrief(positionals[0])
checkShared()
const dir=checkTarget(repo,values.dir?resolve(values.dir):join(dirname(repo),brief.slug))
const bootstrap=(...args)=>JSON.parse(execFileSync(process.execPath,
  [join(scripts,'bootstrap-game.mjs'),'--dir',dir,'--json',...args],
  {encoding:'utf8',cwd:repo,windowsHide:true}))
const args=['--name',brief.slug,'--title',brief.title,'--template','2d-ui',
  ...(values['no-git']?['--no-git']:[])]
const plan=bootstrap(...args,'--dry-run')
if(!plan.ok||plan.template.files<10)throw Error('模板未就绪')
console.log(JSON.stringify({dir,brief,files:plan.template.files,skills:plan.skills.length,dry:!!values['dry-run']},null,2))
if(values['dry-run'])process.exit(0)

// Claim a new directory exactly once. No force flag, existing projects are built separately.
mkdirSync(dirname(dir),{recursive:true})
mkdirSync(dir)
const result=bootstrap(...args)
if(!result.ok||result.template.rows.some(([action])=>action!=='copy'))throw Error('模板未完整复制')
if(!bootstrap('--check').ok)throw Error('技能链接自检失败')
const file=(...f)=>join(dir,...f)
const theme=file('lua/game/theme.lua')
if(!readFileSync(theme).equals(readFileSync(join(framework,'templates/2d-ui/lua/game/theme.lua'))))
  throw Error('生成期间模板内容有变化，保留现场')
writeFileSync(theme,themeSource(brief))
if(brief.world!=='sea')copyFileSync(join(framework,'art',brief.world+'.lua'),file('lua/game/art.lua'))
writeFileSync(file('brief.json'),JSON.stringify(brief,null,2)+'\n',{flag:'wx'})
const run='node "'+join(framework,'tooling/check-game.mjs')+'" .'
const audit='node "'+join(framework,'tooling/review-game.mjs')+'" .'
const start=[
  '# '+brief.title,
  '',
  brief.action,
  '',
  '- 直接打开 [index.html](index.html) 开始第一关。点击或轻触，也可以用方向键选格，空格确认，H 提示，Z 撤一步。首次停留三秒有引导。',
  '- 单人使用提示不扣步，过关得一星。独立解开得两星，在目标步数内独立解开得三星。第三关起，点任意粉钻会同时改变两处。右上角可以选关或同屏双人。合作共用一盘，对决两队开局相同、行动机会相等。',
  '- 本机多窗口用 [play-room.cmd](play-room.cmd) 或 `node room.cjs`。点「玩法与组队」创建房间，再点「加开一席」。每人投票，平票可改选。房主开局，中途入座只观战。合作等待方可点格子建议下一手，每手一次。关闭终端结束服务。房间只在这台机器可用。',
  '- 音效开关在选关页和好友房间。网页短音效由浏览器合成，原生版调用引擎界面音效。两版均无配乐。千星模拟器构建使用同一份 Lua 与图元，包含单人和同屏双人。未接入真实服务端图、设备或地图存档。',
  '',
  '## 继续制作',
  '',
  '在项目目录运行 `lua53 tests/play.lua`，改规则后用 `'+run+'` 重新生成并检查。只要快速试玩时加 `--fast`。检查以 `evidence/<本次编号>/result.json` 为准，旧文件不会自动成为新证据。',
  '',
  '核对最近一轮用 `'+audit+'`。它会对照工程、验收脚本、入口依赖、交付物和截图。玩家观察填在 [试玩记录](docs/PLAYTEST.md)，不要把自动过关记作真人觉得好玩。',
  '',
  '先读 [当前状态](docs/CURRENT.md) 和 [生成配置](brief.json)。关卡与操作在 lua/game/rules.lua，席位与结算在 room.lua，界面在 view.lua，时间和输入在 app.lua。浏览器只负责显示和传输，修改规则请先改 Lua。',
  '',
]
writeFileSync(file('README.md'),start.join('\n'))
appendFileSync(file('.gitignore'),'evidence/\n/room.cjs\n/index.html\n/play-room.cmd\n/*.save.json\n/device-package/\n')
const current=report=>[
  '# '+brief.title+' · 当前状态',
  '',
  '本轮目标为可离线试玩的紧凑解谜游戏。'+brief.action,
  '',
  ...report?[
    '生成基线 `'+report.fp+'`，复核 [结果](../evidence/'+report.runId+'/result.json)。',
    '',
    report.native?'Lua、八席协议、原生双画布、浏览器三窗口已跑。':'只跑了逻辑和本机房间协议。原生包、界面与多窗口待验。',
  ]:['当前尚无完整验收记录，先检查本次运行结果。'],
  '',
  '本机两种多人路径分开记录。浏览器多窗口使用同机服务。千星客户端只能同屏轮换。未登记地图，未部署。',
  '',
  '下一步找一位首次接触的玩家，观察第一步、失败后能否自己改变策略、是否想再来一关。按反馈只改一个变量，补原始失败输入，复跑后再决定是否写入共用模板。',
  '',
  '证据仅对生成时输入有效。改动后执行 `'+run+'` 并在此页登记新证据。写地图先核授权和本工程所有权。',
  '',
].join('\n')
writeFileSync(file('docs/CURRENT.md'),current())
writeFileSync(file('docs/PLAYTEST.md'),[
  '# '+brief.title+' · 首次试玩记录',
  '',
  '一轮只改变一项。先观察无讲解的第一盘。用匿名编号，不写身份、设备账号或房间地址。',
  '',
  '| 本轮编号与画布 | 第一次有效操作前的停顿 | 误解与实际输入 | 反馈后改变了哪一步 | 还想再来吗，为什么 |',
  '|---|---|---|---|---|',
  '| 待真人试玩 | | | | |',
  '',
  '1. 玩家第一次点了哪里。能否说清目标、剩余步数和提示的代价。',
  '2. 第三关能否预判粉钻另一端的变化。有人加入、观战或离开时，能否说出谁该动、自己能做什么。',
  '3. 记录能复现的关卡、种子和输入。在 tests/ 补一例，先让旧版失败。修正后重放同一输入，并保留原有成功路径。',
  '4. 用另一种规则、另一幅背景再测。只有确实可迁移的做法才回写宿主框架。把反例、适用范围和下一次失效条件写进项目当前状态。',
  '',
].join('\n'),{flag:'wx'})
const report=await checkGame(dir,{fast:values.fast})
writeFileSync(file('docs/CURRENT.md'),current(report))
console.log('OK',brief.title,dir)
