// 服务端权威链 IR 断言（--noinject 编译后跑）
//
// 目的：把「图里到底有没有那条链」变成机器可判的读数，而不是看源码感觉。
// 判据来源：
//   · 原版 v6.59 断言脚本 workspace/tetris/.scratch/tetris/assert-ach-gate.mjs
//     （queries=4 / gatedBranches=4 / changes=2 / toasts=4 / skip=2 / doneNow=2 / progress=2）；
//   · 原版发布记录 workspace/tetris/docs/release-v651.md:26（graph 重编 --noinject exit 0、
//     IR 断言通过、节点 124）；
//   · 重建任务的 4 项权威链要求（逃跑合法性 / 结算关卡 / 座位路由 / 成就事件链+toast）。
//
// 用法：
//   node examples/tetris-authority/assert-ir.mjs [graph.json]
//   默认 examples/tetris-authority/dist-1834/graph.json（oracle 1834 预部署验证产物）
//
// 退出码 0 = 全部断言通过；1 = 有断言失败。
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const here = path.dirname(fileURLToPath(import.meta.url))
const file = process.argv[2] ?? path.join(here, 'dist-1834', 'graph.json')
const root = JSON.parse(fs.readFileSync(file, 'utf8'))
const graph = Array.isArray(root) ? root[0] : root
const nodes = graph.nodes ?? []
const byId = new Map(nodes.map((n) => [n.id, n]))
const typeOf = (n) => n.type
const count = (t) => nodes.filter((n) => typeOf(n) === t).length
const connNodeIds = (n) =>
  (n.args ?? []).filter((a) => a && a.type === 'conn').map((a) => a.value.node_id)

const hist = {}
for (const n of nodes) hist[n.type] = (hist[n.type] ?? 0) + 1

const queries = nodes.filter((n) => n.type === 'query_if_achievement_is_completed')
const changes = nodes.filter((n) => n.type === 'change_achievement_progress_tally')
const toasts = nodes.filter((n) => n.type === 'send_signal_to_client_script')
const branches = nodes.filter((n) => n.type === 'double_branch')
const gated = branches.filter((b) =>
  connNodeIds(b).some((id) => byId.get(id)?.type === 'query_if_achievement_is_completed')
)
const prints = (re) => nodes.filter((n) => n.type === 'print_string' && re.test(JSON.stringify(n.args ?? [])))
const printHas = (text) => nodes.some((n) => n.type === 'print_string' && JSON.stringify(n.args ?? []).includes(text))
const skipPrints = prints(/ach-done-skip|ach-single-done(?!-now)/)
const doneNowPrints = prints(/ach-done-now|ach-single-done-now/)
const progressPrints = prints(/ach-progress-only|ach-single-progress/)

const checks = []
const check = (name, ok, detail) => {
  checks.push({ name, ok, detail })
  console.log(`${ok ? ' ok ' : 'FAIL'}  ${name}${detail ? '  ' + detail : ''}`)
}

// ── A. 规模与类型直方图（对齐原版 124 节点） ─────────────────────────────
check('节点数 124', nodes.length === 124, 'nodes=' + nodes.length)
check('图变量 = armed:bool', JSON.stringify(graph.variables) === '[{"name":"armed","type":"bool","value":false}]',
  JSON.stringify(graph.variables))

// ── B. 成就闸门（原版 v6.59 判据，逐项） ─────────────────────────────────
check('queries=4', queries.length === 4, 'ids=' + queries.map((q) => q.id).join(','))
check('gatedBranches=4', gated.length === 4, 'ids=' + gated.map((b) => b.id).join(','))
check('changes=2', changes.length === 2, 'ids=' + changes.map((c) => c.id).join(','))
check('toasts=4（2 成就卡 + 2 座位戳）', toasts.length === 4, 'ids=' + toasts.map((t) => t.id).join(','))
check('skipPrints=2', skipPrints.length === 2, 'ids=' + skipPrints.map((n) => n.id).join(','))
check('doneNowPrints=2', doneNowPrints.length === 2, 'ids=' + doneNowPrints.map((n) => n.id).join(','))
check('progressPrints=2', progressPrints.length === 2, 'ids=' + progressPrints.map((n) => n.id).join(','))

