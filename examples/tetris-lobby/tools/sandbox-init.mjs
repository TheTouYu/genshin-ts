#!/usr/bin/env node
// sandbox-init.mjs —— 在**工程内副本**上把大厅服务端图的全部前置条件准备好（不碰真实存档）
//
// 为什么需要它：大厅图用到 2 条新信号 + 玩家模板上的 4 个 int 自定义变量 + 1 张新节点图。
// 前两样都是写 .gil 的破坏性操作，在真实地图上必须先经用户确认；但编译/注入的结构验证
// 完全可以在副本上做（2026-12-07 实测跑通一次的路径，这次固化成脚本）。
//
// 它做四件事（幂等，可重复跑）：
//   1) 把真实地图 .gil 拷到沙箱树：<root>/<playerId>/Beyond_Local_Save_Level/<mapId>/<mapId>.gil
//   2) 若缺 tetris_lobby_action / tetris_lobby_push，就注册（显式 4 个 id：本图自动分配会报
//      "must be distinct positive safe integers"，根因未查，见 docs/multiplayer-server-graph.md）
//   3) 在玩家模板 1086324737 上声明 4 个 int 自定义变量（复用示例配置的 assets.customVariables）
//   4) 若缺 _GSTS_lobby 节点图，就创建并挂到关卡实体（默认 1094713345）
//
// 用法：
//   node examples/tetris-lobby/tools/sandbox-init.mjs [--root <沙箱根>] [--src <真实.gil>] [--level <关卡实体id>]
// 默认 root = workspace/tetris/.scratch/lobby-graph，src = 当前机器的真实存档
// 之后编译+注入（不碰真实存档）：
//   GSTS_BEYOND_LOCAL_ROOT=<root>/BeyondLocal node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts
import { existsSync, mkdirSync, copyFileSync, readFileSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { spawnSync } from 'node:child_process'

const here = dirname(fileURLToPath(import.meta.url))
const repoRoot = resolve(here, '..', '..', '..')
const MAP_ID = 1073741834
const PLAYER_ID = 110170759
const PLAYER_PREFAB = 1086324737
const GRAPH_NAME = '_GSTS_lobby'
const SIGNALS = [
  { name: 'tetris_lobby_action', params: ['kind:int', 'arg:int', 'seat:int'] },
  { name: 'tetris_lobby_push', params: ['version:int', 'stage:int'] },
  // v1.1：对局同步中继（10 参 = 引擎上限）
  { name: 'tetris_mp_msg', params: ['from:int', 'seq:int', 'kind:int',
    'a:int', 'b:int', 'c:int', 'd:int', 'e:int', 'f:int', 'g:int'] }
]

function arg(name, def) {
  const i = process.argv.indexOf('--' + name)
  return i >= 0 && process.argv[i + 1] ? process.argv[i + 1] : def
}
const sandboxRoot = resolve(repoRoot, arg('root', 'workspace/tetris/.scratch/lobby-graph'))
const liveGil = arg('src', join(
  process.env.LOCALAPPDATA ? dirname(process.env.LOCALAPPDATA) : 'C:/Users/Administrator/AppData',
  'LocalLow', 'miHoYo', '原神', 'BeyondLocal', String(PLAYER_ID),
  'Beyond_Local_Save_Level', String(MAP_ID), MAP_ID + '.gil'))
const levelEntity = arg('level', '1094713345')
const sandboxGil = join(sandboxRoot, 'BeyondLocal', String(PLAYER_ID), 'Beyond_Local_Save_Level',
  String(MAP_ID), MAP_ID + '.gil')

// CLI 一律用 dist（Win11 上 npx tsx 的 tsconfig 环境不可靠）；找不到就提示先 npm run build
function gsts(args) {
  const cli = join(repoRoot, 'dist', 'src', 'cli', 'gsts.js')
  if (!existsSync(cli)) throw new Error('缺少 dist CLI：先在仓库根跑 npm run build')
  const r = spawnSync(process.execPath, [cli, ...args], { cwd: repoRoot, encoding: 'utf8' })
  const out = (r.stdout || '') + (r.stderr || '')
  if (r.status !== 0) throw new Error('gsts ' + args[0] + ' 失败：\n' + out.trim())
  return out
}

// ---- 1 拷贝 ----
if (!existsSync(liveGil)) throw new Error('真实地图 .gil 不存在：' + liveGil + '\n用 --src 指定')
mkdirSync(dirname(sandboxGil), { recursive: true })
copyFileSync(liveGil, sandboxGil)
console.log('copied=' + sandboxGil)

// ---- 2 信号 ----
const inspect = gsts(['assets:signals', 'inspect', '--gil', sandboxGil])
const present = new Set([...inspect.matchAll(/^\s+(\S+)\s+send=/gm)].map((m) => m[1]))
const occupied = [...inspect.matchAll(/=(\d{6,})/g)].map((m) => Number(m[1]))
let nextId = Math.max(...occupied, 1610612777) + 100
for (const sig of SIGNALS) {
  if (present.has(sig.name)) { console.log('signal skip=' + sig.name); continue }
  const params = sig.params.flatMap((p) => ['--param', p])
  gsts(['assets:signals', 'register', '--gil', sandboxGil, '--write',
    '--name', sig.name, ...params,
    '--send-id', String(nextId), '--monitor-id', String(nextId + 1),
    '--server-id', String(nextId + 2), '--client-script-id', String(nextId + 3)])
  console.log('signal registered=' + sig.name + ' ids=' + nextId + '-' + (nextId + 3))
  nextId += 10
}

// ---- 3 玩家模板自定义变量 ----
const cfg = join(repoRoot, 'examples', 'tetris-lobby', 'gsts.config.ts')
const out = gsts(['assets:custom-variables', '--config', cfg, '--gil', sandboxGil, '--write'])
const changed = /changed=(\d+)/.exec(out)
console.log('custom-variables changed=' + (changed ? changed[1] : '?') + ' prefab=' + PLAYER_PREFAB)

// ---- 4 节点图 ----
const mounts = gsts(['assets:mounts', 'list', '--gil', sandboxGil])
if (mounts.includes(GRAPH_NAME)) {
  console.log('graph skip=' + GRAPH_NAME + '（已存在）')
} else {
  const created = gsts(['assets:node-graphs', 'create', '--gil', sandboxGil, '--write', '--name', GRAPH_NAME])
  const gid = /graphId=(\d+)/.exec(created)
  if (!gid) throw new Error('创建节点图后没解析到 graphId：\n' + created)
  gsts(['assets:mounts', 'attach', levelEntity, '--graph', gid[1], '--entity', '--gil', sandboxGil, '--write'])
  console.log('graph created+mounted id=' + gid[1] + ' level=' + levelEntity)
  console.log('⚠ 回填 examples/tetris-lobby/gsts.config.ts 与 src/graph.ts 的 id/name（创建只在副本上有意义）')
}

console.log('\n沙箱就绪。编译+注入（不碰真实存档）：')
console.log('  GSTS_BEYOND_LOCAL_ROOT=' + join(sandboxRoot, 'BeyondLocal') +
  ' node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts')
console.log('  node examples/tetris-lobby/tools/verify-graph.mjs')
