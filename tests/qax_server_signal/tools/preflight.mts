// 只读 preflight：核对测试床 1073741852 的现状，给候选注入链用。
//
// 输出（JSON，一行）：
//   { mapPath, sha256, size, graphs: [{id}], nextServerGraphId, expectedGraphId,
//     signals: { qax_ping: {...}, qax_pong: {...} }, levelEntityIds: [], ok, problems }
//
// 判据：
//   1) qax_ping / qax_pong 都在注册表里，params 都是 [value:int]；
//   2) qax_pong.clientScriptId / qax_ping.monitorId 与 graph.ts 的编译期依赖一致（只打印，不硬卡）；
//   3) nextServerGraphId（root10 服务端段 max+1，段空=1073741825）与 graph.ts 的 GRAPH_ID 一致，
//      不一致时 ok=false 并给出提示（需改 graph.ts 一行后重编，或先删掉多余图）。
//
// 用法（仓库根）：
//   node_modules/.bin/tsx tests/qax_server_signal/tools/preflight.mts
//   node_modules/.bin/tsx tests/qax_server_signal/tools/preflight.mts --gil <替代.gil>   # 只读对照候选
//
// 本脚本**绝不写文件**。
import { createHash } from 'node:crypto'
import { readFileSync } from 'node:fs'
import path from 'node:path'

import { nextGraphId } from '../../../src/cli/assets_node_graphs.js'
import { readRegisteredSignalsFromGil } from '../../../src/cli/gil_signals.js'
import { resolveGilTarget } from '../../../src/cli/gil_paths.js'
import { parseWireMessage } from '../../../src/cli/static_assembly/wire.js'

const MAP_ID = 1073741852
const PLAYER_ID = 110170759
/** 与 tests/qax_server_signal/src/graph.ts 的 GRAPH_ID 保持一致。 */
const EXPECTED_GRAPH_ID = 1073741825

function uint8ToHex(bytes: Uint8Array): string {
  return Buffer.from(bytes).toString('hex')
}

function sha256Hex(bytes: Uint8Array): string {
  return createHash('sha256').update(bytes).digest('hex')
}

function readRoot(payload: Uint8Array) {
  const root = parseWireMessage(payload)
  if (!root) throw new Error('[error] malformed GIL payload')
  return root
}

/** 与 assets_node_graphs.ts graphIdOf 同构：root10.f1 wrapper → f1 NodeGraph → f1 id → f5 varint。 */
function graphIdOf(record: Uint8Array): number | undefined {
  const inner = parseWireMessage(record)
  const nodeGraph = inner?.find((f) => f.number === 1 && f.wire === 2)
  if (!nodeGraph) return undefined
  const ng = parseWireMessage(nodeGraph.value as Uint8Array)
  const id = ng?.find((f) => f.number === 1 && f.wire === 2)
  if (!id) return undefined
  const idMsg = parseWireMessage(id.value as Uint8Array)
  const nodeId = idMsg?.find((f) => f.number === 5 && f.wire === 0)
  return typeof nodeId?.value === 'number' ? nodeId.value : undefined
}

function listServerGraphIds(payload: Uint8Array): number[] {
  const root = readRoot(payload)
  const top10 = root.find((f) => f.number === 10 && f.wire === 2)
  if (!top10) return []
  const root10 = parseWireMessage(top10.value as Uint8Array) ?? []
  const CLIENT_GRAPH_ID_START = 1082130433
  return root10
    .filter((f) => f.number === 1 && f.wire === 2)
    .map((f) => graphIdOf(f.value as Uint8Array))
    .filter((id): id is number => typeof id === 'number' && id < CLIENT_GRAPH_ID_START)
}

function parseArgv(argv: readonly string[]): { gilPath?: string } {
  const out: { gilPath?: string } = {}
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === '--gil') out.gilPath = argv[++i]
    else if (argv[i] === '--help' || argv[i] === '-h') {
      console.log('Usage: tsx tests/qax_server_signal/tools/preflight.mts [--gil <file>]')
      process.exit(0)
    } else throw new Error(`[error] unknown option: ${argv[i]}`)
  }
  return out
}

const args = parseArgv(process.argv.slice(2))
const mapPath =
  args.gilPath !== undefined
    ? path.resolve(args.gilPath)
    : resolveGilTarget({ gameRegion: 'China', playerId: PLAYER_ID, mapId: MAP_ID }).gilPath

const bytes = new Uint8Array(readFileSync(mapPath))
const payload = bytes.subarray(20, bytes.length - 4)
const graphs = listServerGraphIds(payload)
const nextId = nextGraphId(payload)
const registry = readRegisteredSignalsFromGil(mapPath)

const wanted = ['qax_ping', 'qax_pong'] as const
const signals: Record<string, unknown> = {}
const problems: string[] = []
for (const name of wanted) {
  const entry = registry.find((s) => s.name === name)
  if (!entry) {
    problems.push(`signal ${name} missing from registry`)
    signals[name] = null
    continue
  }
  const params = entry.params.map((p) => `${p.name}:${p.type}`)
  signals[name] = {
    sendId: entry.sendId,
    monitorId: entry.monitorId,
    serverId: entry.serverId,
    clientScriptId: entry.clientScriptId,
    signalVersion: entry.encoding?.signalVersion,
    params
  }
  if (params.length !== 1 || params[0] !== 'value:int') problems.push(`signal ${name} params != [value:int]`)
  if (entry.clientScriptId === undefined) problems.push(`signal ${name} has no clientScriptId`)
}
if (nextId !== EXPECTED_GRAPH_ID) {
  problems.push(
    `next server graph id ${nextId} != GRAPH_ID ${EXPECTED_GRAPH_ID} (update tests/qax_server_signal/src/graph.ts and recompile)`
  )
}

const report = {
  mapPath,
  sha256: sha256Hex(bytes),
  size: bytes.length,
  headHex: uint8ToHex(bytes.subarray(0, 20)),
  graphs: graphs.map((id) => ({ id })),
  graphCount: graphs.length,
  nextServerGraphId: nextId,
  expectedGraphId: EXPECTED_GRAPH_ID,
  signals,
  ok: problems.length === 0,
  problems
}
console.log(JSON.stringify(report, null, 2))
if (!report.ok) process.exitCode = 1