// ── C. 权威链四件套（任务 ①） ────────────────────────────────────────────
check('boot/seat/grace 三定时器 start_timer=3', count('start_timer') === 3)
check('when_timer_is_triggered=1', count('when_timer_is_triggered') === 1)
check('when_entity_is_created=1', count('when_entity_is_created') === 1)
check('逃跑合法性 set_player_escape_validity=3', count('set_player_escape_validity') === 3)
check('结算胜负章 set_player_settlement_success_status=3', count('set_player_settlement_success_status') === 3)
check('结算关卡 settle_stage=1', count('settle_stage') === 1)
check('遍历场上玩家 list_iteration_loop=5', count('list_iteration_loop') === 5)
check('get_list_of_player_entities_on_the_field=5', count('get_list_of_player_entities_on_the_field') === 5)
check('座位还原身份四节点各 2', count('get_player_id_by_player_guid') === 2 &&
  count('get_player_guid_by_player_id') === 2 &&
  count('query_guid_by_entity') === 2 &&
  count('query_entity_by_guid') === 2)
check('玩家实体上的自定义变量 set_custom_variable=2', count('set_custom_variable') === 2)
check('图变量读/写各 1（armed 闸门）', count('get_node_graph_variable') === 1 && count('set_node_graph_variable') === 1)
check('客户端信号监听 monitor_signal=2（settle+ach）', count('monitor_signal') === 2)

// ── D. 关键打点（真机日志判据的文本锚） ──────────────────────────────────
for (const marker of [
  'tetris-boot', 'seat-stamp', 'seat-tick', 'tetris-grace-victory',
  'settle-recv', 'settle-seat', 'settle-noseat', 'settle-early', 'settle-victory', 'settle-stage',
  'push-ack', 'ach-seat', 'ach-done-skip', 'ach-done-now', 'ach-progress-only',
  'toast-who', 'ach-single', 'ach-single-done', 'ach-single-done-now', 'ach-single-progress', 'ach-noseat'
]) check('打点 ' + marker, printHas(marker))

// ── E. 与原版图逐类型对齐（有 oracle 产物时） ────────────────────────────
const oraclePath = path.join(here, '..', 'tetris-settle', 'dist', 'graph.json')
if (fs.existsSync(oraclePath)) {
  const o = JSON.parse(fs.readFileSync(oraclePath, 'utf8'))
  const og = Array.isArray(o) ? o[0] : o
  const oh = {}
  for (const n of og.nodes ?? []) oh[n.type] = (oh[n.type] ?? 0) + 1
  const keys = new Set([...Object.keys(hist), ...Object.keys(oh)])
  const diff = [...keys].filter((k) => (hist[k] ?? 0) !== (oh[k] ?? 0))
  check('节点类型直方图与原版逐项一致', diff.length === 0 && (og.nodes ?? []).length === nodes.length,
    diff.length ? diff.map((k) => `${k}: oracle=${oh[k] ?? 0} new=${hist[k] ?? 0}`).join(' | ') : '124/124 types equal')
} else {
  console.log('skip  直方图对齐（未找到 ' + oraclePath + '）')
}

console.log('')
console.log('histogram: ' + Object.entries(hist).sort((a, b) => b[1] - a[1]).map(([k, v]) => k + ':' + v).join(' '))
const failed = checks.filter((c) => !c.ok)
console.log('')
console.log(failed.length === 0
  ? `ASSERT PASS: ${checks.length}/${checks.length}（nodes=124 / queries=4 / gatedBranches=4 / changes=2 / toasts=4 / skip=2 / doneNow=2 / progress=2）`
  : `ASSERT FAIL: ${failed.length}/${checks.length} 项失败`)
process.exit(failed.length === 0 ? 0 : 1)
