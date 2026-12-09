#!/usr/bin/env node
// deploy-mp-t14.mjs —— 多人联机 v6.74（T14）真实地图一键部署（**破坏性**，须用户明确授权后加 --yes）
//
// 三件事必须同一轮做（少一件就是新旧不配套）：
//   1) 真实地图注册中继信号 tetris_mp_msg（10 个 int 参数，引擎上限）
//   2) 编译 + 注入服务端大厅图 v1.1（448→880 节点 / 21 图变量）
//   3) 部署客户端 v6.74（新增模块 core_mp / scr_mp / view_mpplay 由 deploy.mjs 扫目录自动带上）
//
// 用法：
//   node qxqy/deploy-mp-t14.mjs --check    # 只读：inspect 信号 + 打印计划（不写任何文件）
//   node qxqy/deploy-mp-t14.mjs --yes      # 执行三步（CLI 每步自动备份 .gil）
// 可选：--map 1073741834 --uid 110170759
import { spawnSync } from 'node:child_process'
import { existsSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const here = dirname(fileURLToPath(import.meta.url))
const root = resolve(here, '..')
const repoRoot = resolve(root, '..', '..')
const args = process.argv.slice(2)
const opt = (name, def) => { const i = args.indexOf(name); return i >= 0 && args[i + 1] ? args[i + 1] : def }
const MAP_ID = opt('--map', '1073741834')
const UID = opt('--uid', '110170759')
const CHECK = args.includes('--check') || !args.includes('--yes')

const SIGNAL = 'tetris_mp_msg'
const PARAMS = ['from:int', 'seq:int', 'kind:int', 'a:int', 'b:int', 'c:int', 'd:int', 'e:int', 'f:int', 'g:int']

function gsts(argv, cwd = repoRoot) {
  const cli = join(repoRoot, 'dist', 'src', 'cli', 'gsts.js')
  if (!existsSync(cli)) throw new Error('缺少 dist CLI：先在仓库根 npm run build')
  const r = spawnSync(process.execPath, [cli, ...argv], { cwd, encoding: 'utf8' })
  const out = ((r.stdout || '') + (r.stderr || '')).trim()
  if (r.status !== 0) throw new Error('gsts ' + argv[0] + ' 失败：\n' + out)
  return out
}

console.log('== 多人联机 v6.74 部署' + (CHECK ? '（CHECK 只读模式）' : '（--yes 执行）') + ' ==')
console.log('map=' + MAP_ID + ' uid=' + UID)
console.log('\n[1/3] 检查信号 ' + SIGNAL)
// 真实存档路径（Win11：%LOCALAPPDATA% 的兄弟目录 LocalLow）；CLI 的多账号解析需要 --gil 显式给路径
const LOCAL_LOW = process.env.GSTS_LOCALLOW_DIR
  || join(process.env.LOCALAPPDATA ? dirname(process.env.LOCALAPPDATA) : 'C:/Users/Administrator/AppData',
    'LocalLow', 'miHoYo', '原神')
const GIL = join(LOCAL_LOW, 'BeyondLocal', UID, 'Beyond_Local_Save_Level', MAP_ID, MAP_ID + '.gil')
if (!existsSync(GIL)) throw new Error('真实存档不存在：' + GIL)
const inspect = gsts(['assets:signals', 'inspect', '--gil', GIL])
const present = /(^|\n)\s*([A-Za-z0-9_]+)\s+send=/g
const names = new Set()
let m
while ((m = present.exec(inspect))) names.add(m[2])
console.log('  已注册信号: ' + [...names].join(', '))
if (names.has(SIGNAL)) {
  console.log('  ' + SIGNAL + ' 已存在 → 跳过注册')
} else {
  const occupied = [...inspect.matchAll(/=(\d{6,})/g)].map((x) => Number(x[1]))
  const base = Math.max(...occupied, 1610612880) + 100
  console.log('  将注册 ' + SIGNAL + '（' + PARAMS.length + ' 参），id 分配 ' + base + '-' + (base + 3))
  if (!CHECK) {
    gsts(['assets:signals', 'register', '--gil', GIL, '--write',
      '--name', SIGNAL, ...PARAMS.flatMap((p) => ['--param', p]),
      '--send-id', String(base), '--monitor-id', String(base + 1),
      '--server-id', String(base + 2), '--client-script-id', String(base + 3)])
    console.log('  ✔ 已注册')
  }
}

console.log('\n[2/3] 编译 + 注入服务端图 _GSTS_lobby v1.1（880 节点 / 21 图变量）')
if (CHECK) {
  console.log('  计划：node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts')
  console.log('  计划：node examples/tetris-lobby/tools/verify-graph.mjs')
} else {
  const out = gsts(['--config', 'examples/tetris-lobby/gsts.config.ts'])
  console.log(out.split('\n').filter((l) => /注入|graph.gia|完成/.test(l)).join('\n'))
  const v = spawnSync(process.execPath, [join(repoRoot, 'examples/tetris-lobby/tools/verify-graph.mjs')],
    { cwd: repoRoot, encoding: 'utf8' })
  console.log(((v.stdout || '') + (v.stderr || '')).split('\n').slice(-2).join('\n'))
  if (v.status !== 0) throw new Error('verify-graph 失败，停止部署')
}

console.log('\n[3/3] 部署客户端 v6.74（deploy.mjs --device 直写 .gil）')
if (CHECK) {
  console.log('  计划：node qxqy/deploy.mjs --device --map ' + MAP_ID + ' --uid ' + UID)
  console.log('\nCHECK 完成：未写入任何文件。确认后执行：node qxqy/deploy-mp-t14.mjs --yes')
} else {
  const r = spawnSync(process.execPath, [join(root, 'qxqy', 'deploy.mjs'), '--device',
    '--map', MAP_ID, '--uid', UID],
  { cwd: root, encoding: 'utf8', env: { ...process.env, GSTS_LOCALLOW_DIR: LOCAL_LOW,
    // deploy.mjs 会 import build.mjs → 模拟器根（默认 /home/h/... 在 Win11 不存在）
    QXQY_SIMULATOR: process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator' } })
  const out = ((r.stdout || '') + (r.stderr || '')).trim()
  console.log(out.split('\n').slice(-25).join('\n'))
  if (r.status !== 0) throw new Error('deploy.mjs 失败')
  console.log('\n✔ 部署完成。真机验证清单见 docs/HANDOFF-multiplayer-20261205.md §1.14.5')
}
